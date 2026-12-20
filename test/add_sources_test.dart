import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zelvora_tv/data/source_repository.dart';
import 'package:zelvora_tv/domain/iptv_source.dart';

import 'helpers.dart';
import 'live_tv_test.dart' show addPlaylist;

/// Ajout de sources quand un fournisseur est déjà choisi (aucune donnée réelle).
final _client = MockClient((r) async {
  if (r.url.host == 'site.test') {
    return http.Response('#EXTM3U\n#EXTINF:-1 group-title="Info",Chaine Site\nhttp://site.test/1.ts\n', 200);
  }
  if (r.url.host == 'example.com') {
    return http.Response('#EXTM3U\n#EXTINF:-1 group-title="Sport",Chaine Nouvelle\nhttp://example.com/1.ts\n', 200);
  }
  return http.Response('', 404);
});

void main() {
  testWidgets('playlist ajoutée alors qu’un fournisseur est choisi : visible tout de suite', (tester) async {
    final store = MemorySecureStore();
    await store.write(SourceRepository.storageKey, IptvSource.encodeList([
      IptvSource(id: 'site-p1', name: 'ZELVORA IPTV', kind: SourceKind.m3uUrl, location: 'http://site.test/l.m3u', addedAt: DateTime(2026), remoteId: 'p1'),
      IptvSource(id: 'autre', name: 'Autre', kind: SourceKind.m3uUrl, location: 'http://autre.test/l.m3u', addedAt: DateTime(2026)),
    ]));
    await pumpApp(tester, store: store, client: _client);
    await tester.tap(find.byKey(const Key('provider-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('provider-option-site-p1')));
    await tester.pumpAndSettle();

    await addPlaylist(tester, 'https://example.com/liste.m3u');
    expect(find.textContaining('example.com · 1 chaînes'), findsOneWidget);
    await tester.tap(find.text('TV en direct').first);
    await tester.pumpAndSettle();
    expect(find.text('Chaine Nouvelle'), findsWidgets);
  });

  testWidgets('case « Je certifie » oubliée : message clair au lieu d’un bouton inactif', (tester) async {
    await pumpApp(tester, client: _client);
    await tester.tap(find.text('Réglages').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Compte Xtream Codes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compte Xtream Codes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cochez « Je certifie'), findsOneWidget);
  });
}
