import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'profile_state.dart';
import 'sources_state.dart';

const kOrderKey = 'zelvora.order.v1';

/// Identifiant de la liste « Toutes les chaînes » dans [ChannelOrder.channels].
const kAllChannelsId = '*';

/// Préfixe des catégories personnalisées dans le filtre de la TV en direct.
const kCustomPrefix = 'perso:';

/// Catégorie créée par l'utilisateur : un nom et des chaînes (identifiants stables).
/// Les chaînes restent aussi dans leurs catégories d'origine.
class CustomGroup {
  const CustomGroup({required this.id, required this.name, this.channels = const []});
  final String id;
  final String name;
  final List<String> channels;

  String get filter => '$kCustomPrefix$id';

  CustomGroup copyWith({String? name, List<String>? channels}) =>
      CustomGroup(id: id, name: name ?? this.name, channels: channels ?? this.channels);

  Map<String, dynamic> toJson() => {'i': id, 'n': name, 'k': channels};
  static CustomGroup fromJson(Map j) =>
      CustomGroup(id: '${j['i']}', name: '${j['n']}', channels: [for (final e in (j['k'] as List? ?? const [])) '$e']);
}

/// Rangement personnel de la TV en direct (propre à chaque profil) :
/// ordre des pays, des catégories et des chaînes, éléments masqués.
/// Les éléments sont repérés par leur nom (catégories), leur code (pays) ou
/// leur identifiant stable (chaînes) : l'ordre est gardé après l'actualisation
/// automatique de la playlist. Les nouveautés arrivent à la fin.
class ChannelOrder {
  const ChannelOrder({
    this.countries = const [],
    this.groups = const [],
    this.channels = const {},
    this.hiddenCategories = const {},
    this.hiddenChannels = const {},
    this.custom = const [],
    this.renames = const {},
  });
  static const empty = ChannelOrder();

  final List<String> countries;
  final List<String> groups;

  /// Catégorie (code pays « pays:FR », nom de catégorie ou [kAllChannelsId]) -> ordre des chaînes.
  final Map<String, List<String>> channels;

  /// Catégories masquées (« pays:FR » ou nom de catégorie).
  final Set<String> hiddenCategories;
  final Set<String> hiddenChannels;

  /// Catégories personnalisées, dans leur ordre d'affichage.
  final List<CustomGroup> custom;

  /// Noms choisis par l'utilisateur pour les catégories (« pays:FR » ou nom d'origine).
  final Map<String, String> renames;

  bool get isEmpty =>
      countries.isEmpty &&
      groups.isEmpty &&
      channels.isEmpty &&
      hiddenCategories.isEmpty &&
      hiddenChannels.isEmpty &&
      custom.isEmpty &&
      renames.isEmpty;

  CustomGroup? customById(String id) {
    for (final g in custom) {
      if (g.id == id) return g;
    }
    return null;
  }

  ChannelOrder copyWith({
    List<String>? countries,
    List<String>? groups,
    Map<String, List<String>>? channels,
    Set<String>? hiddenCategories,
    Set<String>? hiddenChannels,
    List<CustomGroup>? custom,
    Map<String, String>? renames,
  }) =>
      ChannelOrder(
        countries: countries ?? this.countries,
        groups: groups ?? this.groups,
        channels: channels ?? this.channels,
        hiddenCategories: hiddenCategories ?? this.hiddenCategories,
        hiddenChannels: hiddenChannels ?? this.hiddenChannels,
        custom: custom ?? this.custom,
        renames: renames ?? this.renames,
      );

  String encode() => jsonEncode({
        'c': countries,
        'g': groups,
        'ch': channels,
        'hc': hiddenCategories.toList(),
        'hk': hiddenChannels.toList(),
        'p': [for (final g in custom) g.toJson()],
        'r': renames,
      });

  static ChannelOrder decode(String? raw) {
    if (raw == null) return empty;
    try {
      final j = jsonDecode(raw) as Map;
      List<String> l(Object? v) => [for (final e in (v as List? ?? const [])) '$e'];
      return ChannelOrder(
        countries: l(j['c']),
        groups: l(j['g']),
        channels: {for (final e in (j['ch'] as Map? ?? const {}).entries) '${e.key}': l(e.value)},
        hiddenCategories: l(j['hc']).toSet(),
        hiddenChannels: l(j['hk']).toSet(),
        custom: [for (final e in (j['p'] as List? ?? const [])) CustomGroup.fromJson(e as Map)],
        renames: {for (final e in (j['r'] as Map? ?? const {}).entries) '${e.key}': '${e.value}'},
      );
    } catch (_) {
      return empty;
    }
  }
}

/// Range [items] selon [order] : d'abord ceux de l'ordre enregistré, puis les
/// autres (nouveaux) dans leur ordre d'origine. Rapide même avec des milliers d'éléments.
List<T> applyOrder<T>(List<T> items, List<String> order, String Function(T) keyOf) {
  if (order.isEmpty) return items;
  final rank = <String, int>{};
  for (var i = 0; i < order.length; i++) {
    rank.putIfAbsent(order[i], () => i);
  }
  final known = <(int, T)>[];
  final rest = <T>[];
  for (final it in items) {
    final r = rank[keyOf(it)];
    r == null ? rest.add(it) : known.add((r, it));
  }
  known.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final k in known) k.$2, ...rest];
}

