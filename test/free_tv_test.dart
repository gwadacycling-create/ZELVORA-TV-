import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zelvora_tv/data/source_repository.dart';
import 'package:zelvora_tv/domain/free_tv.dart';
import 'package:zelvora_tv/features/free_tv/embed_player.dart';
import 'package:zelvora_tv/features/free_tv/free_tv_player_page.dart';
import 'package:zelvora_tv/state/free_tv_state.dart';

import 'helpers.dart';

/// Lecteur intégré factice : la vue web n'existe pas dans les tests.
class FakeEmbeds {
  final opened = <String>[];
  final callbacks = <String, ValueChanged<EmbedStatus>>{};
  Widget build(FreeTvChannel c, ValueChanged<EmbedStatus> onStatus, EmbedPlayerController ctl) {
    opened.add(c.id);
    callbacks[c.id] = onStatus;
    return ColoredBox(key: Key('embed-${c.id}'), color: Colors.black, child: const SizedBox.expand());
  }
}

Map<String, dynamic> siteCatalog() => {
      'updatedAt': '2026-12-22T18:00:00Z',
      'categories': [
        {'id': 'guadeloupe', 'name': 'Guadeloupe', 'flag': 'GP', 'order': 1},
        {'id': 'martinique', 'name': 'Martinique', 'flag': 'MQ', 'order': 2},
        {'id': 'france', 'name': 'France', 'flag': 'FR', 'order': 4},
        {'id': 'caraibes', 'name': 'Caraïbes', 'icon': 'palm', 'order': 5},
      ],
      'channels': [
        {'id': 'canal10', 'name': 'Canal 10', 'category': 'guadeloupe', 'mode': 'youtube', 'youtubeChannelId': 'UCa', 'order': 1},
        {'id': 'franceinfo', 'name': 'franceinfo', 'category': 'france', 'mode': 'youtube', 'videoId': 'NG7', 'order': 1},
        // Fiche préparée mais désactivée : invisible.
        {'id': 'atv', 'name': 'ATV', 'category': 'martinique', 'mode': 'hls', 'url': 'https://example.com/atv.m3u8', 'enabled': false},
        // Mode inconnu de cette version : ignoré sans erreur.
        {'id': 'futur', 'name': 'Futur', 'category': 'caraibes', 'mode': 'hologramme', 'url': 'https://x'},
        // HLS non sécurisé refusé.
        {'id': 'http', 'name': 'HTTP', 'category': 'caraibes', 'mode': 'hls', 'url': 'http://example.com/x.m3u8'},
      ],
    };

http.Client siteClient(Map<String, dynamic>? catalog, {List<String>? reports}) => MockClient((req) async {
      if (req.url.path == '/api/free-tv/catalog') {
        if (catalog == null) return http.Response('not found', 404);
        return http.Response.bytes(utf8.encode(jsonEncode(catalog)), 200, headers: {'content-type': 'application/json'});
      }
      if (req.url.path == '/api/free-tv/report') {
        reports?.add(req.body);
        return http.Response('{}', 200);
      }
      return http.Response('not found', 404);
    });

