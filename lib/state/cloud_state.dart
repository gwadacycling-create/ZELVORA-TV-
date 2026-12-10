import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_log.dart';
import '../core/freeze_monitor.dart';
import '../data/source_repository.dart';
import '../data/zelvora_api.dart';
import '../domain/iptv_source.dart';
import '../features/update/update_service.dart';
import 'sources_state.dart';

const _kUidKey = 'zelvora.device.uid';
const _kAccessKey = 'zelvora.device.key';

/// Fréquence de la synchronisation avec le site (contrat : 60 à 90 s).
const kCloudSyncEvery = Duration(seconds: 75);

final zelvoraApiProvider = Provider<ZelvoraApi>((ref) => ZelvoraApi());

@immutable
class CloudState {
  const CloudState({this.deviceUid, this.license, this.lastSync, this.lastResult, this.error, this.syncing = false});
  final String? deviceUid;
  final LicenseInfo? license;
  final DateTime? lastSync;
  final String? lastResult;
  final String? error;
  final bool syncing;

  bool get registered => deviceUid != null;
  bool get linked => license?.linked == true && license?.revoked != true;

  CloudState copyWith({
    String? deviceUid,
    LicenseInfo? license,
    DateTime? lastSync,
    String? lastResult,
    String? error,
    bool clearError = false,
    bool? syncing,
  }) =>
      CloudState(
        deviceUid: deviceUid ?? this.deviceUid,
        license: license ?? this.license,
        lastSync: lastSync ?? this.lastSync,
        lastResult: lastResult ?? this.lastResult,
        error: clearError ? null : (error ?? this.error),
        syncing: syncing ?? this.syncing,
      );
}

final cloudProvider = NotifierProvider<CloudNotifier, CloudState>(CloudNotifier.new);

/// Liaison de l'appareil au site ZELVORA TV : enregistrement, association,
/// licence et réception des playlists. Ne bloque jamais l'application.
class CloudNotifier extends Notifier<CloudState> {
  DeviceCredentials? _creds;
  Timer? _timer;
  bool _busy = false;

  /// Playlists du site dont l'import a échoué (identifiants → heure) : pas de
  /// nouvel essai à chaque synchronisation, seulement après [_retryAfter]
  /// ou si les identifiants changent sur le site.
  final _failed = <String, DateTime>{};
  static const _retryAfter = Duration(minutes: 30);

  @override
  CloudState build() {
    ref.onDispose(() => _timer?.cancel());
    return const CloudState();
  }

  ZelvoraApi get _api => ref.read(zelvoraApiProvider);
  SecureStore get _store => ref.read(secureStoreProvider);

  static String get platform => Platform.isWindows ? 'windows' : (Platform.isAndroid ? 'android' : Platform.operatingSystem);
  static String get systemVersion => '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';

  /// Au démarrage : enregistre l'appareil si besoin, puis synchronise s'il est associé.
  Future<void> start() async {
    try {
      await ensureRegistered();
      await refreshLicense();
      if (state.linked) await syncNow();
    } catch (e) {
      AppLog.instance.warn('Site ZELVORA TV : $e');
    }
    _timer ??= Timer.periodic(kCloudSyncEvery, (_) => _tick());
  }

  Future<void> _tick() async {
    if (_creds == null || !state.linked) return;
    try {
      await _api.heartbeat(_creds!, systemVersion: systemVersion, appVersion: kAppVersion);
      await refreshLicense();
      if (state.linked) await syncNow();
    } catch (e) {
      AppLog.instance.warn('Synchronisation du site : $e');
    }
  }

  /// Identifiant permanent de l'appareil, créé une seule fois par le serveur.
  Future<DeviceCredentials> ensureRegistered() async {
    if (_creds != null) return _creds!;
    final uid = await _store.read(_kUidKey);
    final key = await _store.read(_kAccessKey);
    if (uid != null && uid.isNotEmpty && key != null && key.isNotEmpty) {
      _creds = DeviceCredentials(uid, key);
    } else {
      final c = await _api.register(
        platform: platform,
        systemVersion: systemVersion,
        appVersion: kAppVersion,
        deviceName: 'ZELVORA TV (${Platform.isWindows ? 'Windows' : 'Android'})',
      );
      await _store.write(_kUidKey, c.uid);
      await _store.write(_kAccessKey, c.accessKey);
      _creds = c;
      AppLog.instance.info('Appareil enregistré sur le site ZELVORA TV');
    }
    state = state.copyWith(deviceUid: _creds!.uid);
    return _creds!;
  }

  /// Oublie l'identifiant (appareil supprimé ou révoqué sur le site) et en demande un nouveau.
  Future<void> resetDevice() async {
    await _store.write(_kUidKey, '');
    await _store.write(_kAccessKey, '');
    _creds = null;
    state = const CloudState();
    await ensureRegistered();
  }

