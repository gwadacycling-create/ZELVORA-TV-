/// Rubrique « TV gratuite » : chaînes officielles lues sans abonnement IPTV.
///
/// Le catalogue vient du site zelvoratv.fr (modifiable sans mise à jour de
/// l'application) ; une copie est gardée sur l'appareil et un catalogue de
/// départ est intégré pour le premier lancement hors ligne.
library;

/// Mode de lecture d'une chaîne gratuite.
enum FreeTvMode {
  /// Lecteur YouTube officiel intégré (direct publié par la chaîne).
  youtube,

  /// Lecteur Dailymotion officiel intégré.
  dailymotion,

  /// Flux HLS/M3U8 autorisé par écrit, lu par le lecteur ZELVORA.
  hls,

  /// Page de lecteur officielle fournie par un partenaire (intégrée telle quelle).
  partner;

  static FreeTvMode? parse(Object? v) => switch ('$v'.toLowerCase()) {
        'youtube' => youtube,
        'dailymotion' => dailymotion,
        'hls' || 'm3u8' => hls,
        'partner' || 'partenaire' => partner,
        _ => null, // mode inconnu (ajouté au site plus tard) : chaîne ignorée
      };
}

class FreeTvCategory {
  const FreeTvCategory({required this.id, required this.name, this.flag = '', this.icon = '', this.order = 0});

  final String id;
  final String name;

  /// Code pays ISO pour le drapeau (GP, MQ, GF, FR…), vide sinon.
  final String flag;

  /// Icône quand il n'y a pas de drapeau : 'palm' (Caraïbes), 'globe'…
  final String icon;
  final int order;

