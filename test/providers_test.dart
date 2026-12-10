import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zelvora_tv/core/theme/app_theme.dart';
import 'package:zelvora_tv/data/source_repository.dart';
import 'package:zelvora_tv/domain/iptv_source.dart';
import 'package:zelvora_tv/features/shell/provider_selector.dart';
import 'package:zelvora_tv/state/provider_prefs.dart';
import 'package:zelvora_tv/state/sources_state.dart';

/// Deux fournisseurs de test (aucune donnée réelle).
final _client = MockClient((r) async {
  if (r.url.host == 'a.test') {
    return http.Response(
        '#EXTM3U\n'
        '#EXTINF:-1 tvg-id="tf1.fr" group-title="FR",TF1\nhttp://a.test/1.ts\n'
        '#EXTINF:-1 group-title="FR",Sport\nhttp://a.test/2.ts\n',
        200);
  }
  if (r.url.host == 'b.test') {
    return http.Response(
        '#EXTM3U\n'
        '#EXTINF:-1 tvg-id="tf1.fr" group-title="France",TF1\nhttp://b.test/1.ts\n'
        '#EXTINF:-1 group-title="France",Sport\nhttp://b.test/2.ts\n'
        '#EXTINF:-1 group-title="France",Cinéma\nhttp://b.test/3.ts\n',
        200);
  }
  return http.Response('', 404);
});

IptvSource _src(String id, String host, {String? remoteId}) => IptvSource(
    id: id, name: id.toUpperCase(), kind: SourceKind.m3uUrl, location: 'http://$host/l.m3u', addedAt: DateTime(2026), remoteId: remoteId);

void main() {
  late MemorySecureStore store;
  late ProviderContainer c;

  Future<void> setUpSources() async {
    store = MemorySecureStore();
    await store.write(SourceRepository.storageKey, IptvSource.encodeList([_src('a', 'a.test'), _src('b', 'b.test', remoteId: 'p1')]));
    c = ProviderContainer(overrides: [
      secureStoreProvider.overrideWithValue(store),
      sourceRepositoryProvider.overrideWithValue(SourceRepository(store: store, client: _client)),
    ]);
  }

  tearDown(() => c.dispose());

  test('un fournisseur ou tous : contenus filtrés, les autres libérés de la mémoire', () async {
    await setUpSources();
    expect((await c.read(channelsProvider.future)).channels, hasLength(5));
    await c.read(providerPrefsProvider.notifier).select('b');
    final only = await c.read(channelsProvider.future);
    expect(only.channels.map((e) => e.sourceId).toSet(), {'b'});
    expect(c.read(channelCacheProvider).keys, ['b']);
    await c.read(providerPrefsProvider.notifier).select(null);
    expect((await c.read(channelsProvider.future)).channels, hasLength(5));
  });

  test('doublons : même identifiant de guide et même nom masqués, jamais le nom seul', () async {
    await setUpSources();
    await c.read(providerPrefsProvider.notifier).setHideDuplicates(true);
    final ch = (await c.read(channelsProvider.future)).channels;
    // TF1 (tvg-id identique) n'apparaît qu'une fois, chez le fournisseur prioritaire (a).
    expect(ch.where((e) => e.name == 'TF1').map((e) => e.sourceId), ['a']);
    // « Sport » sans identifiant de guide : les deux restent.
    expect(ch.where((e) => e.name == 'Sport'), hasLength(2));
    // Priorité inversée : b devient prioritaire.
    await c.read(providerPrefsProvider.notifier).move(c.read(sourcesProvider).value!, 'b', -1);
    final ch2 = (await c.read(channelsProvider.future)).channels;
    expect(ch2.where((e) => e.name == 'TF1').map((e) => e.sourceId), ['b']);
  });

  test('défaut, désactivation, nom local et profils : mémorisés, non écrasés par le site', () async {
    await setUpSources();
    final p = c.read(providerPrefsProvider.notifier);
    await c.read(providerPrefsProvider.future);
    await p.setDefault('b');
    await p.setEnabled('a', false);
    expect((await c.read(usedSourcesProvider.future)).map((s) => s.id), ['b']);
    await c.read(sourcesProvider.notifier).rename('b', 'PRO 8KGHJM');
    // Synchro du site : nom distant changé, le nom local reste affiché.
    await c.read(sourcesProvider.notifier).reconcileRemote({'p1': (name: 'Nom du site', active: true)});
    final b = c.read(sourcesProvider).value!.firstWhere((s) => s.id == 'b');
    expect(b.displayName, 'PRO 8KGHJM');
    expect(b.name, 'Nom du site');

    // Redémarrage : le fournisseur par défaut est sélectionné.
    final c2 = ProviderContainer(overrides: [
      secureStoreProvider.overrideWithValue(store),
      sourceRepositoryProvider.overrideWithValue(SourceRepository(store: store, client: _client)),
    ]);
    addTearDown(c2.dispose);
    final prefs = await c2.read(providerPrefsProvider.future);
    expect(prefs.selected, 'b');
    expect(prefs.disabled, {'a'});
  });

  testWidgets('sélecteur utilisable à la télécommande', (tester) async {
    await tester.runAsync(setUpSources);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: AppTheme.dark(), home: const Scaffold(body: SizedBox(width: 280, child: ProviderSelector()))),
    ));
    await tester.runAsync(() async {
      await c.read(sourcesProvider.future);
      await c.read(providerPrefsProvider.future);
    });
    await tester.pumpAndSettle();
    expect(find.text('Tous les fournisseurs'), findsOneWidget);
    // Focus + touche OK de la télécommande.
    Focus.of(tester.element(find.byKey(const Key('provider-current')))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('provider-option-b')), findsOneWidget);
    await tester.tap(find.byKey(const Key('provider-option-b')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('provider-current')), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
  });
}
