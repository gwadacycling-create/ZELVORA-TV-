/// Outils de stabilité du lecteur (sans dépendance au moteur vidéo).
library;

/// Reconnexions limitées avec attente progressive (1, 2, 4, 8, 16 s).
/// Après [stableAfter] de lecture correcte, le compteur repart à zéro :
/// une coupure ponctuelle est réparée, une panne durable n'est pas masquée.
class ReconnectPolicy {
  ReconnectPolicy({this.maxAttempts = 5, this.maxAttemptsBeforeStart = 2, this.stableAfter = const Duration(seconds: 60)});
  final int maxAttempts;
  final int maxAttemptsBeforeStart;
  final Duration stableAfter;

  int attempts = 0;
  int total = 0;
  bool started = false;
  DateTime? _healthySince;

  /// Délai avant le prochain essai, ou null s'il faut abandonner.
  Duration? nextDelay() {
    final limit = started ? maxAttempts : maxAttemptsBeforeStart;
    if (attempts >= limit) return null;
    final d = Duration(seconds: 1 << attempts);
    attempts++;
    total++;
    _healthySince = null;
    return d;
  }

  /// À appeler quand l'image avance normalement.
  void onProgress(DateTime now) {
    started = true;
    _healthySince ??= now;
    if (attempts > 0 && now.difference(_healthySince!) >= stableAfter) attempts = 0;
  }

  /// Nouvelle chaîne : on repart de zéro.
  void reset() {
    attempts = 0;
    total = 0;
    started = false;
    _healthySince = null;
  }
}

final _urlRe = RegExp(r'''([a-zA-Z][a-zA-Z0-9+.-]*)://([^/\s'"?#@]*@)?([^/\s'"?#:]+)(:\d+)?[^\s'"]*''');

/// Masque les URL dans un texte : ne garde que l'hôte, jamais les
/// identifiants, chemins Xtream ou jetons.
String maskUrls(String text) => text.replaceAllMapped(_urlRe, (m) => '${m[1]}://${m[3]}/…');

/// Flux HLS (playlist .m3u8) ou flux continu (MPEG-TS…) ?
bool isHls(String url) => Uri.tryParse(url)?.path.toLowerCase().endsWith('.m3u8') ?? false;

final _httpCodeRe = RegExp(r'(?:HTTP error|Server returned|HTTP/\d(?:\.\d)?) (\d{3})', caseSensitive: false);

/// Code d'erreur HTTP (401, 403, 404...) trouvé dans un message du moteur vidéo.
int? httpErrorCode(String text) {
  final m = _httpCodeRe.firstMatch(text);
  final code = m == null ? null : int.tryParse(m.group(1)!);
  return code != null && code >= 400 ? code : null;
}

/// Erreurs pour lesquelles réessayer ne sert à rien (et peut faire bloquer
/// le compte par le fournisseur) : accès refusé, chaîne supprimée.
bool isFinalHttpError(int? code) => code == 401 || code == 404 || code == 410;

/// Message clair affiché quand la chaîne ne peut pas être lue.
String playbackFailureMessage({int? httpCode, required bool started}) => switch (httpCode) {
      401 || 403 || 407 => 'Accès refusé par votre fournisseur IPTV (code $httpCode) : votre abonnement a peut-être '
          'expiré, ou l’identifiant / le mot de passe a changé. Vérifiez votre compte auprès de votre fournisseur.',
      404 || 410 => 'Cette chaîne est introuvable chez votre fournisseur (code $httpCode) : elle a peut-être été '
          'retirée ou déplacée. Actualisez la playlist depuis l’accueil.',
      429 || 458 || 509 => 'Votre abonnement IPTV est déjà utilisé ailleurs (trop de connexions en même temps, '
          'code $httpCode). Arrêtez la lecture sur l’autre appareil, puis relancez la chaîne.',
      final int c when c >= 500 => 'Le serveur IPTV rencontre un problème (code $c). Réessayez dans quelques minutes.',
      _ => started
          ? 'Le serveur IPTV ne répond plus. La chaîne a été coupée plusieurs fois de suite.'
          : 'Le serveur IPTV ne répond pas pour cette chaîne.',
    };

/// Lien de secours d'une chaîne en direct : beaucoup de serveurs IPTV
/// proposent la même chaîne en .ts et en .m3u8. Null s'il n'y en a pas.
String? alternateLiveUrl(String url) {
  if (!url.startsWith('http://') && !url.startsWith('https://')) return null;
  // Le lien est gardé tel quel (identifiants compris) : seule l'extension change.
  var end = url.length;
  for (final sep in ['?', '#']) {
    final i = url.indexOf(sep);
    if (i >= 0 && i < end) end = i;
  }
  final path = url.substring(0, end);
  final rest = url.substring(end);
  final lower = path.toLowerCase();
  if (lower.endsWith('.ts')) return '${path.substring(0, path.length - 3)}.m3u8$rest';
  if (lower.endsWith('.m3u8') && lower.contains('/live/')) return '${path.substring(0, path.length - 5)}.ts$rest';
  return null;
}