/// Déplace l'élément [from] à la position [to] (indices de la liste finale).
List<T> moveItem<T>(List<T> list, int from, int to) {
  final l = [...list];
  final it = l.removeAt(from);
  l.insert(to.clamp(0, l.length), it);
  return l;
}

final channelOrderProvider = NotifierProvider<ChannelOrderNotifier, ChannelOrder>(ChannelOrderNotifier.new);

class ChannelOrderNotifier extends Notifier<ChannelOrder> {
  bool _loaded = false;
  String _key = kOrderKey;

  @override
  ChannelOrder build() {
    final key = _key = profileKey(kOrderKey, ref.watch(currentProfileProvider));
    _loaded = false;
    _load(key);
    return ChannelOrder.empty;
  }

  Future<void> _load(String key) async {
    try {
      final raw = await ref.read(secureStoreProvider).read(key);
      if (key != _key) return; // profil changé entre-temps
      if (raw != null && !_loaded) state = ChannelOrder.decode(raw);
    } catch (_) {}
    _loaded = true;
  }

  Future<void> _set(ChannelOrder o) async {
    _loaded = true;
    state = o;
    await ref.read(secureStoreProvider).write(_key, o.encode());
  }

  /// Enregistre l'ordre complet des pays (codes).
  Future<void> setCountries(List<String> codes) => _set(state.copyWith(countries: codes));

  /// Enregistre l'ordre complet des catégories de la playlist.
  Future<void> setGroups(List<String> names) => _set(state.copyWith(groups: names));

  /// Enregistre l'ordre complet des chaînes (identifiants) d'une catégorie.
  Future<void> setChannels(String category, List<String> keys) =>
      _set(state.copyWith(channels: {...state.channels, category: keys}));

  Future<void> toggleCategory(String id) {
    final s = {...state.hiddenCategories};
    s.contains(id) ? s.remove(id) : s.add(id);
    return _set(state.copyWith(hiddenCategories: s));
  }

  Future<void> toggleChannel(String key) {
    final s = {...state.hiddenChannels};
    s.contains(key) ? s.remove(key) : s.add(key);
    return _set(state.copyWith(hiddenChannels: s));
  }

  /// Retour au classement du fournisseur : ordre, noms et éléments masqués.
  /// Les catégories personnalisées sont gardées (elles se suppriment une par une).
  Future<void> reset() => _set(ChannelOrder(custom: state.custom));

  /// Crée une catégorie personnalisée (en tête de « Mes catégories »), avec
  /// éventuellement des chaînes. Renvoie son identifiant.
  Future<String> createGroup(String name, [List<String> keys = const []]) async {
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final clean = name.trim().isEmpty ? 'Ma catégorie' : name.trim();
    await _set(state.copyWith(custom: [...state.custom, CustomGroup(id: id, name: clean, channels: _unique(keys))]));
    return id;
  }

  Future<void> deleteGroup(String id) {
    final f = '$kCustomPrefix$id';
    return _set(state.copyWith(
      custom: [for (final g in state.custom) if (g.id != id) g],
      channels: {...state.channels}..remove(f),
      hiddenCategories: {...state.hiddenCategories}..remove(f),
    ));
  }

  /// Renomme une catégorie (personnalisée ou d'origine). Un nom vide rend le nom d'origine.
  Future<void> rename(String filter, String name) {
    final n = name.trim();
    if (filter.startsWith(kCustomPrefix)) {
      final id = filter.substring(kCustomPrefix.length);
      return _set(state.copyWith(custom: [
        for (final g in state.custom) g.id == id && n.isNotEmpty ? g.copyWith(name: n) : g,
      ]));
    }
    final r = {...state.renames};
    n.isEmpty ? r.remove(filter) : r[filter] = n;
    return _set(state.copyWith(renames: r));
  }

  Future<void> setGroupsOrder(List<String> ids) {
    final byId = {for (final g in state.custom) g.id: g};
    return _set(state.copyWith(custom: [for (final id in ids) ?byId[id]]));
  }

  /// Ajoute des chaînes à des catégories personnalisées (sans doublon).
  Future<void> addToGroups(Iterable<String> groupIds, List<String> keys) {
    final ids = groupIds.toSet();
    return _set(state.copyWith(custom: [
      for (final g in state.custom) ids.contains(g.id) ? g.copyWith(channels: _unique([...g.channels, ...keys])) : g,
    ]));
  }

  Future<void> removeFromGroup(String id, Iterable<String> keys) {
    final out = keys.toSet();
    final f = '$kCustomPrefix$id';
    final order = state.channels[f];
    return _set(state.copyWith(
      custom: [
        for (final g in state.custom) g.id == id ? g.copyWith(channels: [for (final k in g.channels) if (!out.contains(k)) k]) : g,
      ],
      channels: order == null ? null : {...state.channels, f: [for (final k in order) if (!out.contains(k)) k]},
    ));
  }

  static List<String> _unique(List<String> keys) => {...keys}.toList();

  /// Recharge depuis le stockage (après une restauration de sauvegarde).
  void reload() => ref.invalidateSelf();
}

/// Mode « Organiser » de la TV en direct : affiche aussi les éléments masqués
/// et les commandes de rangement.
final organizeModeProvider = NotifierProvider<OrganizeModeNotifier, bool>(OrganizeModeNotifier.new);

class OrganizeModeNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void toggle() => state = !state;
  void set(bool v) => state = v;
}
