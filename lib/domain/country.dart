import 'channel.dart';

/// Pays (ou région) d'une chaîne, deviné à partir des informations de la playlist.
///
/// Code : ISO à 2 lettres en majuscules (FR, GB, US...), ou une région
/// (ARAB, LATAM, AFR, EXYU). Chaîne vide = pays inconnu (« Autres / Non classées »).
class Country {
  Country._();

  /// Nom affiché pour les chaînes dont le pays est inconnu.
  static const unknownLabel = 'Autres / Non classées';

  /// Noms français des pays et régions reconnus.
  static const names = <String, String>{
    'FR': 'France', 'GB': 'Royaume-Uni', 'US': 'États-Unis', 'DE': 'Allemagne', 'BE': 'Belgique',
    'CA': 'Canada', 'ES': 'Espagne', 'IT': 'Italie', 'PT': 'Portugal', 'CH': 'Suisse',
    'NL': 'Pays-Bas', 'LU': 'Luxembourg', 'MC': 'Monaco', 'AT': 'Autriche', 'IE': 'Irlande',
    'PL': 'Pologne', 'RO': 'Roumanie', 'RU': 'Russie', 'UA': 'Ukraine', 'TR': 'Turquie',
    'GR': 'Grèce', 'SE': 'Suède', 'NO': 'Norvège', 'DK': 'Danemark', 'FI': 'Finlande',
    'IS': 'Islande', 'HU': 'Hongrie', 'CZ': 'Tchéquie', 'SK': 'Slovaquie', 'HR': 'Croatie',
    'RS': 'Serbie', 'BA': 'Bosnie-Herzégovine', 'SI': 'Slovénie', 'AL': 'Albanie', 'MK': 'Macédoine du Nord',
    'BG': 'Bulgarie', 'CY': 'Chypre', 'MT': 'Malte', 'MA': 'Maroc', 'DZ': 'Algérie',
    'TN': 'Tunisie', 'EG': 'Égypte', 'SA': 'Arabie saoudite', 'AE': 'Émirats arabes unis', 'QA': 'Qatar',
    'LB': 'Liban', 'IL': 'Israël', 'IR': 'Iran', 'IN': 'Inde', 'PK': 'Pakistan',
    'BD': 'Bangladesh', 'CN': 'Chine', 'HK': 'Hong Kong', 'TW': 'Taïwan', 'JP': 'Japon', 'KR': 'Corée du Sud',
    'TH': 'Thaïlande', 'VN': 'Viêt Nam', 'PH': 'Philippines', 'ID': 'Indonésie', 'MY': 'Malaisie',
    'AU': 'Australie', 'NZ': 'Nouvelle-Zélande', 'BR': 'Brésil', 'MX': 'Mexique', 'CO': 'Colombie',
    'CL': 'Chili', 'PE': 'Pérou', 'VE': 'Venezuela', 'HT': 'Haïti', 'DO': 'République dominicaine',
    'CU': 'Cuba', 'JM': 'Jamaïque', 'TT': 'Trinité-et-Tobago', 'CM': 'Cameroun', 'CI': 'Côte d’Ivoire',
    'SN': 'Sénégal', 'CD': 'RD Congo', 'CG': 'Congo', 'GA': 'Gabon', 'ML': 'Mali',
    'BF': 'Burkina Faso', 'GN': 'Guinée', 'BJ': 'Bénin', 'TG': 'Togo', 'NG': 'Nigeria',
    'GH': 'Ghana', 'ZA': 'Afrique du Sud', 'KE': 'Kenya', 'MG': 'Madagascar', 'MU': 'Maurice',
    'GP': 'Guadeloupe', 'MQ': 'Martinique', 'GF': 'Guyane', 'RE': 'La Réunion', 'YT': 'Mayotte',
    'PF': 'Polynésie française', 'NC': 'Nouvelle-Calédonie', 'AM': 'Arménie', 'GE': 'Géorgie', 'AZ': 'Azerbaïdjan',
    'KZ': 'Kazakhstan', 'AF': 'Afghanistan', 'IQ': 'Irak', 'SY': 'Syrie', 'JO': 'Jordanie', 'KW': 'Koweït',
    'ARAB': 'Monde arabe', 'LATAM': 'Amérique latine', 'AFR': 'Afrique', 'EXYU': 'Ex-Yougoslavie',
  };

