import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zelvora_tv/core/app_log.dart';
import 'package:zelvora_tv/data/backup.dart';
import 'package:zelvora_tv/data/m3u_parser.dart';
import 'package:zelvora_tv/data/source_repository.dart';
import 'package:zelvora_tv/domain/channel.dart';
import 'package:zelvora_tv/domain/iptv_source.dart';
import 'package:zelvora_tv/features/player/reconnect.dart';
import 'package:zelvora_tv/state/backup_state.dart';
import 'package:zelvora_tv/state/library_state.dart';
import 'package:zelvora_tv/state/parental_state.dart';
import 'package:zelvora_tv/state/profile_state.dart';
import 'package:zelvora_tv/state/sources_state.dart';
import 'package:zelvora_tv/features/settings/settings_page.dart';

import 'helpers.dart';

void main() {
  group('Journal', () {
    test('écrit dans un fichier, masque liens et mots de passe, exportable', () async {
      final dir = await Directory.systemTemp.createTemp('zlog');
      addTearDown(() => dir.delete(recursive: true));
      final log = AppLog.instance;
      await log.resetForTest(dir);
      log.info('ouverture http://user:pw@srv.test:8080/live/jean/secret/12.ts');
      log.error('échec', StateError('panne password=abc'), StackTrace.current);
      final text = await log.export();
      expect(text, contains('[INFO]'));
      expect(text, contains('[ERREUR]'));
      expect(text, contains('http://srv.test/…'));
      expect(text, isNot(contains('secret')));
      expect(text, isNot(contains('abc')));
      expect(File('${dir.path}/zelvora.log').existsSync(), isTrue);
    });
  });

  group('Grosses playlists', () {
    test('fins de ligne Windows / Mac / BOM, catégories partagées en mémoire', () {
      const text = '﻿#EXTM3U\r\n#EXTINF:-1 group-title="Sport",Une\r\nhttp://a/1.ts\r#EXTINF:-1 group-title="Sport",Deux\nhttp://a/2.ts';
      final l = M3uParser.parse(text);
      expect(l.map((c) => c.name), ['Une', 'Deux']);
      expect(l.map((c) => c.url), ['http://a/1.ts', 'http://a/2.ts']);
      expect(identical(l[0].group, l[1].group), isTrue);
      expect(identical(l[0].headers, l[1].headers), isTrue, reason: 'pas de copie inutile par chaîne');
    });

    test('60 000 chaînes lues rapidement', () {
      final b = StringBuffer('#EXTM3U\n');
      for (var i = 0; i < 60000; i++) {
        b.writeln('#EXTINF:-1 tvg-id="c$i.fr" tvg-logo="http://l/$i.png" group-title="Cat ${i % 50}",FR: Chaine $i');
        b.writeln('http://s/u/p/$i.ts');
      }
      final sw = Stopwatch()..start();
      final l = M3uParser.parse(b.toString());
      expect(l, hasLength(60000));
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });

  group('Lecture : erreurs claires et format de secours', () {
    test('codes HTTP reconnus dans les messages du moteur', () {
      expect(httpErrorCode('HTTP error 403 Forbidden'), 403);
      expect(httpErrorCode('Server returned 401 Unauthorized (authorization failed)'), 401);
      expect(httpErrorCode('tcp: Connection refused'), isNull);
      expect(isFinalHttpError(401), isTrue);
      expect(isFinalHttpError(503), isFalse);
    });

    test('messages compréhensibles', () {
      expect(playbackFailureMessage(httpCode: 403, started: false), contains('abonnement a peut-être expiré'));
      expect(playbackFailureMessage(httpCode: 509, started: true), contains('trop de connexions'));
      expect(playbackFailureMessage(httpCode: 404, started: false), contains('introuvable'));
      expect(playbackFailureMessage(started: true), startsWith('Le serveur IPTV ne répond plus'));
    });

    test('lien de secours .ts ↔ .m3u8', () {
      expect(alternateLiveUrl('http://s:80/live/u/p/12.ts'), 'http://s:80/live/u/p/12.m3u8');
      expect(alternateLiveUrl('http://s/live/u/p/12.m3u8'), 'http://s/live/u/p/12.ts');
      expect(alternateLiveUrl('http://s/hls/index.m3u8'), isNull);
      expect(alternateLiveUrl('http://s/movie/u/p/1.mkv'), isNull);
      const c = Channel(name: 'A', url: 'http://s/1.ts', sourceId: 'x', country: 'FR');
      final alt = c.withUrl('http://s/1.m3u8');
      expect([alt.name, alt.url, alt.sourceId, alt.country], ['A', 'http://s/1.m3u8', 'x', 'FR']);
    });
  });

  group('Sauvegarde', () {
    test('chiffrée : illisible sans le bon mot de passe', () async {
      final file = await Backup.encrypt({'k': 'mot-de-passe-iptv'}, '1234');
      expect(file, isNot(contains('mot-de-passe-iptv')));
      expect(await Backup.decrypt(file, '1234'), {'k': 'mot-de-passe-iptv'});
      await expectLater(Backup.decrypt(file, '9999'), throwsA(isA<BackupException>().having((e) => e.message, 'm', 'Mot de passe incorrect.')));
      await expectLater(Backup.decrypt('{}', '1234'), throwsA(isA<BackupException>()));
      await expectLater(Backup.encrypt({}, '12'), throwsA(isA<BackupException>()));
    });

    test('export puis restauration sur un autre appareil', () async {
      final a = MemorySecureStore();
      final src = IptvSource(
        id: 's1', name: 'Box', kind: SourceKind.xtream, location: 'http://srv', addedAt: DateTime(2026),
        username: 'u', password: 'p',
      );
      await a.write(SourceRepository.storageKey, IptvSource.encodeList([src]));
      final ca = ProviderContainer(overrides: [secureStoreProvider.overrideWithValue(a)]);
      addTearDown(ca.dispose);
      ca.listen(favoritesProvider, (_, _) {});
      await settle();
      await ca.read(favoritesProvider.notifier).toggle(const Channel(name: 'Une', url: 'http://x/1.ts', sourceId: 's1'));
      await ca.read(profilesProvider.notifier).add('Léa', kids: true);
      await ca.read(parentalProvider.notifier).setPin('4321');
      final file = await ca.read(backupServiceProvider).export('secret');

      final b = MemorySecureStore();
      final cb = ProviderContainer(overrides: [secureStoreProvider.overrideWithValue(b)]);
      addTearDown(cb.dispose);
      cb.listen(favoritesProvider, (_, _) {});
      await settle();
      final r = await cb.read(backupServiceProvider).restore(file, 'secret');
      await settle();
      expect(r.addedSources, 1);
      expect(r.profiles, 2);
      expect((await cb.read(sourcesProvider.future)).single.password, 'p');
      expect(cb.read(favoritesProvider), ['s1|http://x/1.ts']);
      expect(cb.read(profilesProvider).list.map((p) => p.name), ['Principal', 'Léa']);
      expect(cb.read(parentalProvider).pin, '4321');

      // Une deuxième restauration n'ajoute pas de doublon.
      expect((await cb.read(backupServiceProvider).restore(file, 'secret')).addedSources, 0);
    });
  });

  testWidgets('Réglages : boutons de sauvegarde et de journal', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Réglages').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('log-export')), 300, scrollable: find.descendant(of: find.byType(SettingsPage), matching: find.byType(Scrollable)).first);
    expect(find.text('Sauvegarde et assistance'), findsOneWidget);
    expect(find.byKey(const Key('backup-export')), findsOneWidget);
    expect(find.byKey(const Key('backup-restore')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('backup-export')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-export')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('backup-password')), '1234');
    await tester.enterText(find.byKey(const Key('backup-password2')), '9999');
    await tester.tap(find.byKey(const Key('backup-password-ok')));
    await tester.pump();
    expect(find.text('Les deux mots de passe sont différents.'), findsOneWidget);
  });
}

Future<void> settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
