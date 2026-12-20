import 'dart:convert';

import 'package:http/http.dart' as http;

/// Site officiel et API appareil ZELVORA TV (contrat ZELVORA-TV-API.md).
/// L'ancienne adresse Hostinger ne répond plus depuis le 10/12/2026 : tout passe
/// par le domaine officiel (site et API).
const kZelvoraSite = 'https://zelvoratv.fr';
const kZelvoraApi = '$kZelvoraSite/api';

/// Adresse publique du site, celle que l'utilisateur ouvre (liens, QR code).
const kZelvoraPublicSite = kZelvoraSite;

/// Page du site où l'utilisateur saisit l'identifiant et le code.
const kZelvoraPairPage = '$kZelvoraPublicSite/appareils';

/// Erreur de l'API, avec un message compréhensible (jamais d'identifiants).
class ZelvoraApiException implements Exception {
  ZelvoraApiException(this.message, {this.status});
  final String message;
  final int? status;
  bool get unauthorized => status == 401;
  @override
  String toString() => message;
}

/// Identifiants de l'appareil, renvoyés une seule fois par le serveur.
class DeviceCredentials {
  const DeviceCredentials(this.uid, this.accessKey);
  final String uid;
  final String accessKey;
}

class PairCode {
  const PairCode(this.code, this.deviceUid, this.expiresAt);
  final String code;
  final String deviceUid;
  final DateTime expiresAt;
}

/// Statut de la licence logicielle ZELVORA TV (POST /device/license).
class LicenseInfo {
  const LicenseInfo({
    required this.linked,
    required this.active,
    required this.status,
    required this.trial,
    required this.plan,
    required this.periodEnd,
    required this.expired,
    required this.revoked,
  });
  final bool linked;
  final bool active;
  final String status;
  final bool trial;
  final String plan;
  final DateTime? periodEnd;
  final bool expired;
  final bool revoked;

  factory LicenseInfo.fromJson(Map<String, dynamic> j) => LicenseInfo(
        linked: j['linked'] == true,
        active: j['active'] == true,
        status: j['status'] as String? ?? 'none',
        trial: j['trial'] == true,
        plan: j['plan'] as String? ?? '',
        periodEnd: DateTime.tryParse(j['current_period_end'] as String? ?? '')?.toLocal(),
        expired: j['expired'] == true,
        revoked: j['revoked'] == true,
      );
}

/// Playlist décrite par le site (métadonnées, sans identifiants).
class RemotePlaylist {
  const RemotePlaylist(this.id, this.name, this.type, this.active);
  final String id;
  final String name;
  final String type;
  final bool active;
}

/// Identifiants livrés une seule fois par GET /device/sync.
class PendingCredentials {
  const PendingCredentials({
    required this.playlistId,
    required this.type,
    required this.serverUrl,
    required this.username,
    required this.password,
    required this.m3uUrl,
  });
  final String playlistId;
  final String type;
  final String serverUrl;
  final String username;
  final String password;
  final String m3uUrl;
}

class SyncResult {
  const SyncResult(this.playlists, this.pending);
  final List<RemotePlaylist> playlists;
  final List<PendingCredentials> pending;
}

class ZelvoraApi {
  ZelvoraApi({http.Client? client, this.base = kZelvoraApi}) : _client = client ?? http.Client();
  final http.Client _client;
  final String base;
  static const _timeout = Duration(seconds: 20);

  Future<Map<String, dynamic>> _call(String method, String path, {DeviceCredentials? auth, Map<String, dynamic>? body}) async {
    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (auth != null) 'Authorization': 'Device ${auth.uid}:${auth.accessKey}',
    };
    final uri = Uri.parse('$base$path');
    final http.Response res;
    try {
      res = await (method == 'GET'
              ? _client.get(uri, headers: headers)
              : _client.post(uri, headers: headers, body: jsonEncode(body ?? const {})))
          .timeout(_timeout);
    } catch (_) {
      throw ZelvoraApiException('Impossible de joindre le site ZELVORA TV. Vérifiez la connexion Internet.');
    }
    Map<String, dynamic>? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}
    if (res.statusCode == 200 && data != null) return data;
    throw ZelvoraApiException(
      switch (res.statusCode) {
        401 => 'Appareil non reconnu ou révoqué par le site.',
        429 => 'Trop de demandes vers le site. Réessayez dans quelques minutes.',
        >= 500 => 'Le site ZELVORA TV rencontre un problème. Réessayez plus tard.',
        _ => (data?['error'] as String?) ?? 'Réponse inattendue du site (${res.statusCode}).',
      },
      status: res.statusCode,
    );
  }

  Future<DeviceCredentials> register({
    required String platform,
    required String systemVersion,
    required String appVersion,
    required String deviceName,
  }) async {
    final d = await _call('POST', '/device/register', body: {
      'platform': platform,
      'system_version': systemVersion,
      'app_version': appVersion,
      'device_name': deviceName,
    });
    final uid = d['device_uid'], key = d['access_key'];
    if (uid is! String || key is! String || uid.isEmpty || key.isEmpty) {
      throw ZelvoraApiException('Réponse d’enregistrement incomplète.');
    }
    return DeviceCredentials(uid, key);
  }

  Future<PairCode> pairCode(DeviceCredentials auth) async {
    final d = await _call('POST', '/device/pair-code', auth: auth);
    return PairCode(
      d['code'] as String? ?? '',
      d['device_uid'] as String? ?? auth.uid,
      DateTime.tryParse(d['expires_at'] as String? ?? '')?.toLocal() ?? DateTime.now().add(const Duration(minutes: 5)),
    );
  }

  Future<LicenseInfo> license(DeviceCredentials auth) async =>
      LicenseInfo.fromJson(await _call('POST', '/device/license', auth: auth));

  Future<void> heartbeat(DeviceCredentials auth, {required String systemVersion, required String appVersion}) =>
      _call('POST', '/device/heartbeat', auth: auth, body: {'system_version': systemVersion, 'app_version': appVersion});

  Future<SyncResult> sync(DeviceCredentials auth) async {
    final d = await _call('GET', '/device/sync', auth: auth);
    String s(Object? v) => v is String ? v : '';
    return SyncResult(
      [
        for (final p in (d['playlists'] as List? ?? const []).cast<Map<String, dynamic>>())
          RemotePlaylist(s(p['id']), s(p['name']), s(p['type']), p['active'] != false),
      ],
      [
        for (final c in (d['pending_credentials'] as List? ?? const []).cast<Map<String, dynamic>>())
          PendingCredentials(
            playlistId: s(c['playlist_id']),
            type: s(c['type']),
            serverUrl: s(c['server_url']),
            username: s(c['username']),
            password: s(c['password']),
            m3uUrl: s(c['m3u_url']),
          ),
      ],
    );
  }

  /// status : received, imported ou error.
  Future<void> ack(DeviceCredentials auth, String playlistId, String status, {String error = ''}) => _call(
        'POST',
        '/device/sync/ack',
        auth: auth,
        body: {'playlist_id': playlistId, 'status': status, 'error': error.length > 1000 ? error.substring(0, 1000) : error},
      );
}
