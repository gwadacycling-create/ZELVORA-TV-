import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/iptv_source.dart';
import 'profile_state.dart';
import 'sources_state.dart';

const kProviderPrefsKey = 'zelvora.providers.v1';

/// Préférences de fournisseurs (par profil) : sélection, défaut, priorité,
/// désactivations temporaires et doublons. Jamais modifiées par la synchro du site.
class ProviderPrefs {
  const ProviderPrefs({
    this.selected,
    this.defaultId,
    this.order = const [],
    this.disabled = const {},
    this.hideDuplicates = false,
  });

  /// Fournisseur affiché (null = tous les fournisseurs actifs).
  final String? selected;
  final String? defaultId;

  /// Ordre de priorité (identifiants de sources). Les sources absentes suivent, dans l'ordre d'ajout.
  final List<String> order;
  final Set<String> disabled;
  final bool hideDuplicates;

  static const empty = ProviderPrefs();

  ProviderPrefs copyWith({
    String? Function()? selected,
    String? Function()? defaultId,
    List<String>? order,
    Set<String>? disabled,
    bool? hideDuplicates,
  }) =>
      ProviderPrefs(
        selected: selected != null ? selected() : this.selected,
        defaultId: defaultId != null ? defaultId() : this.defaultId,
        order: order ?? this.order,
        disabled: disabled ?? this.disabled,
        hideDuplicates: hideDuplicates ?? this.hideDuplicates,
      );

  String encode() => jsonEncode({
        if (selected != null) 'selected': selected,
        if (defaultId != null) 'default': defaultId,
        'order': order,
        'disabled': disabled.toList(),
        'hideDuplicates': hideDuplicates,
      });

  static ProviderPrefs decode(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return ProviderPrefs(
      selected: j['selected'] as String?,
      defaultId: j['default'] as String?,
      order: [for (final e in j['order'] as List? ?? const []) e as String],
      disabled: {for (final e in j['disabled'] as List? ?? const []) e as String},
      hideDuplicates: j['hideDuplicates'] == true,
    );
  }

  /// Sources rangées par priorité.
  List<IptvSource> sorted(List<IptvSource> sources) {
    int rank(IptvSource s) {
      final i = order.indexOf(s.id);
      return i < 0 ? order.length : i;
    }

    final indexed = [for (var i = 0; i < sources.length; i++) (i, sources[i])];
    indexed.sort((a, b) {
      final r = rank(a.$2).compareTo(rank(b.$2));
      return r != 0 ? r : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  /// Activée sur le site et sur cet appareil.
  bool enabled(IptvSource s) => s.active && !disabled.contains(s.id);
}

final providerPrefsProvider = AsyncNotifierProvider<ProviderPrefsNotifier, ProviderPrefs>(ProviderPrefsNotifier.new);

class ProviderPrefsNotifier extends AsyncNotifier<ProviderPrefs> {
  late String _key;

  @override
  Future<ProviderPrefs> build() async {
    final key = _key = profileKey(kProviderPrefsKey, ref.watch(currentProfileProvider));
    ProviderPrefs p = ProviderPrefs.empty;
    try {
      final raw = await ref.read(secureStoreProvider).read(key);
      if (raw != null && raw.isNotEmpty) p = ProviderPrefs.decode(raw);
    } catch (_) {}
    // Au démarrage : le fournisseur par défaut s'il y en a un.
    if (p.defaultId != null) p = p.copyWith(selected: () => p.defaultId);
    return p;
  }

  /// Applique un changement après le chargement des préférences enregistrées.
  Future<void> _update(ProviderPrefs Function(ProviderPrefs p) f) async {
    final p = f(await future);
    state = AsyncData(p);
    await ref.read(secureStoreProvider).write(_key, p.encode());
  }

  /// null = tous les fournisseurs.
  Future<void> select(String? id) => _update((p) => p.copyWith(selected: () => id));

  Future<void> setDefault(String? id) => _update((p) => p.copyWith(defaultId: () => id));

  Future<void> setEnabled(String id, bool on) => _update((p) {
        final d = {...p.disabled};
        on ? d.remove(id) : d.add(id);
        return p.copyWith(disabled: d, selected: !on && p.selected == id ? () => null : null);
      });

  Future<void> setHideDuplicates(bool v) => _update((p) => p.copyWith(hideDuplicates: v));

  /// Monte (-1) ou descend (+1) une source dans l'ordre de priorité.
  Future<void> move(List<IptvSource> sources, String id, int delta) => _update((p) {
        final ids = [for (final s in p.sorted(sources)) s.id];
        final i = ids.indexOf(id);
        final j = i + delta;
        if (i < 0 || j < 0 || j >= ids.length) return p;
        ids
          ..removeAt(i)
          ..insert(j, id);
        return p.copyWith(order: ids);
      });
}

/// Sources réellement utilisées : actives, rangées par priorité, limitées au
/// fournisseur choisi. Les autres ne sont ni téléchargées ni gardées en mémoire.
final usedSourcesProvider = FutureProvider<List<IptvSource>>((ref) async {
  final sources = await ref.watch(sourcesProvider.future);
  final prefs = await ref.watch(providerPrefsProvider.future);
  final enabled = prefs.sorted([for (final s in sources) if (prefs.enabled(s)) s]);
  final sel = prefs.selected;
  if (sel != null) {
    final one = enabled.where((s) => s.id == sel).toList();
    if (one.isNotEmpty) return one;
  }
  return enabled;
});

/// Masquer les doublons : seulement en mode « Tous les fournisseurs ».
final hideDuplicatesProvider = FutureProvider<bool>((ref) async {
  final prefs = await ref.watch(providerPrefsProvider.future);
  final used = await ref.watch(usedSourcesProvider.future);
  return prefs.hideDuplicates && used.length > 1;
});
