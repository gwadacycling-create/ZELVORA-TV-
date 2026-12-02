import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'profile_state.dart';
import 'sources_state.dart';

const kOrderKey = 'zelvora.order.v1';

/// Identifiant de la liste « Toutes les chaînes » dans [ChannelOrder.channels].
const kAllChannelsId = '*';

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
  });
  static const empty = ChannelOrder();

  final List<String> countries;
  final List<String> groups;

  /// Catégorie (code pays « pays:FR », nom de catégorie ou [kAllChannelsId]) -> ordre des chaînes.
  final Map<String, List<String>> channels;

  /// Catégories masquées (« pays:FR » ou nom de catégorie).
  final Set<String> hiddenCategories;
  final Set<String> hiddenChannels;

  bool get isEmpty =>
      countries.isEmpty && groups.isEmpty && channels.isEmpty && hiddenCategories.isEmpty && hiddenChannels.isEmpty;

  ChannelOrder copyWith({
    List<String>? countries,
    List<String>? groups,
    Map<String, List<String>>? channels,
    Set<String>? hiddenCategories,
    Set<String>? hiddenChannels,
  }) =>
      ChannelOrder(
        countries: countries ?? this.countries,
        groups: groups ?? this.groups,
        channels: channels ?? this.channels,
        hiddenCategories: hiddenCategories ?? this.hiddenCategories,
        hiddenChannels: hiddenChannels ?? this.hiddenChannels,
      );

  String encode() => jsonEncode({
        'c': countries,
        'g': groups,
        'ch': channels,
        'hc': hiddenCategories.toList(),
        'hk': hiddenChannels.toList(),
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

  /// Retour à l'ordre d'origine de la playlist (tout est de nouveau visible).
  Future<void> reset() => _set(ChannelOrder.empty);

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
