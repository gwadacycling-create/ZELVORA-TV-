import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zelvora_tv/data/source_repository.dart';
import 'package:zelvora_tv/data/zelvora_api.dart';
import 'package:zelvora_tv/domain/iptv_source.dart';
import 'package:zelvora_tv/core/theme/app_theme.dart';
import 'package:zelvora_tv/features/settings/site_pairing.dart';
import 'package:zelvora_tv/state/cloud_state.dart';
import 'package:zelvora_tv/state/sources_state.dart';

/// Faux site ZELVORA TV conforme au contrat (aucune donnée réelle).
class FakeSite {
  final calls = <String>[];
  final acks = <String>[];
  var registered = 0;
  var linked = false;
  var playlists = <Map<String, dynamic>>[];
  var pending = <Map<String, dynamic>>[];

  late final client = MockClient((r) async {
    final path = r.url.path;
    calls.add('${r.method} $path');
    http.Response json(Object o, [int code = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(o)), code, headers: {'content-type': 'application/json'});
    if (path == '/api/device/register') {
      registered++;
      return json({'device_uid': 'a' * 32, 'access_key': 'b' * 64, 'device_id': 'rec1'});
    }
    if (path.startsWith('/api/device/') && r.headers['Authorization'] != 'Device ${'a' * 32}:${'b' * 64}') {
      return json({'error': 'Appareil non authentifié'}, 401);
    }
    switch (path) {
      case '/api/device/pair-code':
        return json({'code': 'A1B2C3', 'device_uid': 'a' * 32, 'expires_at': DateTime.now().add(const Duration(minutes: 5)).toUtc().toIso8601String()});
      case '/api/device/license':
        return json({'linked': linked, 'active': linked, 'status': linked ? 'trialing' : 'none', 'trial': linked, 'plan': '', 'current_period_end': '', 'expired': false, 'revoked': false});
      case '/api/device/sync':
        final p = pending;
        return json({'server_time': '', 'playlists': playlists, 'pending_credentials': p});
      case '/api/device/sync/ack':
        final b = jsonDecode(r.body) as Map<String, dynamic>;
        acks.add('${b['playlist_id']}:${b['status']}');
        if (b['status'] != 'error') pending = [for (final c in pending) if (c['playlist_id'] != b['playlist_id']) c];
        return json({'ok': true});
      case '/api/device/heartbeat':
        return json({'ok': true});
    }
    // Serveur IPTV de test : une petite playlist M3U.
    if (r.url.host == 'iptv.test') {
      return http.Response('#EXTM3U\n#EXTINF:-1 group-title="Test",Chaîne 1\nhttp://iptv.test/1.ts\n#EXTINF:-1,Chaîne 2\nhttp://iptv.test/2.ts\n', 200);
    }
    return http.Response('', 404);
  });
}