  /// Régions (sans drapeau de pays).
  static bool isRegion(String code) => code.length > 2;

  /// Nom affiché du pays.
  static String label(String code) => code.isEmpty ? unknownLabel : names[code] ?? code;

  /// Ordre d'affichage : France, Royaume-Uni, puis les autres de A à Z, puis « Autres ».
  static int rank(String code) {
    if (code == 'FR') return 0;
    if (code == 'GB') return 1;
    if (code.isEmpty) return 1 << 20;
    return 2 + (_alphaRank[code] ?? _alphaRank.length);
  }

  static final Map<String, int> _alphaRank = () {
    final codes = names.keys.where((c) => c != 'FR' && c != 'GB').toList()
      ..sort((a, b) => fold(names[a]!).compareTo(fold(names[b]!)));
    return {for (var i = 0; i < codes.length; i++) codes[i]: i};
  }();

  // ------------------------------------------------------------------
  // Détection
  // ------------------------------------------------------------------

  /// Préfixes et mots courants des playlists -> code pays.
  static const _aliases = <String, String>{
    'UK': 'GB', 'GBR': 'GB', 'ENG': 'GB', 'FRA': 'FR', 'FRE': 'FR', 'USA': 'US', 'GER': 'DE', 'DEU': 'DE',
    'BEL': 'BE', 'CAN': 'CA', 'ESP': 'ES', 'SPA': 'ES', 'ITA': 'IT', 'POR': 'PT', 'PRT': 'PT', 'SUI': 'CH',
    'CHE': 'CH', 'NED': 'NL', 'NLD': 'NL', 'HOL': 'NL', 'LUX': 'LU', 'AUT': 'AT', 'IRL': 'IE', 'POL': 'PL',
    'ROU': 'RO', 'ROM': 'RO', 'RUS': 'RU', 'UKR': 'UA', 'TUR': 'TR', 'GRE': 'GR', 'GRC': 'GR', 'SWE': 'SE',
    'NOR': 'NO', 'DEN': 'DK', 'DNK': 'DK', 'FIN': 'FI', 'HUN': 'HU', 'CZE': 'CZ', 'SVK': 'SK', 'CRO': 'HR',
    'HRV': 'HR', 'SRB': 'RS', 'ALB': 'AL', 'BUL': 'BG', 'BGR': 'BG', 'MAR': 'MA', 'ALG': 'DZ', 'DZA': 'DZ',
    'TUN': 'TN', 'EGY': 'EG', 'KSA': 'SA', 'UAE': 'AE', 'IND': 'IN', 'PAK': 'PK', 'CHN': 'CN', 'JPN': 'JP',
    'KOR': 'KR', 'THA': 'TH', 'VNM': 'VN', 'PHI': 'PH', 'AUS': 'AU', 'NZL': 'NZ', 'BRA': 'BR', 'MEX': 'MX',
    'COL': 'CO', 'CHL': 'CL', 'PER': 'PE', 'HAI': 'HT', 'CMR': 'CM', 'SEN': 'SN', 'NGA': 'NG', 'RSA': 'ZA',
    'GLP': 'GP', 'MTQ': 'MQ', 'GUF': 'GF', 'REU': 'RE', 'AR': 'ARAB', 'ARA': 'ARAB', 'ARAB': 'ARAB',
    'ARABIC': 'ARAB', 'LAT': 'LATAM', 'LATIN': 'LATAM', 'LATINO': 'LATAM', 'AFR': 'AFR', 'AFRICA': 'AFR',
    'EXYU': 'EXYU', 'EX-YU': 'EXYU', 'YU': 'EXYU', 'QC': 'CA',
  };

