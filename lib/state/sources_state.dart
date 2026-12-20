import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/source_repository.dart';
import '../core/app_log.dart';
import '../data/xtream_client.dart';
import '../core/background.dart';
import '../domain/channel.dart';
import '../domain/country.dart';
import 'order_state.dart';
import 'parental_state.dart';
import 'profile_state.dart';
import 'provider_prefs.dart';
import '../domain/iptv_source.dart';

final secureStoreProvider = Provider<SecureStore>((ref) => const SystemSecureStore());
final sourceRepositoryProvider = Provider<SourceRepository>((ref) => SourceRepository(store: ref.read(secureStoreProvider)));

/// Liste des sources de l'utilisateur.
final sourcesProvider = AsyncNotifierProvider<SourcesNotifier, List<IptvSource>>(SourcesNotifier.new);

/// Durée d'abonnement d'une source (null si la source ne la communique pas).
final subscriptionInfoProvider = FutureProvider.family<XtreamAccount?, IptvSource>(
  (ref, source) => ref.read(sourceRepositoryProvider).accountInfo(source),
);

class SourcesNotifier extends AsyncNotifier<List<IptvSource>> {
  @override
  Future<List<IptvSource>> build() => ref.read(sourceRepositoryProvider).loadSources();

  /// Vérifie la source (téléchargement + lecture) avant de l'enregistrer.
  /// Lève [SourceException] avec un message clair en cas de problème.
  Future<int> add({
    required String name,
    required SourceKind kind,
    required String location,
    String? username,
    String? password,
  }) async {
    final repo = ref.read(sourceRepositoryProvider);
    final source = IptvSource(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      name: name.trim().isEmpty ? (kind == SourceKind.xtream ? 'Mon compte Xtream' : 'Ma playlist') : name.trim(),
      kind: kind,
      location: location.trim(),
      addedAt: DateTime.now(),
      username: username?.trim(),
      password: password,
    );
    final channels = await repo.fetchChannels(source);
    ref.read(channelCacheProvider)[source.id] = channels;
    final list = [...(state.value ?? await future), source];
    await repo.saveSources(list);
    state = AsyncData(list);
    // Un seul fournisseur était affiché : on affiche celui qui vient d'être
    // ajouté, sinon ses chaînes restaient invisibles (ajout « sans effet »).
    final prefs = ref.read(providerPrefsProvider.notifier);
    if ((await ref.read(providerPrefsProvider.future)).selected != null) await prefs.select(source.id);
    return channels.length;
  }

  Future<void> remove(String id) async {
    final list = [...(state.value ?? const <IptvSource>[])]..removeWhere((s) => s.id == id);
    await ref.read(sourceRepositoryProvider).saveSources(list);
    ref.read(channelCacheProvider).remove(id);
    state = AsyncData(list);
  }

  /// Enregistre (ou remplace, même id) une source sans la télécharger.
  Future<void> put(IptvSource source) async {
    final list = [...(state.value ?? await future)];
    final i = list.indexWhere((s) => s.id == source.id);
    // Rien de changé : aucune mise à jour, donc aucun rechargement en cascade
    // (chaînes, films, séries, guide) pendant la lecture.
    if (i >= 0 && sameSource(list[i], source)) return;
    i >= 0 ? list[i] = source : list.add(source);
    await ref.read(sourceRepositoryProvider).saveSources(list);
    state = AsyncData(list);
  }

  /// Télécharge les chaînes d'une source enregistrée. Lève [SourceException].
  Future<int> load(IptvSource source) async {
    final channels = await ref.read(sourceRepositoryProvider).fetchChannels(source);
    ref.read(channelCacheProvider)[source.id] = channels;
    ref.read(channelsReloadProvider.notifier).bump();
    return channels.length;
  }

  /// Renomme une source sur cet appareil (vide = nom d'origine).
  Future<void> rename(String id, String name) async {
    final list = state.value ?? await future;
    final i = list.indexWhere((s) => s.id == id);
    if (i < 0) return;
    await put(list[i].copyWith(customName: () => name.trim().isEmpty ? null : name.trim()));
  }