void main() {
  late FakeSite site;
  late MemorySecureStore store;
  late ProviderContainer c;

  setUp(() {
    site = FakeSite();
    store = MemorySecureStore();
    c = ProviderContainer(overrides: [
      secureStoreProvider.overrideWithValue(store),
      sourceRepositoryProvider.overrideWithValue(SourceRepository(store: store, client: site.client)),
      zelvoraApiProvider.overrideWithValue(ZelvoraApi(client: site.client)),
    ]);
  });
  tearDown(() => c.dispose());

  test('enregistrement unique et identifiants stockés de façon sécurisée', () async {
    final cloud = c.read(cloudProvider.notifier);
    await cloud.ensureRegistered();
    await cloud.ensureRegistered();
    expect(site.registered, 1);
    expect(store.data['zelvora.device.uid'], 'a' * 32);
    expect(store.data['zelvora.device.key'], 'b' * 64);
    final code = await cloud.requestPairCode();
    expect(code.code, 'A1B2C3');
    expect((await cloud.refreshLicense()).linked, isFalse);
  });

  test('playlists du site : enregistrées, confirmées, importées puis réconciliées', () async {
    site.linked = true;
    site.playlists = [
      {'id': 'p1', 'name': 'Ma M3U', 'type': 'm3u', 'status': 'pending', 'active': true},
      {'id': 'p2', 'name': 'Vide', 'type': 'xtream', 'status': 'pending', 'active': true},
    ];
    site.pending = [
      {'id': 'c1', 'playlist_id': 'p1', 'type': 'm3u', 'server_url': '', 'username': '', 'password': '', 'm3u_url': 'http://iptv.test/liste.m3u'},
      {'id': 'c2', 'playlist_id': 'p2', 'type': 'xtream', 'server_url': '', 'username': '', 'password': '', 'm3u_url': ''},
    ];
    await c.read(sourcesProvider.future);
    final cloud = c.read(cloudProvider.notifier);
    final result = await cloud.syncNow();
    expect(result, contains('1 playlist importée (2 chaînes)'));
    expect(result, contains('« Vide » : identifiants incomplets'));
    // Réception confirmée seulement après l'enregistrement local, puis import.
    expect(site.acks, ['p1:received', 'p1:imported', 'p2:error']);
    final saved = IptvSource.decodeList(await store.read(SourceRepository.storageKey));
    expect(saved.single.remoteId, 'p1');
    expect(saved.single.location, 'http://iptv.test/liste.m3u');

    // Désactivée puis renommée sur le site.
    site.playlists = [{'id': 'p1', 'name': 'Renommée', 'type': 'm3u', 'status': 'imported', 'active': false}];
    await cloud.syncNow();
    var list = c.read(sourcesProvider).value!;
    expect(list.single.name, 'Renommée');
    expect(list.single.active, isFalse);

    // Supprimée sur le site : retirée de l'appareil, les playlists locales restent.
    await c.read(sourcesProvider.notifier).put(IptvSource(
        id: 'local', name: 'Locale', kind: SourceKind.m3uUrl, location: 'http://iptv.test/l.m3u', addedAt: DateTime(2026)));
    site.playlists = [];
    await cloud.syncNow();
    list = c.read(sourcesProvider).value!;
    expect(list.map((s) => s.id), ['local']);
  });

  test('erreurs réseau et appareil révoqué : messages clairs', () async {
    final down = ZelvoraApi(client: MockClient((_) async => throw Exception('hors ligne')));
    await expectLater(down.license(const DeviceCredentials('x', 'y')),
        throwsA(isA<ZelvoraApiException>().having((e) => e.message, 'message', contains('Impossible de joindre'))));
    final api = ZelvoraApi(client: site.client);
    await expectLater(api.license(const DeviceCredentials('x', 'y')),
        throwsA(isA<ZelvoraApiException>().having((e) => e.unauthorized, '401', isTrue)));
  });

  testWidgets('appareil inconnu du site (ancienne adresse) : nouvel identifiant puis code affiché', (tester) async {
    await store.write('zelvora.device.uid', 'c' * 32);
    await store.write('zelvora.device.key', 'd' * 64);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: AppTheme.dark(), home: const Scaffold(body: SitePairingDialog())),
    ));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(site.registered, 1);
    expect(store.data['zelvora.device.uid'], 'a' * 32);
    expect(find.text('A1B2C3'), findsOneWidget);
  });

  for (final size in [const Size(960, 540), const Size(412, 800)]) {
    testWidgets('fenêtre d’association lisible (${size.width.toInt()}×${size.height.toInt()})', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: AppTheme.dark(), home: const Scaffold(body: SitePairingDialog())),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      expect(find.byKey(const Key('pair-code')), findsOneWidget);
      expect(find.text('A1B2C3'), findsOneWidget);
      expect(find.text(kZelvoraPairPage), findsOneWidget);
      expect(find.byKey(const Key('open-site')), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Association faite sur le site : la fenêtre le détecte et importe.
      site.linked = true;
      await tester.pump(const Duration(seconds: 9));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      expect(find.text('Appareil associé à votre compte.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('appareil associé à un autre compte : « Associer à un autre compte » donne un nouveau code', (tester) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    site.linked = true;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: AppTheme.dark(), home: const Scaffold(body: SitePairingDialog())),
    ));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(find.text('Appareil associé à votre compte.'), findsOneWidget);
    site.linked = false; // le nouvel identifiant n'est associé à aucun compte
    await tester.tap(find.byKey(const Key('pair-relink')));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(site.registered, 2);
    expect(find.text('A1B2C3'), findsOneWidget);
    expect(find.text('Appareil associé à votre compte.'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