  /// Noms de pays écrits en toutes lettres (sans accents, en minuscules).
  static const _words = <String, String>{
    'france': 'FR', 'francais': 'FR', 'french': 'FR', 'royaume-uni': 'GB', 'united kingdom': 'GB',
    'england': 'GB', 'angleterre': 'GB', 'british': 'GB', 'etats-unis': 'US', 'united states': 'US',
    'usa': 'US', 'americain': 'US', 'allemagne': 'DE', 'germany': 'DE', 'deutschland': 'DE', 'german': 'DE',
    'belgique': 'BE', 'belgium': 'BE', 'belgie': 'BE', 'canada': 'CA', 'quebec': 'CA', 'espagne': 'ES',
    'spain': 'ES', 'espana': 'ES', 'spanish': 'ES', 'italie': 'IT', 'italy': 'IT', 'italia': 'IT',
    'portugal': 'PT', 'suisse': 'CH', 'switzerland': 'CH', 'schweiz': 'CH', 'pays-bas': 'NL',
    'netherlands': 'NL', 'nederland': 'NL', 'luxembourg': 'LU', 'autriche': 'AT', 'austria': 'AT',
    'irlande': 'IE', 'ireland': 'IE', 'pologne': 'PL', 'poland': 'PL', 'polska': 'PL', 'roumanie': 'RO',
    'romania': 'RO', 'russie': 'RU', 'russia': 'RU', 'ukraine': 'UA', 'turquie': 'TR', 'turkey': 'TR',
    'turkiye': 'TR', 'grece': 'GR', 'greece': 'GR', 'suede': 'SE', 'sweden': 'SE', 'norvege': 'NO',
    'norway': 'NO', 'danemark': 'DK', 'denmark': 'DK', 'finlande': 'FI', 'finland': 'FI', 'maroc': 'MA',
    'morocco': 'MA', 'algerie': 'DZ', 'algeria': 'DZ', 'tunisie': 'TN', 'tunisia': 'TN', 'bresil': 'BR',
    'brazil': 'BR', 'brasil': 'BR', 'mexique': 'MX', 'mexico': 'MX', 'haiti': 'HT', 'inde': 'IN',
    'india': 'IN', 'guadeloupe': 'GP', 'martinique': 'MQ', 'guyane': 'GF', 'reunion': 'RE', 'mayotte': 'YT',
    'polynesie': 'PF', 'caledonie': 'NC', 'afrique': 'AFR', 'africa': 'AFR', 'arabic': 'ARAB',
    'arabe': 'ARAB', 'latino': 'LATAM', 'cameroun': 'CM', 'cameroon': 'CM', 'senegal': 'SN',
  };

  /// Territoires d'outre-mer : prioritaires sur la France quand ils sont nommés.
  static const _territories = <String, String>{
    'guadeloupe': 'GP', 'martinique': 'MQ', 'guyane': 'GF', 'reunion': 'RE', 'mayotte': 'YT',
    'polynesie': 'PF', 'caledonie': 'NC', 'tahiti': 'PF',
  };

  /// Chaînes très connues, reconnues même sans aucune indication de pays.
  static final _known = <RegExp, String>{
    RegExp(r'^(tf1|tmc|tfx|m6|w9|6ter|gulli|c8|cstar|cnews|lci|franceinfo|arte|bfm|rmc|nrj ?12|cherie 25|'
        r'paris premiere|canal\+|france ?[2345o]\b|france ?24|tv5 ?monde|rtl ?9|teva|eurosport [12]\b|l.?equipe)'): 'FR',
    RegExp(r'^(bbc|itv|channel ?[45]\b|e4\b|more4|film4|dave\b|sky (one|news|sports|cinema|atlantic|max|showcase|arts|comedy|crime|witness|documentaries|nature|history|kids))'):
        'GB',
    RegExp(r'^(abc|nbc|cbs|fox news|cnn\b|espn|msnbc|amc\b|tnt\b|hbo\b|pbs\b|cw\b)'): 'US',
  };

