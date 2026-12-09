import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zelvora_tv/data/source_repository.dart';
import 'package:zelvora_tv/state/order_state.dart';
import 'package:zelvora_tv/state/profile_state.dart';
import 'package:zelvora_tv/state/sources_state.dart';

import 'helpers.dart';
import 'live_tv_test.dart' show addPlaylist;

/// Noms des chaînes dans l'ordre affiché à l'écran.
List<String> shownChannels(WidgetTester tester) {
  final container = ProviderScope.containerOf(tester.element(find.text('TV en direct').first));
  return [for (final c in container.read(visibleChannelsProvider)) c.name];
}

List<String> shownGroups(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.text('TV en direct').first)).read(liveCategoriesProvider).groups;

void main() {
  test('applyOrder garde l\'ordre choisi et met les nouveautés à la fin', () {
    expect(applyOrder(['a', 'b', 'c', 'd'], ['c', 'x', 'a'], (s) => s), ['c', 'a', 'b', 'd']);
    expect(applyOrder(['a', 'b'], const [], (s) => s), ['a', 'b']);
    expect(moveItem(['a', 'b', 'c'], 0, 2), ['b', 'c', 'a']);
    final o = ChannelOrder.decode(const ChannelOrder(
      countries: ['UK'],
      groups: ['Info'],
      channels: {'*': ['k1']},
      hiddenCategories: {'Démo'},
      hiddenChannels: {'k2'},
    ).encode());
    expect(o.countries, ['UK']);
    expect(o.channels['*'], ['k1']);
    expect(o.hiddenCategories, {'Démo'});
    expect(o.hiddenChannels, {'k2'});
    expect(ChannelOrder.decode('pas du json').isEmpty, isTrue);
  });

  testWidgets('Ranger, masquer et réinitialiser chaînes et catégories', (tester) async {
    final store = MemorySecureStore();
    await pumpApp(tester, store: store);
    await addPlaylist(tester, 'https://example.com/playlist.m3u');
    await tester.tap(find.text('TV en direct').first);
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Chaîne Démo 1', 'Chaîne Démo 2', 'Info Test']);
    expect(shownGroups(tester), ['Démo', 'Info']);

    // Mode Organiser : la dernière chaîne monte deux fois (flèches, comme à la télécommande).
    await tester.tap(find.byKey(const Key('organize-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Terminer'), findsOneWidget);
    Finder rowOf(String name) => find.byKey(ValueKey(name));
    Finder chanRow(String name) =>
        find.ancestor(of: find.text(name), matching: find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.contains('|')));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.descendant(of: chanRow('Info Test'), matching: find.byKey(const Key('order-up'))));
      await tester.pumpAndSettle();
    }
    expect(shownChannels(tester), ['Info Test', 'Chaîne Démo 1', 'Chaîne Démo 2']);

    // Catégorie « Info » avant « Démo ».
    await tester.tap(find.descendant(of: rowOf('Info'), matching: find.byKey(const Key('order-up'))));
    await tester.pumpAndSettle();
    expect(shownGroups(tester), ['Info', 'Démo']);

    // Masquer une chaîne : elle reste visible (grisée) tant qu'on organise.
    await tester.tap(find.descendant(of: chanRow('Chaîne Démo 2'), matching: find.byKey(const Key('order-hide'))));
    await tester.pumpAndSettle();
    expect(shownChannels(tester), hasLength(3));
    await tester.tap(find.byKey(const Key('organize-toggle')));
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Info Test', 'Chaîne Démo 1']);
    expect(find.text('Chaîne Démo 2'), findsNothing);
    expect(shownGroups(tester), ['Info', 'Démo']);

    // Enregistré sur l'appareil, et gardé après l'actualisation de la playlist.
    expect(store.data[kOrderKey], contains('Info'));
    final container = ProviderScope.containerOf(tester.element(find.text('TV en direct').first));
    await container.read(silentRefreshProvider)();
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Info Test', 'Chaîne Démo 1']);

    // Un autre profil a son propre ordre.
    final kid = await container.read(profilesProvider.notifier).add('Léa');
    await container.read(profilesProvider.notifier).select(kid.id);
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Chaîne Démo 1', 'Chaîne Démo 2', 'Info Test']);
    await container.read(profilesProvider.notifier).select(kMainProfileId);
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Info Test', 'Chaîne Démo 1']);

    // Réinitialiser : ordre d'origine et tout réapparaît.
    await tester.tap(find.byKey(const Key('organize-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('order-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('order-reset-confirm')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('organize-toggle')));
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Chaîne Démo 1', 'Chaîne Démo 2', 'Info Test']);
    expect(shownGroups(tester), ['Démo', 'Info']);
  });

  testWidgets('Glisser-déposer une chaîne avec la poignée', (tester) async {
    await pumpApp(tester);
    await addPlaylist(tester, 'https://example.com/playlist.m3u');
    await tester.tap(find.text('TV en direct').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('organize-toggle')));
    await tester.pumpAndSettle();
    final handles = find.byIcon(Icons.drag_indicator_rounded);
    // Les poignées des chaînes sont les 3 dernières (après pays et catégories).
    final first = handles.at(handles.evaluate().length - 3);
    final g = await tester.startGesture(tester.getCenter(first));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Chaîne Démo 2', 'Info Test', 'Chaîne Démo 1']);
  });

  testWidgets('Catégorie personnalisée : créer, ajouter, renommer, retirer, supprimer', (tester) async {
    final store = MemorySecureStore();
    await pumpApp(tester, store: store);
    await addPlaylist(tester, 'https://example.com/playlist.m3u');
    await tester.tap(find.text('TV en direct').first);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.text('TV en direct').first));
    await tester.tap(find.byKey(const Key('organize-toggle')));
    await tester.pumpAndSettle();

    // Recherche par catégorie d'origine (« Info ») puis par nom, cocher 2 chaînes de catégories différentes.
    await tester.enterText(find.widgetWithText(TextField, 'Rechercher une chaîne'), 'info');
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Info Test']);
    await tester.tap(find.byKey(const Key('select-all')));
    await tester.enterText(find.widgetWithText(TextField, 'Rechercher une chaîne'), 'démo 2');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('order-check')));
    await tester.enterText(find.widgetWithText(TextField, 'Rechercher une chaîne'), '');
    await tester.pumpAndSettle();
    expect(find.text('2 sélectionnées'), findsOneWidget);

    // Ajouter à une nouvelle catégorie.
    await tester.tap(find.byKey(const Key('selection-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-new')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-ok')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('group-name')), 'Caraïbes – Antilles');
    await tester.tap(find.byKey(const Key('group-name-ok')));
    await tester.pumpAndSettle();
    final g = container.read(channelOrderProvider).custom.single;
    expect(g.name, 'Caraïbes – Antilles');
    expect(g.channels, hasLength(2));
    expect(store.data[kOrderKey], contains('Caraïbes'));

    // Sa liste : les chaînes restent aussi dans leurs catégories d'origine.
    container.read(liveFilterProvider.notifier).setCategory(g.filter);
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Info Test', 'Chaîne Démo 2']);
    container.read(liveFilterProvider.notifier).setCategory('Info');
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Info Test']);

    // Pas de doublon si on ajoute à nouveau.
    await container.read(channelOrderProvider.notifier).addToGroups([g.id], ['x', ...g.channels]);
    expect(container.read(channelOrderProvider).custom.single.channels, hasLength(3));

    // Gardée après l'actualisation de la playlist.
    await container.read(silentRefreshProvider)();
    container.read(liveFilterProvider.notifier).setCategory(g.filter);
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Info Test', 'Chaîne Démo 2']);

    // Retirer une chaîne de la catégorie personnalisée.
    await tester.tap(find.byKey(const Key('order-check')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('selection-remove')));
    await tester.pumpAndSettle();
    expect(shownChannels(tester), ['Chaîne Démo 2']);

    // Renommer une catégorie d'origine, puis réinitialiser : le nom revient, la catégorie perso reste.
    await container.read(channelOrderProvider.notifier).rename('Info', 'Actualités');
    await tester.pumpAndSettle();
    expect(find.text('Actualités'), findsWidgets);
    await tester.tap(find.byKey(const Key('order-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('order-reset-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Actualités'), findsNothing);
    expect(container.read(channelOrderProvider).custom, hasLength(1));

    // Supprimer la catégorie perso par son menu : les chaînes d'origine ne bougent pas.
    final menu = find.descendant(of: find.byKey(ValueKey(g.filter)), matching: find.byKey(const Key('order-menu')));
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('group-delete-ok')));
    await tester.pumpAndSettle();
    expect(container.read(channelOrderProvider).custom, isEmpty);
    expect(container.read(liveFilterProvider).category, isNull);
    expect(shownChannels(tester), hasLength(3));
  });

  test('profil Enfant : une chaîne adulte ajoutée à une catégorie perso reste masquée', () {
    final data = ChannelsData([], const {});
    expect(customChannels(data, const CustomGroup(id: 'a', name: 'A', channels: ['adulte|1'])), isEmpty);
  });
}
