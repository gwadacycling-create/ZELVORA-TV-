import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../core/app_log.dart';
import '../data/zelvora_api.dart' show kZelvoraApi;
import '../domain/free_tv.dart';
import '../features/update/update_service.dart' show kAppVersion;
import 'profile_state.dart';
import 'sources_state.dart';

const kFreeTvCatalogKey = 'zelvora.freetv.catalog.v1';
const kFreeTvFavoritesKey = 'zelvora.freetv.favorites.v1';

/// Accès au catalogue publié par l'espace « Gestion TV gratuite » du site.
/// Lecture publique, sans clé : aucun secret n'est présent dans l'application.
class FreeTvApi {
  FreeTvApi({http.Client? client, this.base = kZelvoraApi}) : _client = client ?? http.Client();
  final http.Client _client;
  final String base;

  /// null si le site ne répond pas ou n'a pas encore cette rubrique.
  Future<FreeTvCatalog?> fetchCatalog() async {
    try {
      final r = await _client
          .get(Uri.parse('$base/free-tv/catalog'), headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200 || !(r.headers['content-type'] ?? '').contains('json')) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map<String, dynamic> ? FreeTvCatalog.fromJson(j) : null;
    } catch (_) {
      return null;
    }
  }

  /// Signale une erreur de lecture au site (consultable dans l'administration).
  /// Ne contient aucune donnée personnelle.
  Future<void> reportError(String channelId, String error) async {
    try {
      await _client
          .post(Uri.parse('$base/free-tv/report'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'channelId': channelId,
                'error': error,
                'platform': Platform.operatingSystem,
                'version': kAppVersion,
              }))
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }
}

final freeTvApiProvider = Provider<FreeTvApi>((ref) => FreeTvApi());

/// Catalogue de la TV gratuite : copie locale immédiate, puis mise à jour depuis
/// le site en arrière-plan (au plus toutes les 30 minutes).
final freeTvCatalogProvider = NotifierProvider<FreeTvCatalogNotifier, FreeTvCatalog>(FreeTvCatalogNotifier.new);

class FreeTvCatalogNotifier extends Notifier<FreeTvCatalog> {
  DateTime? _lastFetch;
  bool _fromSite = false;

  @override
  FreeTvCatalog build() {
    Future.microtask(_init);
    return kDefaultFreeTvCatalog;
  }

  Future<void> _init() async {
    try {
      final raw = await ref.read(secureStoreProvider).read(kFreeTvCatalogKey);
      if (raw != null && !_fromSite) {
        final cached = FreeTvCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        if (cached.channels.isNotEmpty) state = cached;
      }
    } catch (_) {}
    await refresh();
  }

  Future<void> refresh({bool force = false}) async {
    final last = _lastFetch;
    if (!force && last != null && DateTime.now().difference(last) < const Duration(minutes: 30)) return;
    _lastFetch = DateTime.now();
    final remote = await ref.read(freeTvApiProvider).fetchCatalog();
    if (remote == null) return; // hors ligne ou rubrique absente du site : on garde la copie
    _fromSite = true;
    state = remote;
    AppLog.instance.info('TV gratuite : catalogue du site chargé (${remote.active.length} chaînes actives)');
    try {
      await ref.read(secureStoreProvider).write(kFreeTvCatalogKey, jsonEncode(remote.toJson()));
    } catch (_) {}
  }
}

/// Favoris de la TV gratuite (par profil), séparés des favoris IPTV.
final freeTvFavoritesProvider = NotifierProvider<FreeTvFavoritesNotifier, List<String>>(FreeTvFavoritesNotifier.new);

class FreeTvFavoritesNotifier extends Notifier<List<String>> {
  String _key = kFreeTvFavoritesKey;
  bool _loaded = false;

  @override
  List<String> build() {
    final key = _key = profileKey(kFreeTvFavoritesKey, ref.watch(currentProfileProvider));
    _loaded = false;
    _load(key);
    return const [];
  }

  Future<void> _load(String key) async {
    try {
      final raw = await ref.read(secureStoreProvider).read(key);
      if (key != _key) return;
      if (raw != null && !_loaded) state = List<String>.from(jsonDecode(raw) as List);
    } catch (_) {}
    _loaded = true;
  }

  Future<bool> toggle(String channelId) async {
    _loaded = true;
    final added = !state.contains(channelId);
    state = added ? [channelId, ...state] : state.where((k) => k != channelId).toList();
    await ref.read(secureStoreProvider).write(_key, jsonEncode(state));
    return added;
  }
}
