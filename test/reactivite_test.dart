import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zelvora_tv/core/background.dart';
import 'package:zelvora_tv/data/source_repository.dart';
import 'package:zelvora_tv/data/zelvora_api.dart';
import 'package:zelvora_tv/data/xmltv.dart';
import 'package:zelvora_tv/state/cloud_state.dart';
import 'package:zelvora_tv/state/epg_state.dart';
import 'package:zelvora_tv/state/sources_state.dart';
import 'package:zelvora_tv/state/vod_state.dart';

import 'package:zelvora_tv/app.dart';
import 'package:zelvora_tv/domain/iptv_source.dart';

import 'helpers.dart' show pumpApp;
import 'site_sync_test.dart' show FakeSite;

/// Réactivité pendant une longue séance de visionnage : la synchronisation
/// périodique avec le site (toutes les 75 s) ne doit rien retélécharger ni
/// recalculer quand rien n'a changé (aucune donnée réelle : contenu généré).
const _n = 29000;

List<int> _xtream(String action) => utf8.encode(switch (action) {
      'get_live_categories' => jsonEncode([for (var i = 0; i < 60; i++) {'category_id': '$i', 'category_name': 'FR| Cat $i'}]),
      'get_live_streams' => jsonEncode([
          for (var i = 0; i < _n; i++)
            {'name': 'FR: Chaine $i', 'stream_id': i, 'stream_icon': 'http://logo.test/$i.png', 'epg_channel_id': 'ch$i', 'category_id': '${i % 60}'}
        ]),
      'get_vod_streams' => jsonEncode([for (var i = 0; i < 20000; i++) {'name': 'Film $i', 'stream_id': i, 'category_id': '1', 'container_extension': 'mkv'}]),
      'get_series' => jsonEncode([for (var i = 0; i < 5000; i++) {'name': 'Série $i', 'series_id': i, 'category_id': '1'}]),
      'get_vod_categories' || 'get_series_categories' => jsonEncode([{'category_id': '1', 'category_name': 'Tout'}]),
      _ => jsonEncode({'user_info': {'auth': 1, 'status': 'Active', 'allowed_output_formats': ['ts']}, 'server_info': {'timezone': 'UTC'}}),
    });