  Future<PairCode> requestPairCode() async => _api.pairCode(await ensureRegistered());

  Future<LicenseInfo> refreshLicense() async {
    final l = await _api.license(await ensureRegistered());
    state = state.copyWith(license: l, clearError: true);
    return l;
  }

  /// Récupère les playlists du site, les enregistre de façon sécurisée,
  /// confirme leur réception puis les importe. Renvoie le résultat réel.
  Future<String> syncNow() async {
    if (_busy) return state.lastResult ?? '';
    _busy = true;
    FreezeMonitor.instance.task = 'synchronisation du site';
    state = state.copyWith(syncing: true, clearError: true);
    try {
      final auth = await ensureRegistered();
      final data = await _api.sync(auth);
      final sources = ref.read(sourcesProvider.notifier);
      await sources.reconcileRemote({for (final p in data.playlists) p.id: (name: p.name, active: p.active)});

      var imported = 0, channels = 0;
      final errors = <String>[];
      for (final c in data.pending) {
        final meta = data.playlists.where((p) => p.id == c.playlistId).firstOrNull;
        final name = (meta?.name.isNotEmpty ?? false) ? meta!.name : 'Playlist du site';
        final xtream = c.type == 'xtream';
        final location = xtream ? c.serverUrl.trim() : c.m3uUrl.trim();
        if (location.isEmpty || (xtream && (c.username.isEmpty || c.password.isEmpty))) {
          errors.add('« $name » : identifiants incomplets');
          await _api.ack(auth, c.playlistId, 'error', error: 'Identifiants incomplets');
          continue;
        }
        final existing = (ref.read(sourcesProvider).value ?? const <IptvSource>[])
            .where((s) => s.remoteId == c.playlistId)
            .firstOrNull;
        final source = IptvSource(
          id: existing?.id ?? 'site-${c.playlistId}',
          name: name,
          kind: xtream ? SourceKind.xtream : SourceKind.m3uUrl,
          location: location,
          addedAt: existing?.addedAt ?? DateTime.now(),
          username: xtream ? c.username.trim() : null,
          password: xtream ? c.password : null,
          remoteId: c.playlistId,
          active: meta?.active ?? true,
          customName: existing?.customName,
        );
        // Enregistrée chiffrée sur l'appareil AVANT de confirmer la réception
        // (le site efface alors les identifiants de son côté).
        // Mêmes identifiants que ceux déjà enregistrés et chaînes déjà en
        // mémoire : on confirme sans tout retélécharger (sinon chaînes, films,
        // séries et guide étaient rechargés à chaque synchronisation).
        final cached = ref.read(channelCacheProvider)[source.id];
        if (existing != null && sameSource(existing, source) && cached != null && cached.isNotEmpty) {
          await _api.ack(auth, c.playlistId, 'received');
          await _api.ack(auth, c.playlistId, 'imported');
          imported++;
          channels += cached.length;
          continue;
        }
        final sig = '${c.playlistId}|${jsonEncode(source.toJson())}';
        final failedAt = _failed[sig];
        if (failedAt != null && DateTime.now().difference(failedAt) < _retryAfter) continue;
        await sources.put(source);
        await _api.ack(auth, c.playlistId, 'received');
        if (!source.active) continue;
        try {
          channels += await sources.load(source);
          imported++;
          _failed.remove(sig);
          await _api.ack(auth, c.playlistId, 'imported');
        } on SourceException catch (e) {
          _failed[sig] = DateTime.now();
          errors.add('« $name » : ${e.message}');
          await _api.ack(auth, c.playlistId, 'error', error: e.message);
        } catch (e) {
          _failed[sig] = DateTime.now();
          AppLog.instance.warn('Site ZELVORA TV : import de « $name » impossible : $e');
          errors.add('« $name » : lecture impossible');
          await _api.ack(auth, c.playlistId, 'error', error: 'Lecture de la playlist impossible');
        }
      }
      final result = data.pending.isEmpty
          ? 'Aucune nouvelle playlist sur le site.'
          : [
              if (imported > 0) '$imported playlist${imported > 1 ? 's' : ''} importée${imported > 1 ? 's' : ''} ($channels chaînes).',
              ...errors,
            ].join('\n');
      if (data.pending.isNotEmpty) AppLog.instance.info('Site ZELVORA TV : $imported importée(s), ${errors.length} erreur(s)');
      state = state.copyWith(lastSync: DateTime.now(), lastResult: result, syncing: false);
      return result;
    } on ZelvoraApiException catch (e) {
      state = state.copyWith(error: e.message, syncing: false);
      rethrow;
    } finally {
      FreezeMonitor.instance.task = '';
      _busy = false;
      if (state.syncing) state = state.copyWith(syncing: false);
    }
  }
}
