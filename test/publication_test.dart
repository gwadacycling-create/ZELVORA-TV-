import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zelvora_tv/state/free_tv_state.dart';

import 'helpers.dart';

final _fontsDir =
    '${Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/flutter'}/bin/cache/artifacts/material_fonts';

void main() {
  final hasFonts = File('$_fontsDir/Roboto-Regular.ttf').existsSync();
  testWidgets('Réglages > À propos : avertissement et liens du site', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Réglages').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('legal-notice')), 300,
        scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
    expect(find.textContaining('n’héberge et ne vend aucune chaîne'), findsWidgets);
    expect(find.textContaining('TV gratuite'), findsWidgets);
    expect(find.text('Politique de confidentialité'), findsOneWidget);
    expect(find.text('Conditions d’utilisation'), findsOneWidget);
    expect(find.text('Assistance'), findsOneWidget);
  });

  // Téléviseur 1080p (densité 2 → 960 × 540) et téléphone : aucun débordement.
  for (final (name, size, dpr) in [('TV', const Size(960, 540), 2.0), ('téléphone', const Size(412, 800), 2.625)]) {
    testWidgets('Écrans sans débordement : $name', (tester) async {
      // Vraie police (Roboto) : la police de test par défaut est plus large.
      await tester.runAsync(() async {
        for (final f in ['Roboto-Regular', 'Roboto-Medium', 'Roboto-Bold']) {
          final file = File('$_fontsDir/$f.ttf');
          if (file.existsSync()) {
            await (FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())))).load();
          }
        }
      });
      await pumpApp(tester, size: size, dpr: dpr, extraOverrides: [
        freeTvApiProvider.overrideWithValue(FreeTvApi(client: MockClient((_) async => http.Response('', 404)))),
      ]);
      Future<void> go(String path) async {
        GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);
        await tester.pumpAndSettle();
      }

      await go('/settings');
      await tester.tap(find.text('Playlist M3U / M3U8'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('m3u-url')), 'https://example.com/playlist.m3u');
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajouter'));
      await tester.pumpAndSettle();
      for (final path in ['/', '/live', '/free-tv', '/guide', '/settings']) {
        await go(path);
        final e = tester.takeException();
        expect(e, isNull, reason: path);
      }
    }, skip: !hasFonts);
  }
}