  /// Applique la liste des playlists du site : renommées, (dés)activées ou supprimées.
  Future<bool> reconcileRemote(Map<String, ({String name, bool active})> remote) async {
    final list = state.value ?? await future;
    var changed = false;
    final next = <IptvSource>[];
    for (final s in list) {
      final r = s.remoteId == null ? null : remote[s.remoteId];
      if (s.remoteId != null && r == null) {
        changed = true;
        ref.read(channelCacheProvider).remove(s.id);
        continue;
      }
      if (r != null && (r.name != s.name || r.active != s.active)) {
        changed = true;
        next.add(s.copyWith(name: r.name.isEmpty ? s.name : r.name, active: r.active));
        continue;
      }
      next.add(s);
    }
    if (!changed) return false;
    await ref.read(sourceRepositoryProvider).saveSources(next);
    state = AsyncData(next);
    return true;
  }

  /// Recharge les chaînes de toutes les sources.
  void refresh() {
    ref.read(channelCacheProvider).clear();
    ref.read(channelsReloadProvider.notifier).bump();
  }
}

/// Même source, mêmes réglages (identifiants compris).
bool sameSource(IptvSource a, IptvSource b) => jsonEncode(a.toJson()) == jsonEncode(b.toJson());

/// Demande de recalcul des chaînes après un téléchargement. Passer par ce
/// compteur évite d'invalider la liste des chaînes depuis la liste des sources,
/// dont elle dépend (dépendance circulaire refusée par Riverpod).
final channelsReloadProvider = NotifierProvider<ChannelsReload, int>(ChannelsReload.new);

class ChannelsReload extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

/// Actualisation discrète : télécharge à nouveau chaque source en arrière-plan,
/// sans vider l'écran. Si une source ne répond pas, l'ancienne liste est gardée.
final silentRefreshProvider = Provider<Future<void> Function()>((ref) => () async {
      final sources = ref.read(usedSourcesProvider).value ?? const <IptvSource>[];
      if (sources.isEmpty) return;
      final repo = ref.read(sourceRepositoryProvider);
      final cache = ref.read(channelCacheProvider);
      var changed = false;
      await Future.wait(sources.map((s) async {
        try {
          cache[s.id] = await repo.fetchChannels(s);
          changed = true;
        } catch (e) {
          AppLog.instance.warn('Actualisation de « ${s.name} » impossible : $e');
        }
      }));
      if (changed) ref.invalidate(channelsProvider);
    });

/// Fréquence de l'actualisation automatique des playlists.
const kAutoRefreshEvery = Duration(hours: 12);

/// Chaînes gardées en mémoire uniquement (jamais écrites sur le disque).
final channelCacheProvider = Provider<Map<String, List<Channel>>>((ref) => {});

class ChannelsData {
  ChannelsData(this.channels, this.errors, [this.vod = const []]);
  final List<Channel> channels;

  /// Films / épisodes trouvés dans les playlists M3U (affichés dans Films).
  final List<Channel> vod;

  /// Nom de la source -> message d'erreur.
  final Map<String, String> errors;

  /// Chaînes rangées par catégorie, calculé une seule fois : changer de
  /// catégorie est alors instantané, même avec des milliers de chaînes.
  late final Map<String, List<Channel>> byCategory = () {
    final m = <String, List<Channel>>{};
    for (final c in channels) {
      (m[c.group.isEmpty ? 'Sans catégorie' : c.group] ??= []).add(c);
    }
    return m;
  }();

  late final List<String> categories = byCategory.keys.toList(growable: false);

  /// Chaînes rangées par pays (code -> chaînes de A à Z), calculé une seule fois.
  late final Map<String, List<Channel>> byCountry = () {
    final m = <String, List<Channel>>{};
    for (final c in channels) {
      (m[c.country] ??= []).add(c);
    }
    return m;
  }();

