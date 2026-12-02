import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_log.dart';
import '../data/backup.dart';
import '../data/source_repository.dart';
import '../domain/iptv_source.dart';
import 'library_state.dart';
import 'order_state.dart';
import 'parental_state.dart';
import 'profile_state.dart';
import 'sources_state.dart';
import 'vod_state.dart';

/// Résultat d'une restauration, pour l'afficher à l'utilisateur.
class RestoreSummary {
  const RestoreSummary({required this.addedSources, required this.profiles});
  final int addedSources;
  final int profiles;
}

final backupServiceProvider = Provider<BackupService>(BackupService.new);

/// Exporte et restaure les données de l'utilisateur (voir [Backup]).
class BackupService {
  BackupService(this.ref);
  final Ref ref;

  static List<String> _profileKeys(Profile p) =>
      [for (final k in [kFavoritesKey, kHistoryKey, kProgressKey, kOrderKey]) profileKey(k, p)];

  /// Fichier de sauvegarde chiffré avec [password].
  Future<String> export(String password, {String appVersion = ''}) async {
    final store = ref.read(secureStoreProvider);
    final profiles = ref.read(profilesProvider);
    final entries = <String, String>{};
    for (final k in [
      SourceRepository.storageKey,
      kProfilesKey,
      kParentalKey,
      for (final p in profiles.list) ..._profileKeys(p),
    ]) {
      final v = await store.read(k);
      if (v != null) entries[k] = v;
    }
    entries[kProfilesKey] ??= profiles.encode();
    final file = await Backup.encrypt(entries, password, appVersion: appVersion);
    AppLog.instance.info('Sauvegarde exportée (${profiles.list.length} profil(s))');
    return file;
  }

  /// Restaure une sauvegarde : les sources sont ajoutées à celles déjà
  /// présentes, les profils, favoris, historique et reprises sont remplacés.
  Future<RestoreSummary> restore(String file, String password) async {
    final entries = await Backup.decrypt(file, password);
    final store = ref.read(secureStoreProvider);

    // Sources : ajout de celles qui manquent (pas de doublon).
    final current = await ref.read(sourcesProvider.future);
    final incoming = IptvSource.decodeList(entries[SourceRepository.storageKey]);
    String sig(IptvSource s) => '${s.kind.name}|${s.location.trim()}|${s.username ?? ''}';
    final known = {for (final s in current) sig(s)};
    final ids = {for (final s in current) s.id};
    final added = [for (final s in incoming) if (!known.contains(sig(s)) && !ids.contains(s.id)) s];
    if (added.isNotEmpty) await ref.read(sourceRepositoryProvider).saveSources([...current, ...added]);

    // Profils (on revient sur le profil Principal) et contrôle parental.
    final profiles = ProfilesState.decode(entries[kProfilesKey]);
    final restored = ProfilesState(profiles.list, kMainProfileId);
    for (final p in restored.list) {
      for (final k in _profileKeys(p)) {
        final v = entries[k];
        if (v != null) await store.write(k, v);
      }
    }
    if (entries[kParentalKey] != null) {
      await ref.read(parentalProvider.notifier).replace(ParentalSettings.decode(entries[kParentalKey]));
    }
    await ref.read(profilesProvider.notifier).replaceAll(restored);

    // Rechargement des écrans.
    ref.invalidate(favoritesProvider);
    ref.invalidate(historyProvider);
    ref.invalidate(progressProvider);
    ref.invalidate(channelOrderProvider);
    if (added.isNotEmpty) ref.invalidate(sourcesProvider);
    AppLog.instance.info('Sauvegarde restaurée : ${added.length} source(s) ajoutée(s), ${restored.list.length} profil(s)');
    return RestoreSummary(addedSources: added.length, profiles: restored.list.length);
  }
}
