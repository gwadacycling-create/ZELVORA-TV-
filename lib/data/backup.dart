import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../core/background.dart';

/// Sauvegarde chiffrée des réglages de l'utilisateur (sources, favoris,
/// historique, reprise, profils, contrôle parental) dans un seul fichier.
///
/// Le fichier contient des identifiants IPTV : il est toujours chiffré
/// (AES-256-GCM) avec une clé tirée du mot de passe choisi par l'utilisateur
/// (PBKDF2-SHA256). Sans ce mot de passe, le fichier est illisible.
class BackupException implements Exception {
  BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Backup {
  Backup._();

  static const format = 'zelvora-backup';
  static const version = 1;
  static const fileExtension = 'zelvora';
  static const minPasswordLength = 4;
  static const _iterations = 60000;

  /// Chiffre [entries] (clé d'enregistrement -> valeur) avec [password].
  static Future<String> encrypt(Map<String, String> entries, String password, {String appVersion = ''}) async {
    if (password.length < minPasswordLength) {
      throw BackupException('Choisissez un mot de passe d’au moins $minPasswordLength caractères.');
    }
    final payload = utf8.encode(jsonEncode({
      'created': DateTime.now().toIso8601String(),
      'app': appVersion,
      'entries': entries,
    }));
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final nonce = List<int>.generate(12, (_) => rnd.nextInt(256));
    return inBackground(() async {
      final key = await _key(password, salt, _iterations);
      final box = await AesGcm.with256bits().encrypt(payload, secretKey: key, nonce: nonce);
      return const JsonEncoder.withIndent(' ').convert({
        'format': format,
        'version': version,
        'kdf': {'name': 'pbkdf2-sha256', 'iterations': _iterations, 'salt': base64Encode(salt)},
        'cipher': 'aes-256-gcm',
        'nonce': base64Encode(box.nonce),
        'data': base64Encode(box.cipherText),
        'mac': base64Encode(box.mac.bytes),
      });
    });
  }

  /// Déchiffre un fichier de sauvegarde. Lève [BackupException] avec un
  /// message clair (fichier invalide, mot de passe incorrect).
  static Future<Map<String, String>> decrypt(String file, String password) async {
    final Map j;
    final List<int> salt, nonce, data, mac;
    final int iterations;
    try {
      j = jsonDecode(file) as Map;
      if (j['format'] != format) throw const FormatException();
      final kdf = j['kdf'] as Map;
      iterations = (kdf['iterations'] as num).toInt();
      salt = base64Decode(kdf['salt'] as String);
      nonce = base64Decode(j['nonce'] as String);
      data = base64Decode(j['data'] as String);
      mac = base64Decode(j['mac'] as String);
    } catch (_) {
      throw BackupException('Ce fichier n’est pas une sauvegarde ZELVORA TV.');
    }
    if ((j['version'] as num? ?? 0) > version) {
      throw BackupException('Cette sauvegarde vient d’une version plus récente de ZELVORA TV. Mettez l’application à jour.');
    }
    final clear = await inBackground(() async {
      try {
        final key = await _key(password, salt, iterations);
        return await AesGcm.with256bits().decrypt(SecretBox(data, nonce: nonce, mac: Mac(mac)), secretKey: key);
      } on SecretBoxAuthenticationError {
        return null;
      }
    });
    if (clear == null) throw BackupException('Mot de passe incorrect.');
    try {
      final p = jsonDecode(utf8.decode(clear)) as Map;
      return Map<String, String>.from(p['entries'] as Map);
    } catch (_) {
      throw BackupException('La sauvegarde est endommagée.');
    }
  }

  static Future<SecretKey> _key(String password, List<int> salt, int iterations) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
          .deriveKeyFromPassword(password: password, nonce: salt);
}
