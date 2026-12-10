import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zelvora_tv/data/source_repository.dart';
import 'package:zelvora_tv/domain/iptv_source.dart';

import 'helpers.dart';

/// Deux fournisseurs distincts (aucune donnée réelle).
var slowPro = false;
final _client = MockClient((r) async {
  if (r.url.host == 'zelvora.test') {
    return http.Response('#EXTM3U\n#EXTINF:-1 group-title="Info",Chaine Zelvora\nhttp://zelvora.test/1.ts\n', 200);
  }
  if (r.url.host == 'pro.test') {
    if (slowPro) await Future<void>.delayed(const Duration(seconds: 5));
    return http.Response('#EXTM3U\n#EXTINF:-1 group-title="Sport",Chaine Pro\nhttp://pro.test/1.ts\n', 200);
  }
  return http.Response('', 404);
});

void main() {
  testWidgets('changer de fournisseur change immédiatement les chaînes et la lecture', (tester) async {
    final store = MemorySecureStore();
    await store.write(
        SourceRepository.storageKey,
        IptvSource.encodeList([
          IptvSource(id: 'pro', name: 'PRO 8KGHJM', kind: SourceKind.m3uUrl, location: 'http://pro.test/l.m3u', addedAt: DateTime(2026)),
          IptvSource(
              id: 'site-p1',
              name: 'ZELVORA IPTV',
              kind: SourceKind.m3uUrl,
              location: 'http://zelvora.test/l.m3u',
              addedAt: DateTime(2026),
              remoteId: 'p1'),
          IptvSource(id: 'panne', name: 'En panne', kind: SourceKind.m3uUrl, location: 'http://panne.test/l.m3u', addedAt: DateTime(2026)),
        ]));
    final playback = await pumpApp(tester, store: store, client: _client);
    await tester.tap(find.text('TV en direct').first);
    await tester.pumpAndSettle();
    expect(find.text('Chaine Pro'), findsWidgets);
    expect(find.text('Chaine Zelvora'), findsWidgets);
    expect(playback.played, isEmpty);

    Future<void> choose(String key) async {
      await tester.tap(find.byKey(const Key('provider-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('provider-option-$key')));
      await tester.pumpAndSettle();
    }

    await choose('site-p1');
    expect(find.text('Chaine Pro'), findsNothing);
    expect(find.text('Chaine Zelvora'), findsWidgets);
    await tester.tap(find.text('Chaine Zelvora').first);
    await tester.pumpAndSettle();
    expect(playback.played.last.url, 'http://zelvora.test/1.ts');

    slowPro = true;
    await tester.tap(find.byKey(const Key('provider-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('provider-option-pro')));
    await tester.pump(const Duration(milliseconds: 300));
    // Pendant le chargement : plus aucune chaîne de l'ancien fournisseur.
    expect(find.text('Chaine Zelvora'), findsNothing);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 6)));
    await tester.pumpAndSettle();
    expect(find.text('Chaine Zelvora'), findsNothing);
    expect(find.text('Chaine Pro'), findsWidgets);
    expect(find.text('« PRO 8KGHJM » : 1 chaîne'), findsOneWidget);

    // Fournisseur en panne : message explicite, aucun contenu de l'ancien fournisseur.
    await choose('panne');
    expect(find.byKey(const Key('provider-load-error')), findsOneWidget);
    expect(find.text('Chaine Pro'), findsNothing);
  });
}
