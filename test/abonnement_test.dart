import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zelvora_tv/data/source_repository.dart';
import 'package:zelvora_tv/domain/iptv_source.dart';
import 'package:zelvora_tv/features/settings/settings_page.dart';

import 'helpers.dart';

int _ts(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

/// Faux serveur Xtream qui donne la durée de l'abonnement (aucune donnée réelle).
http.Client _server(DateTime created, DateTime? exp, {String status = 'Active'}) => MockClient((r) async {
      final q = r.url.queryParameters;
      if (r.url.path == '/player_api.php' && q['action'] == null) {
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'user_info': {
                'auth': 1,
                'status': status,
                'exp_date': exp == null ? null : '${_ts(exp)}',
                'created_at': '${_ts(created)}',
                'max_connections': '2',
                'is_trial': '0',
              },
            })),
            200);
      }
      return http.Response('', 404);
    });

IptvSource _src(SourceKind kind, String location, {String? user, String? pass}) => IptvSource(
    id: location, name: 'Test', kind: kind, location: location, addedAt: DateTime(2026), username: user, password: pass);

void main() {
  test('libellés de durée', () {
    expect(remainingLabel(0), 'expire aujourd’hui');
    expect(remainingLabel(1), 'reste 1 jour');
    expect(remainingLabel(45), 'reste 45 jours');
    expect(remainingLabel(182), 'reste 6 mois');
    expect(planLabel(DateTime(2026, 1, 1), DateTime(2027, 1, 1)), '1 an');
    expect(planLabel(DateTime(2026, 1, 1), DateTime(2026, 7, 1)), '6 mois');
    expect(planLabel(DateTime(2026, 1, 1), DateTime(2026, 1, 2)), '1 jour');
  });

  test('infos d’abonnement : Xtream, lien M3U Xtream, M3U simple', () async {
    final now = DateTime.now();
    final repo = SourceRepository(store: MemorySecureStore(), client: _server(now, now.add(const Duration(days: 200))));
    final x = await repo.accountInfo(_src(SourceKind.xtream, 'tv.test:8080', user: 'demo', pass: 'secret'));
    expect(x!.maxConnections, 2);
    expect(x.expiresAt!.isAfter(now), isTrue);
    final m = await repo.accountInfo(_src(SourceKind.m3uUrl, 'http://tv.test:8080/get.php?username=demo&password=secret&type=m3u_plus'));
    expect(m, isNotNull);
    expect(await repo.accountInfo(_src(SourceKind.m3uUrl, 'https://exemple.com/liste.m3u')), isNull);
    expect(await repo.accountInfo(_src(SourceKind.m3uFile, 'C:/liste.m3u')), isNull);
  });

  test('un abonnement expiré est quand même lu pour l’afficher', () async {
    final now = DateTime.now();
    final repo = SourceRepository(
        store: MemorySecureStore(), client: _server(now.subtract(const Duration(days: 400)), now.subtract(const Duration(days: 35))));
    final x = await repo.accountInfo(_src(SourceKind.xtream, 'tv.test', user: 'a', pass: 'b'));
    expect(x!.expiresAt!.isBefore(now), isTrue);
  });

  testWidgets('Réglages : date de fin et temps restant affichés', (tester) async {
    final now = DateTime.now();
    final end = now.add(const Duration(days: 183));
    final store = MemorySecureStore();
    await SourceRepository(store: store).saveSources([
      _src(SourceKind.xtream, 'tv.test:8080', user: 'demo', pass: 'secret'),
      _src(SourceKind.m3uUrl, 'https://exemple.com/liste.m3u'),
    ]);
    final client = _server(now.subtract(const Duration(days: 182)), end);
    if (Platform.environment['ZELVORA_CAPTURE'] != null) await _loadFonts();
    await pumpApp(tester, store: store, client: client);
    await tester.tap(find.text('Réglages').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Expire le ${formatDay(end)} · reste 6 mois', findRichText: true), findsOneWidget);
    expect(find.textContaining('formule 1 an · 2 connexions', findRichText: true), findsOneWidget);
    expect(find.text('Abonnement : durée non communiquée par cette source'), findsOneWidget);

    final out = Platform.environment['ZELVORA_CAPTURE'];
    if (out != null) {
      await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
        final img = await boundary.toImage(pixelRatio: 1);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        File(out).writeAsBytesSync(data!.buffer.asUint8List());
      });
    }
  });
}

Future<void> _loadFonts() async {
  final dir = '${Platform.environment['HOME']}/flutter/bin/cache/artifacts/material_fonts';
  for (final f in ['Roboto-Regular', 'Roboto-Medium', 'Roboto-Bold']) {
    final l = FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(File('$dir/$f.ttf').readAsBytesSync())));
    await l.load();
  }
  final icons = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(File('$dir/MaterialIcons-Regular.otf').readAsBytesSync())));
  await icons.load();
}