  factory FreeTvCategory.fromJson(Map<String, dynamic> j) => FreeTvCategory(
        id: '${j['id']}',
        name: '${j['name'] ?? j['id']}',
        flag: '${j['flag'] ?? ''}'.toUpperCase(),
        icon: '${j['icon'] ?? ''}',
        order: (j['order'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'flag': flag, 'icon': icon, 'order': order};
}

class FreeTvChannel {
  const FreeTvChannel({
    required this.id,
    required this.name,
    required this.category,
    required this.mode,
    this.logo,
    this.order = 0,
    this.enabled = true,
    this.youtubeChannelId,
    this.videoId,
    this.url,
    this.description = '',
  });

  final String id;
  final String name;
  final String category;
  final FreeTvMode mode;
  final String? logo;
  final int order;
  final bool enabled;

  /// YouTube : identifiant de la chaîne (UC…), pour retrouver le direct en cours
  /// même quand son identifiant de vidéo change.
  final String? youtubeChannelId;

  /// YouTube / Dailymotion : vidéo du direct connue (vérifiée avant lecture).
  final String? videoId;

  /// HLS ou lecteur partenaire : adresse du flux / de la page de lecture.
  final String? url;
  final String description;

  /// Ne garde que les fiches lisibles par cette version de l'application.
  static FreeTvChannel? fromJson(Map<String, dynamic> j) {
    final mode = FreeTvMode.parse(j['mode']);
    if (mode == null) return null;
    String? s(String k) {
      final v = j[k];
      return v == null || '$v'.trim().isEmpty ? null : '$v'.trim();
    }

    final c = FreeTvChannel(
      id: '${j['id']}',
      name: '${j['name'] ?? ''}',
      category: '${j['category'] ?? 'international'}',
      mode: mode,
      logo: s('logo'),
      order: (j['order'] as num?)?.toInt() ?? 0,
      enabled: j['enabled'] != false,
      youtubeChannelId: s('youtubeChannelId'),
      videoId: s('videoId'),
      url: s('url'),
      description: '${j['description'] ?? ''}',
    );
    final playable = switch (mode) {
      FreeTvMode.youtube => c.youtubeChannelId != null || c.videoId != null,
      FreeTvMode.dailymotion => c.videoId != null,
      FreeTvMode.hls || FreeTvMode.partner => c.url != null && c.url!.startsWith('https://'),
    };
    return playable && c.id.isNotEmpty && c.name.isNotEmpty ? c : null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'mode': mode.name,
        'logo': logo,
        'order': order,
        'enabled': enabled,
        'youtubeChannelId': youtubeChannelId,
        'videoId': videoId,
        'url': url,
        'description': description,
      };
}

class FreeTvCatalog {
  const FreeTvCatalog({required this.categories, required this.channels, this.updatedAt});

  final List<FreeTvCategory> categories;
  final List<FreeTvChannel> channels;
  final DateTime? updatedAt;

  factory FreeTvCatalog.fromJson(Map<String, dynamic> j) {
    final cats = [
      for (final c in (j['categories'] as List? ?? const []))
        if (c is Map) FreeTvCategory.fromJson(c.cast<String, dynamic>()),
    ];
    final chans = [
      for (final c in (j['channels'] as List? ?? const []))
        if (c is Map) ?FreeTvChannel.fromJson(c.cast<String, dynamic>()),
    ];
    return FreeTvCatalog(
      categories: cats.isEmpty ? kDefaultFreeTvCategories : cats,
      channels: chans,
      updatedAt: DateTime.tryParse('${j['updatedAt']}'),
    );
  }

  Map<String, dynamic> toJson() => {
        'updatedAt': updatedAt?.toIso8601String(),
        'categories': [for (final c in categories) c.toJson()],
        'channels': [for (final c in channels) c.toJson()],
      };

  /// Chaînes actives, triées par ordre d'affichage.
  List<FreeTvChannel> get active => [for (final c in channels) if (c.enabled) c]
    ..sort((a, b) => a.order != b.order ? a.order.compareTo(b.order) : a.name.compareTo(b.name));

  /// Catégories qui contiennent au moins une chaîne active (les autres sont masquées).
  List<FreeTvCategory> get visibleCategories {
    final used = {for (final c in active) c.category};
    return [for (final c in categories) if (used.contains(c.id)) c]..sort((a, b) => a.order.compareTo(b.order));
  }
}

const kDefaultFreeTvCategories = [
  FreeTvCategory(id: 'guadeloupe', name: 'Guadeloupe', flag: 'GP', order: 1),
  FreeTvCategory(id: 'martinique', name: 'Martinique', flag: 'MQ', order: 2),
  FreeTvCategory(id: 'guyane', name: 'Guyane', flag: 'GF', order: 3),
  FreeTvCategory(id: 'france', name: 'France', flag: 'FR', order: 4),
  FreeTvCategory(id: 'caraibes', name: 'Caraïbes', icon: 'palm', order: 5),
  FreeTvCategory(id: 'international', name: 'International', icon: 'globe', order: 6),
];

/// Catalogue de départ (avant la première synchronisation avec le site).
/// Uniquement des directs publiés par les chaînes elles-mêmes sur YouTube,
/// avec l'intégration autorisée (vérifié le 22/12/2026).
const kDefaultFreeTvCatalog = FreeTvCatalog(
  categories: kDefaultFreeTvCategories,
  channels: [
    FreeTvChannel(
      id: 'canal10-guadeloupe',
      name: 'Canal 10',
      category: 'guadeloupe',
      mode: FreeTvMode.youtube,
      youtubeChannelId: 'UCafjyDNKyp3_gpiFgU42Slg',
      order: 10,
      description: 'Télévision de proximité de la Guadeloupe. Directs des émissions sur sa chaîne YouTube officielle.',
    ),
    FreeTvChannel(
      id: 'franceinfo',
      name: 'franceinfo',
      category: 'france',
      mode: FreeTvMode.youtube,
      youtubeChannelId: 'UCO6K_kkdP-lnSCiO3tPx7WA',
      videoId: 'NG7ZX42nZKc',
      order: 10,
      description: 'L\'actualité en continu 24h/24, direct officiel sur YouTube.',
    ),
  ],
);