  /// Mots de 2 lettres trop courants pour être pris comme pays quand ils sont
  /// seulement suivis d'un espace (« IT Crowd », « NO LIMIT »...).
  static const _riskyWithSpace = {'IN', 'IT', 'NO', 'IS', 'AT', 'BE', 'ME', 'MY', 'AM', 'AS', 'BY', 'DO', 'GO', 'SO', 'TO', 'TV'};

  static String? _code(String token) {
    final t = token.toUpperCase();
    final a = _aliases[t];
    if (a != null) return a;
    if (t.length == 2 && names.containsKey(t)) return t;
    return null;
  }

  static final _prefix = RegExp(r'^[\s|\[\(\{★●•#*~-]*([A-Za-z]{2,6}(?:-[A-Za-z]{2})?)\s*([|:\]\)\}/-]|\s|$)');
  static final _suffix = RegExp(r'[\s\[\(|]([A-Z]{2,3})[\]\)|]?\s*$');

  /// Préfixe pays au début d'un texte (« FR: », « |UK| », « [DE] », « USA - »...).
  /// Renvoie le code et la longueur du préfixe (pour l'ignorer au tri).
  static (String, int)? prefixOf(String s) {
    final m = _prefix.firstMatch(s);
    if (m == null) return null;
    final token = m.group(1)!;
    final sep = m.group(2)!;
    final spaceOnly = sep.trim().isEmpty;
    if (spaceOnly) {
      // Avec un simple espace : seulement un code écrit en majuscules, et pas un mot courant.
      if (token != token.toUpperCase() || _riskyWithSpace.contains(token)) return null;
    }
    final code = _code(token);
    if (code == null) return null;
    return (code, m.end);
  }

  static String? _fromWords(String folded, Map<String, String> table) {
    for (final e in table.entries) {
      final i = folded.indexOf(e.key);
      if (i < 0) continue;
      final before = i == 0 ? ' ' : folded[i - 1];
      final endI = i + e.key.length;
      final after = endI >= folded.length ? ' ' : folded[endI];
      if (!_isLetter(before) && !_isLetter(after)) return e.value;
    }
    return null;
  }

  static bool _isLetter(String c) => c.toLowerCase() != c.toUpperCase();

  /// Les catégories se répètent beaucoup : leur analyse est gardée en mémoire.
  static final _groups = <String, ({String? territory, String? prefix, String? word})>{};
  static ({String? territory, String? prefix, String? word}) _groupInfo(String group) {
    final cached = _groups[group];
    if (cached != null) return cached;
    if (_groups.length > 20000) _groups.clear();
    final f = fold(group);
    return _groups[group] = group.isEmpty
        ? (territory: null, prefix: null, word: null)
        : (territory: _fromWords(f, _territories), prefix: prefixOf(group)?.$1, word: _fromWords(f, _words));
  }