void main() {
  late FakeSite site;
  late ProviderContainer c;
  final downloads = <String>[];
  var epgLoads = 0;

  setUp(() {
    useBackgroundThread = true;
    downloads.clear();
    epgLoads = 0;
    site = FakeSite();
    final replies = <String, List<int>>{};
    final iptv = MockClient((r) async {
      if (r.url.host != 'xt.test') return http.Response('', 404);
      final a = r.url.queryParameters['action'] ?? '';
      downloads.add(a);
      return http.Response.bytes(replies[a] ??= _xtream(a), 200);
    });
    final store = MemorySecureStore();
    c = ProviderContainer(overrides: [
      secureStoreProvider.overrideWithValue(store),
      sourceRepositoryProvider.overrideWithValue(SourceRepository(store: store, client: iptv)),
      zelvoraApiProvider.overrideWithValue(ZelvoraApi(client: site.client)),
      epgLoaderProvider.overrideWithValue((url, from, to) async {
        epgLoads++;
        return EpgIndex();
      }),
    ]);
    site.linked = true;
    site.playlists = [{'id': 'p1', 'name': 'ZELVORA IPTV', 'type': 'xtream', 'status': 'imported', 'active': true}];
  });
  tearDown(() {
    c.dispose();
    useBackgroundThread = false;
  });

  Map<String, dynamic> creds() =>
      {'id': 'c1', 'playlist_id': 'p1', 'type': 'xtream', 'server_url': 'http://xt.test', 'username': 'u', 'password': 'p', 'm3u_url': ''};

  /// Longest pause of the main thread during [work], in ms.
  Future<int> longestFreeze(Future<void> Function() work) async {
    var longest = 0;
    var last = DateTime.now();
    final t = Timer.periodic(const Duration(milliseconds: 5), (_) {
      final now = DateTime.now();
      final gap = now.difference(last).inMilliseconds;
      if (gap > longest) longest = gap;
      last = now;
    });
    await work();
    t.cancel();
    return longest;
  }

  /// Simulates the screens that stay open during playback (TV en direct, Films, Guide).
  Future<void> settle() async {
    await c.read(channelsProvider.future);
    await c.read(vodCatalogProvider.future);
    await c.read(epgProvider.future);
  }

  Future<void> startViewing() async {
    c.listen(channelsProvider, (_, _) {});
    c.listen(vodCatalogProvider, (_, _) {});
    c.listen(epgProvider, (_, _) {});
    site.pending = [creds()];
    expect(await c.read(cloudProvider.notifier).syncNow(), contains('1 playlist importée'));
    await settle();
    expect((await c.read(channelsProvider.future)).channels.length, _n);
    downloads.clear();
    epgLoads = 0;
  }

  test('séance de visionnage : synchronisations sans changement = aucun rechargement', () async {
    await startViewing();
    final freeze = await longestFreeze(() async {
      for (var tick = 0; tick < 5; tick++) {
        await c.read(cloudProvider.notifier).syncNow();
        await settle();
      }
    });
    // ignore: avoid_print
    print('5 synchronisations sans changement : $downloads, guide x$epgLoads, blocage max ${freeze}ms');
    expect(downloads, isEmpty);
    expect(epgLoads, 0);
  });

  test('le site renvoie les mêmes identifiants : rien n’est retéléchargé', () async {
    await startViewing();
    final freeze = await longestFreeze(() async {
      for (var tick = 0; tick < 3; tick++) {
        site.pending = [creds()];
        await c.read(cloudProvider.notifier).syncNow();
        await settle();
      }
    });
    // ignore: avoid_print
    print('3 synchronisations, mêmes identifiants : $downloads, guide x$epgLoads, blocage max ${freeze}ms');
    expect(site.acks.where((a) => a == 'p1:imported'), hasLength(4));
    expect(downloads, isEmpty);
    expect(epgLoads, 0);
  });

  test('identifiants modifiés sur le site : la playlist est bien rechargée', () async {
    await startViewing();
    site.pending = [creds()..['password'] = 'p2'];
    await c.read(cloudProvider.notifier).syncNow();
    await settle();
    expect(downloads, contains('get_live_streams'));
    expect(c.read(sourcesProvider).value!.single.password, 'p2');
  });

  test('playlist du site en échec : pas de nouveau téléchargement à chaque synchronisation', () async {
    await startViewing();
    site.pending = [creds()..['server_url'] = 'http://panne.test'];
    for (var tick = 0; tick < 4; tick++) {
      await c.read(cloudProvider.notifier).syncNow();
    }
    expect(site.acks.where((a) => a == 'p1:error'), hasLength(1));
  });

  testWidgets('écran TV en direct ouvert : une synchronisation sans changement ne fige pas l’écran', (tester) async {
    final replies = <String, List<int>>{};
    var fetches = 0;
    final client = MockClient((r) async {
      final a = r.url.queryParameters['action'] ?? '';
      if (a == 'get_live_streams') fetches++;
      return http.Response.bytes(replies[a] ??= _xtream(a), 200);
    });
    final src = IptvSource(
        id: 'site-p1', name: 'ZELVORA IPTV', kind: SourceKind.xtream, location: 'http://xt.test',
        username: 'u', password: 'p', addedAt: DateTime(2026), remoteId: 'p1');
    final store = MemorySecureStore();
    await store.write(SourceRepository.storageKey, IptvSource.encodeList([src]));
    await tester.runAsync(() async => pumpApp(tester, store: store, client: client));
    final container = ProviderScope.containerOf(tester.element(find.byType(ZelvoraApp)));
    Future<void> frames() async {
      await tester.runAsync(() => container.read(channelsProvider.future));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    await tester.tap(find.text('TV en direct').first);
    await frames();
    expect(find.text('FR: Chaine 0'), findsWidgets);
    expect(fetches, 1);
    final sw = Stopwatch()..start();
    for (var tick = 0; tick < 3; tick++) {
      // Ce que faisait chaque synchronisation : la même source réenregistrée.
      await tester.runAsync(() => container.read(sourcesProvider.notifier).put(IptvSource.decodeList(IptvSource.encodeList([src])).single));
      await frames();
    }
    sw.stop();
    // ignore: avoid_print
    print('TV en direct, 3 synchronisations : ${sw.elapsedMilliseconds} ms de travail sur le fil de l’écran, $fetches téléchargement(s)');
    expect(fetches, 1);
  });
}