  /// Chaînes par identifiant stable (catégories personnalisées).
  late final Map<String, Channel> byKey = {for (final c in channels) c.key: c};

  /// Pays dans l'ordre d'affichage : France, Royaume-Uni, A à Z, puis « Autres ».
  late final List<String> countries = byCountry.keys.toList()..sort((a, b) => Country.rank(a).compareTo(Country.rank(b)));
}

/// Filtre « pays » de l'écran TV en direct (distinct des catégories de la playlist).
String countryFilter(String code) => 'pays:$code';

final channelsProvider = FutureProvider<ChannelsData>((ref) async {
  ref.watch(channelsReloadProvider);
  final parental = ref.watch(hideAdultProvider);
  final sources = await ref.watch(usedSourcesProvider.future);
  final hideDup = await ref.watch(hideDuplicatesProvider.future);
  final repo = ref.read(sourceRepositoryProvider);
  final cache = ref.read(channelCacheProvider);
  // Fournisseurs non affichés : libérés de la mémoire (clés TV 32 bits).
  final used = {for (final s in sources) s.id};
  cache.removeWhere((id, _) => !used.contains(id));
  final all = <Channel>[];
  final errors = <String, String>{};
  await Future.wait(sources.map((s) async {
    if (cache.containsKey(s.id)) return;
    try {
      cache[s.id] = await repo.fetchChannels(s);
    } on SourceException catch (e) {
      errors[s.name] = e.message;
      AppLog.instance.warn('Source « ${s.name} » : ${e.message}');
    } catch (e, st) {
      errors[s.name] = 'Erreur inattendue pendant la lecture de la source.';
      AppLog.instance.error('Source « ${s.name} »', e, st);
    }
  }));
  final vod = <Channel>[];
  final filled = sources.where((s) => (cache[s.id] ?? const []).isNotEmpty).length;
  final seen = <String>{};
  for (final s in sources) {
    for (final c in cache[s.id] ?? const <Channel>[]) {
      if (parental && isAdultContent(c.group, c.name)) continue;
      // Doublon fiable : même lien, ou même identifiant de guide ET même nom
      // (jamais le nom seul). Le fournisseur prioritaire est gardé.
      if (hideDup) {
        final keys = duplicateKeys(c);
        if (keys.any(seen.contains)) continue;
        seen.addAll(keys);
      }
      (_isVod(c.url) ? vod : all).add(c);
    }
  }
  // Chaque source est déjà rangée ; avec plusieurs sources, on range l'ensemble.
  final sorted = filled > 1 ? await inBackground(() => Country.sortChannels(all)) : all;
  return ChannelsData(sorted, errors, vod);
});

/// Clés de doublon d'une chaîne : son lien, et « identifiant de guide + nom »
/// quand l'identifiant existe. Deux chaînes du même nom sans autre point commun
/// ne sont jamais considérées comme doublons.
List<String> duplicateKeys(Channel c) {
  final name = c.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final id = c.tvgId?.trim().toLowerCase() ?? '';
  return ['u:${c.url}', if (id.isNotEmpty && name.isNotEmpty) 'g:$id|$name'];
}

/// Filtre de l'écran TV en direct.
class LiveFilter {
  const LiveFilter({this.category, this.query = ''});
  final String? category; // null = toutes
  final String query;
}

final liveFilterProvider = NotifierProvider<LiveFilterNotifier, LiveFilter>(LiveFilterNotifier.new);

class LiveFilterNotifier extends Notifier<LiveFilter> {
  @override
  LiveFilter build() => const LiveFilter();
  void setCategory(String? c) => state = LiveFilter(category: c, query: state.query);
  void setQuery(String q) => state = LiveFilter(category: state.category, query: q);
}

/// Catégories de la TV en direct, rangées selon le choix de l'utilisateur.
class LiveCategories {
  const LiveCategories(this.countries, this.groups, [this.custom = const []]);
  final List<String> countries; // codes pays
  final List<String> groups; // catégories de la playlist
  final List<CustomGroup> custom; // catégories personnalisées
}