  /// Devine le pays d'une chaîne. Chaîne vide si rien ne permet de le savoir.
  static String detect({required String name, String group = '', String? tvgId, String? tvgCountry}) {
    // 1. Attribut explicite tvg-country="FR" (ou « FR;BE », « France »).
    if (tvgCountry != null && tvgCountry.trim().isNotEmpty) {
      final first = tvgCountry.split(RegExp(r'[;,|/ ]')).firstWhere((s) => s.isNotEmpty, orElse: () => '');
      final c = _code(first) ?? _words[fold(tvgCountry)];
      if (c != null) return c;
    }
    final fName = fold(name);
    final g = _groupInfo(group);
    // 2. Territoire d'outre-mer cité dans le nom ou la catégorie (« Guadeloupe La 1ère »).
    final terr = _fromWords(fName, _territories) ?? g.territory;
    if (terr != null) return terr;
    // 3. Préfixe dans le nom, puis dans la catégorie.
    final p = prefixOf(name)?.$1 ?? g.prefix;
    if (p != null) return p;
    // 4. Code en fin de nom (« TF1 FR », « BBC One (UK) »).
    final s = _suffix.firstMatch(name);
    if (s != null) {
      final c = _code(s.group(1)!);
      if (c != null && !_riskyWithSpace.contains(s.group(1))) return c;
    }
    // 5. Pays écrit en toutes lettres dans la catégorie (« Sports France », « Belgique »).
    if (g.word != null) return g.word!;
    // 6. Fin de l'identifiant du guide TV (« tf1.fr », « BBCOne.uk@HD »).
    if (tvgId != null && tvgId.isNotEmpty) {
      var id = tvgId;
      final at = id.indexOf('@');
      if (at >= 0) id = id.substring(0, at);
      final dot = id.lastIndexOf('.');
      if (dot >= 0 && dot < id.length - 1) {
        final ext = id.substring(dot + 1).toUpperCase();
        if (ext != 'TV' && ext != 'HD') {
          final c = ext == 'UK' ? 'GB' : (ext.length == 2 && names.containsKey(ext) ? ext : null);
          if (c != null) return c;
        }
      }
    }
    // 7. Chaînes très connues.
    for (final e in _known.entries) {
      if (e.key.hasMatch(fName)) return e.value;
    }
    return '';
  }

  // ------------------------------------------------------------------
  // Tri
  // ------------------------------------------------------------------

  /// Minuscules sans accents.
  static String fold(String s) {
    final l = s.toLowerCase();
    if (!_accented.hasMatch(l)) return l;
    final b = StringBuffer();
    for (final r in l.runes) {
      final ch = String.fromCharCode(r);
      b.write(_plain[ch] ?? ch);
    }
    return b.toString();
  }

  static final _accented = RegExp(r'[^\x00-\x7f]');
  static const _plain = {
    'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', 'å': 'a', 'ç': 'c', 'é': 'e', 'è': 'e', 'ê': 'e',
    'ë': 'e', 'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o',
    'õ': 'o', 'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y', 'œ': 'oe', 'æ': 'ae', 'ß': 'ss',
    '’': "'",
  };

  static final _digits = RegExp(r'\d+');
  static final _junkStart = RegExp(r'^[^a-z0-9]+');

  /// Clé de tri d'un nom : sans le préfixe pays, sans accents, et avec les
  /// nombres dans le bon ordre (« France 2 » avant « France 24 »).
  static String sortKey(String name) {
    final p = prefixOf(name);
    final rest = p == null ? name : name.substring(p.$2);
    return fold(rest).replaceFirst(_junkStart, '').replaceAllMapped(_digits, (m) => m.group(0)!.padLeft(6, '0'));
  }

  /// Range les chaînes par pays (France, Royaume-Uni, puis A à Z, « Autres » en dernier)
  /// et par nom de A à Z dans chaque pays. Aucune chaîne n'est retirée.
  /// Les films et épisodes gardent leur ordre d'origine, à la fin.
  static List<Channel> sortChannels(List<Channel> channels) {
    final vod = <Channel>[];
    final keyed = <(int, String, int, Channel)>[];
    for (var i = 0; i < channels.length; i++) {
      final c = channels[i];
      if (c.vod || isVodUrl(c.url)) {
        vod.add(c);
      } else {
        keyed.add((rank(c.country), sortKey(c.name), i, c));
      }
    }
    keyed.sort((a, b) {
      final r = a.$1.compareTo(b.$1);
      if (r != 0) return r;
      final n = a.$2.compareTo(b.$2);
      return n != 0 ? n : a.$3.compareTo(b.$3);
    });
    return [for (final k in keyed) k.$4, ...vod];
  }
}
