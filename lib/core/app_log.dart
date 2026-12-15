import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

final _urlRe = RegExp(r'''([a-zA-Z][a-zA-Z0-9+.-]*)://([^/\s'"?#@]*@)?([^/\s'"?#:]+)(:\d+)?[^\s'"]*''');
final _secretRe = RegExp(r'(password|username|pass|user|token)=[^&\s]+', caseSensitive: false);

/// Retire d'un texte tout ce qui pourrait être personnel : liens complets
/// (identifiants, chemins Xtream, jetons) et mots de passe.
String scrubSecrets(String text) =>
    text.replaceAllMapped(_urlRe, (m) => '${m[1]}://${m[3]}/…').replaceAllMapped(_secretRe, (m) => '${m[1]}=…');

/// Journal de l'application : erreurs, plantages et événements importants,
/// écrits dans un fichier sur l'appareil uniquement (rien n'est envoyé).
/// L'utilisateur peut l'exporter depuis Réglages pour le transmettre au support.
///
/// Les liens et identifiants sont toujours masqués avant écriture.
class AppLog {
  AppLog._();
  static final instance = AppLog._();

  /// Taille maximale d'un fichier ; au-delà, l'ancien est gardé en « .1 ».
  static const maxBytes = 512 * 1024;
  static const _memoryLines = 400;

  final _lines = <String>[];
  File? _file;
  IOSink? _sink;
  int _size = 0;
  Future<void>? _opening;

  /// Dossier du journal (modifiable pour les tests).
  Future<Directory> Function() directory = () async => Directory('${(await getApplicationSupportDirectory()).path}/logs');

  /// Dernières lignes gardées en mémoire (export même si le fichier est indisponible).
  List<String> get lines => List.unmodifiable(_lines);

  /// Branche le journal sur les erreurs de Flutter et de Dart.
  void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      error('Erreur d’affichage', details.exception, details.stack);
      previous?.call(details);
    };
    PlatformDispatcher.instance.onError = (e, st) {
      error('Erreur non gérée', e, st);
      return true; // l'application continue au lieu de se fermer
    };
    info('Démarrage de l’application v${const String.fromEnvironment('APP_VERSION', defaultValue: '?')} (${Platform.operatingSystem} ${Platform.operatingSystemVersion})');
  }

  void info(String message) => _write('INFO', message);
  void warn(String message) => _write('ATTENTION', message);

  void error(String message, [Object? e, StackTrace? st]) {
    final details = [
      message,
      if (e != null) '$e',
      if (st != null) st.toString().split('\n').where((l) => l.trim().isNotEmpty).take(12).join('\n    '),
    ].join(' · ');
    _write('ERREUR', details);
  }

  void _write(String level, String message) {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final line = '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} '
        '[$level] ${scrubSecrets(message)}';
    _lines.add(line);
    if (_lines.length > _memoryLines) _lines.removeAt(0);
    if (kDebugMode) debugPrint('[ZELVORA] $line');
    unawaited(_append(line));
  }

  Future<void> _append(String line) async {
    try {
      await (_opening ??= _open());
      final sink = _sink;
      if (sink == null) return;
      sink.writeln(line);
      _size += line.length + 1;
      if (_size > maxBytes) await _rotate();
    } catch (_) {}
  }

  Future<void> _open() async {
    try {
      final dir = await directory();
      await dir.create(recursive: true);
      final f = File('${dir.path}/zelvora.log');
      _size = await f.exists() ? await f.length() : 0;
      _file = f;
      _sink = f.openWrite(mode: FileMode.append);
    } catch (_) {
      _sink = null;
    }
  }

  Future<void> _rotate() async {
    final f = _file;
    if (f == null) return;
    final sink = _sink;
    _sink = null;
    await sink?.flush();
    await sink?.close();
    try {
      await f.rename('${f.path}.1');
    } catch (_) {}
    _size = 0;
    _sink = File(f.path).openWrite(mode: FileMode.append);
  }

  /// Contenu complet du journal (ancien fichier + fichier actuel) à exporter.
  Future<String> export() async {
    final header = 'Journal ZELVORA TV · exporté le ${DateTime.now()}\n'
        'Les liens et identifiants sont masqués.\n\n';
    try {
      await (_opening ??= _open());
      await _sink?.flush();
      final f = _file;
      if (f != null) {
        final old = File('${f.path}.1');
        final parts = [
          if (await old.exists()) await old.readAsString(),
          if (await f.exists()) await f.readAsString(),
        ];
        final text = parts.join();
        if (text.trim().isNotEmpty) return header + text;
      }
    } catch (_) {}
    return header + _lines.join('\n');
  }

  /// Pour les tests : repart d'un journal vide.
  @visibleForTesting
  Future<void> resetForTest(Directory dir) async {
    await _sink?.close();
    _sink = null;
    _file = null;
    _opening = null;
    _size = 0;
    _lines.clear();
    directory = () async => dir;
  }
}