/// Nom affiché d'une catégorie (filtre), en tenant compte des renommages.
String categoryLabel(ChannelOrder order, String filter) {
  if (filter.startsWith(kCustomPrefix)) return order.customById(filter.substring(kCustomPrefix.length))?.name ?? filter;
  return order.renames[filter] ?? (filter.startsWith('pays:') ? Country.label(filter.substring(5)) : filter);
}

/// Chaînes d'une catégorie personnalisée encore présentes dans les sources
/// (contrôle parental déjà appliqué).
List<Channel> customChannels(ChannelsData data, CustomGroup g) => [for (final k in g.channels) ?data.byKey[k]];

final liveCategoriesProvider = Provider<LiveCategories>((ref) {
  final data = ref.watch(channelsProvider).value;
  if (data == null) return const LiveCategories([], []);
  final order = ref.watch(channelOrderProvider);
  final organize = ref.watch(organizeModeProvider);
  final hidden = order.hiddenCategories;
  var countries = applyOrder(data.countries, order.countries, (c) => c);
  var groups = applyOrder(data.categories, order.groups, (g) => g);
  if (!organize && hidden.isNotEmpty) {
    countries = [for (final c in countries) if (!hidden.contains(countryFilter(c))) c];
    groups = [for (final g in groups) if (!hidden.contains(g)) g];
  }
  final custom = organize || hidden.isEmpty ? order.custom : [for (final g in order.custom) if (!hidden.contains(g.filter)) g];
  return LiveCategories(countries, groups, custom);
});

/// Chaînes de la catégorie choisie, rangées selon le choix de l'utilisateur
/// (sans la recherche). En mode « Organiser », les chaînes masquées restent visibles.
final orderedChannelsProvider = Provider<List<Channel>>((ref) {
  final data = ref.watch(channelsProvider).value;
  if (data == null) return const [];
  final cat = ref.watch(liveFilterProvider.select((f) => f.category));
  final order = ref.watch(channelOrderProvider);
  final organize = ref.watch(organizeModeProvider);
  final custom = cat != null && cat.startsWith(kCustomPrefix) ? order.customById(cat.substring(kCustomPrefix.length)) : null;
  var base = cat == null
      ? data.channels
      : custom != null
          ? customChannels(data, custom)
          : cat.startsWith('pays:')
              ? data.byCountry[cat.substring(5)] ?? const <Channel>[]
              : data.byCategory[cat] ?? const <Channel>[];
  base = applyOrder(base, order.channels[cat ?? kAllChannelsId] ?? const [], (c) => c.key);
  if (organize) return base;
  final hk = order.hiddenChannels;
  final hc = order.hiddenCategories;
  if (hk.isEmpty && hc.isEmpty) return base;
  // Dans « Toutes les chaînes », les catégories masquées sont aussi retirées.
  final checkCats = cat == null && hc.isNotEmpty;
  return [
    for (final c in base)
      if (!hk.contains(c.key) &&
          !(checkCats &&
              (hc.contains(countryFilter(c.country)) || hc.contains(c.group.isEmpty ? 'Sans catégorie' : c.group))))
        c
  ];
});

/// Chaînes visibles selon la catégorie, le rangement et la recherche
/// (par nom, pays ou catégorie d'origine).
final visibleChannelsProvider = Provider<List<Channel>>((ref) {
  final base = ref.watch(orderedChannelsProvider);
  final q = ref.watch(liveFilterProvider.select((f) => f.query)).trim().toLowerCase();
  if (q.isEmpty) return base;
  final countries = <String, String>{};
  bool match(Channel c) =>
      c.name.toLowerCase().contains(q) ||
      c.group.toLowerCase().contains(q) ||
      (countries[c.country] ??= Country.label(c.country).toLowerCase()).contains(q);
  return base.where(match).toList(growable: false);
});

bool _isVod(String url) => isVodUrl(url);