void main() {
  test('Catalogue : catégories vides masquées, fiches désactivées ou inconnues ignorées', () {
    final c = FreeTvCatalog.fromJson(siteCatalog());
    expect([for (final x in c.active) x.id], ['canal10', 'franceinfo']);
    expect([for (final x in c.visibleCategories) x.id], ['guadeloupe', 'france']);
    expect(c.channels.any((x) => x.id == 'atv' && !x.enabled), isTrue);
    expect(c.channels.any((x) => x.id == 'futur' || x.id == 'http'), isFalse);
  });

  test('Page du lecteur : identité de l\'application envoyée à YouTube, aucune clé secrète', () {
    final html = embedPageHtml(kDefaultFreeTvCatalog.channels.first);
    expect(html, contains('strict-origin-when-cross-origin'));
    expect(html, contains('UULV')); // liste officielle des directs de la chaîne
    expect(html, contains('isLive === true')); // jamais une vidéo enregistrée
    expect(html.toLowerCase(), isNot(contains('key=')));
    expect(kEmbedOrigin, 'https://com.zelvora.tv');
  });

  testWidgets('TV gratuite : catalogue du site, lecture, direct, chaîne suivante, favoris', (tester) async {
    final store = MemorySecureStore();
    final embeds = FakeEmbeds();
    final reports = <String>[];
    await pumpApp(tester, store: store, extraOverrides: [
      freeTvApiProvider.overrideWithValue(FreeTvApi(client: siteClient(siteCatalog(), reports: reports))),
      freeTvEmbedBuilderProvider.overrideWithValue(embeds.build),
    ]);

    await tester.tap(find.text('TV gratuite').first);
    await tester.pumpAndSettle();
    expect(find.text('Canal 10'), findsOneWidget);
    expect(find.text('franceinfo'), findsOneWidget);
    expect(find.text('ATV'), findsNothing); // désactivée
    expect(find.text('Martinique'), findsNothing); // catégorie sans chaîne masquée
    expect(store.data[kFreeTvCatalogKey], contains('canal10')); // copie locale

    // Favori depuis la liste.
    await tester.tap(find.descendant(of: find.byKey(const Key('freetv-franceinfo')), matching: find.byIcon(Icons.favorite_border_rounded)));
    await tester.pumpAndSettle();
    expect(store.data[kFreeTvFavoritesKey], '["franceinfo"]');
    expect(find.text('Favoris'), findsWidgets);

    // Ouverture : recherche du direct, puis direct confirmé.
    await tester.tap(find.text('Canal 10'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(embeds.opened, ['canal10']);
    expect(find.text('Recherche du direct…'), findsOneWidget);
    embeds.callbacks['canal10']!(const EmbedStatus(EmbedPhase.playing, title: 'Morning Talk', videoId: 'v1'));
    await tester.pumpAndSettle();
    expect(find.text('EN DIRECT'), findsOneWidget);
    expect(find.text('Morning Talk'), findsOneWidget);

    // Le direct se termine.
    embeds.callbacks['canal10']!(const EmbedStatus(EmbedPhase.ended));
    await tester.pumpAndSettle();
    expect(find.text('Le direct est terminé'), findsOneWidget);
    expect(find.text('EN DIRECT'), findsNothing);

    // Télécommande : chaîne suivante, avec son lecteur neuf.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 300));
    expect(embeds.opened.last, 'franceinfo');
    embeds.callbacks['franceinfo']!(const EmbedStatus(EmbedPhase.noLive));
    await tester.pumpAndSettle();
    expect(find.text('Aucun direct actuellement'), findsOneWidget);

    // Erreur de lecture : message clair et signalement au site.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // OK = réessayer
    await tester.pump(const Duration(milliseconds: 300));
    expect(embeds.opened.where((e) => e == 'franceinfo').length, 2);
    embeds.callbacks['franceinfo']!(const EmbedStatus(EmbedPhase.error, error: '150'));
    await tester.pumpAndSettle();
    expect(find.textContaining('n\'autorise pas la lecture'), findsOneWidget);
    expect(reports.single, contains('franceinfo'));

    // F : retire des favoris ; Retour : liste des chaînes.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(store.data[kFreeTvFavoritesKey], '[]');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Chaînes officielles en direct, sans abonnement ni compte.'), findsOneWidget);
  });

  testWidgets('TV gratuite hors ligne : catalogue intégré (Canal 10 et franceinfo)', (tester) async {
    await pumpApp(tester, extraOverrides: [
      freeTvApiProvider.overrideWithValue(FreeTvApi(client: siteClient(null))),
      freeTvEmbedBuilderProvider.overrideWithValue(FakeEmbeds().build),
    ]);
    await tester.tap(find.text('TV gratuite').first);
    await tester.pumpAndSettle();
    expect(find.text('Canal 10'), findsOneWidget);
    expect(find.text('franceinfo'), findsOneWidget);
    expect(find.text('Guadeloupe'), findsWidgets);
    expect(find.text('Guyane'), findsNothing);
  });
}
