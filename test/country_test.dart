import 'package:flutter_test/flutter_test.dart';
import 'package:zelvora_tv/data/m3u_parser.dart';
import 'package:zelvora_tv/domain/channel.dart';
import 'package:zelvora_tv/domain/country.dart';
import 'package:zelvora_tv/state/sources_state.dart';

String detect(String name, {String group = '', String? id, String? country}) =>
    Country.detect(name: name, group: group, tvgId: id, tvgCountry: country);

void main() {
  test('détection du pays à partir de la playlist', () {
    // Attribut tvg-country.
    expect(detect('Chaîne', country: 'FR'), 'FR');
    expect(detect('Chaîne', country: 'uk'), 'GB');
    // Préfixes de catégorie.
    expect(detect('Sport 1', group: 'FR| SPORTS'), 'FR');
    expect(detect('Sport 1', group: 'UK: Sports'), 'GB');
    expect(detect('Sport 1', group: '|DE| Sport'), 'DE');
    expect(detect('News', group: 'USA - News'), 'US');
    expect(detect('X', group: '[IT] Calcio'), 'IT');
    // Préfixes de nom.
    expect(detect('FR: TF1'), 'FR');
    expect(detect('|UK| BBC One'), 'GB');
    expect(detect('ES - La 1'), 'ES');
    expect(detect('PT: RTP 1'), 'PT');
    expect(detect('CH | RTS 1'), 'CH');
    expect(detect('BE: RTBF La Une'), 'BE');
    expect(detect('CA: TVA'), 'CA');
    // Fin de l'identifiant du guide.
    expect(detect('Das Erste', id: 'DasErste.de'), 'DE');
    expect(detect('BBC Two', id: 'BBCTwo.uk@HD'), 'GB');
    expect(detect('Rai 1', id: 'Rai1.it'), 'IT');
    // Pays écrit en toutes lettres.
    expect(detect('Sport 1', group: 'Sports France'), 'FR');
    expect(detect('La Une', group: 'Belgique'), 'BE');
    // Outre-mer : séparé de la France.
    expect(detect('Guadeloupe La 1ère', group: 'FR| DOM TOM'), 'GP');
    expect(detect('Martinique La 1ère', group: 'FR| DOM TOM'), 'MQ');
    expect(detect('ATV', group: 'Martinique'), 'MQ');
    // Chaînes connues sans indication.
    for (final n in ['TF1', 'France 2', 'France 3', 'M6', 'Arte', 'BFM TV', 'Canal+', 'TMC']) {
      expect(detect(n), 'FR', reason: n);
    }
    for (final n in ['BBC One', 'BBC Two', 'Channel 4', 'ITV', 'Sky Sports Main Event']) {
      expect(detect(n), 'GB', reason: n);
    }
    expect(detect('CNN'), 'US');
    // Inconnu -> Autres / Non classées.
    expect(detect('Ma Chaîne Locale'), '');
    expect(detect('IT Crowd Marathon'), '');
    expect(Country.label(''), 'Autres / Non classées');
  });

  test('ordre : France, Royaume-Uni, puis A à Z, Autres en dernier', () {
    final codes = ['US', '', 'GP', 'DE', 'GB', 'MQ', 'FR', 'BE', 'CH', 'ES', 'IT', 'CA', 'PT']
      ..sort((a, b) => Country.rank(a).compareTo(Country.rank(b)));
    expect(codes.map(Country.label), [
      'France', 'Royaume-Uni', 'Allemagne', 'Belgique', 'Canada', 'Espagne', 'États-Unis', 'Guadeloupe',
      'Italie', 'Martinique', 'Portugal', 'Suisse', 'Autres / Non classées',
    ]);
  });

  const playlist = '''#EXTM3U
#EXTINF:-1 group-title="Général",TF1
http://s/1.ts
#EXTINF:-1 group-title="UK",BBC Two
http://s/2.ts
#EXTINF:-1 group-title="Général",France 3
http://s/3.ts
#EXTINF:-1 tvg-id="cnn.us",CNN
http://s/4.ts
#EXTINF:-1 group-title="FR| Info",FR: BFM TV
http://s/5.ts
#EXTINF:-1 group-title="Général",Arte
http://s/6.ts
#EXTINF:-1 group-title="UK",BBC One
http://s/7.ts
#EXTINF:-1,Chaîne mystère
http://s/8.ts
#EXTINF:-1 group-title="DE",Das Erste
http://s/9.ts
#EXTINF:-1 group-title="Films",Un film
http://s/movie/u/p/10.mkv
#EXTINF:-1 group-title="Général",France 24
http://s/11.ts
#EXTINF:-1 group-title="Général",France 2
http://s/12.ts
#EXTINF:-1 group-title="Antilles",Guadeloupe La 1ère
http://s/13.ts
''';

  test('classement complet d’une playlist, sans perdre aucune chaîne', () {
    final parsed = M3uParser.parse(playlist);
    final sorted = Country.sortChannels(parsed);
    expect(sorted.length, parsed.length);
    expect(sorted.map((c) => c.url).toSet(), parsed.map((c) => c.url).toSet());
    expect(sorted.map((c) => c.name).toList(), [
      'Arte', 'FR: BFM TV', 'France 2', 'France 3', 'France 24', 'TF1', // France, A à Z
      'BBC One', 'BBC Two', // Royaume-Uni
      'Das Erste', // Allemagne
      'CNN', // États-Unis
      'Guadeloupe La 1ère', // Guadeloupe
      'Chaîne mystère', // Autres
      'Un film', // les films restent à la fin, dans leur ordre
    ]);

    final data = ChannelsData(sorted.where((c) => !isVodUrl(c.url)).toList(), const {});
    expect(data.countries, ['FR', 'GB', 'DE', 'US', 'GP', '']);
    final total = data.byCountry.values.fold<int>(0, (n, l) => n + l.length);
    expect(total, data.channels.length);
    // Les catégories d'origine restent disponibles.
    expect(data.byCategory['UK']!.length, 2);
  });

  test('grosse playlist : aucune chaîne perdue ni dupliquée', () {
    final prefixes = ['FR: ', 'UK: ', 'US: ', 'DE| ', '', 'XX ', 'ES - ', '|IT| '];
    final list = [
      for (var i = 0; i < 20000; i++)
        Channel(name: '${prefixes[i % prefixes.length]}Chaine ${20000 - i}', url: 'http://s/$i.ts', group: 'G${i % 30}'),
    ];
    final withCountry = [
      for (final c in list) Channel(name: c.name, url: c.url, group: c.group, country: Country.detect(name: c.name, group: c.group)),
    ];
    final sw = Stopwatch()..start();
    final sorted = Country.sortChannels(withCountry);
    // ignore: avoid_print
    print('Tri de 20 000 chaînes par pays : ${sw.elapsedMilliseconds} ms');
    expect(sorted.length, list.length);
    expect(sorted.map((c) => c.url).toSet().length, list.length);
    final data = ChannelsData(sorted, const {});
    expect(data.countries.first, 'FR');
    expect(data.countries[1], 'GB');
    expect(data.countries.last, '');
    for (final l in data.byCountry.values) {
      final keys = l.map((c) => Country.sortKey(c.name)).toList();
      expect(keys, [...keys]..sort());
    }
  });
}
