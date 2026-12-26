import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/app_log.dart';
import '../../domain/free_tv.dart';

/// Origine déclarée au lecteur YouTube (identifiant de l'application, au
/// format demandé par les règles « Required Minimum Functionality » de YouTube :
/// https + identifiant d'application en guise de domaine). Elle est envoyée
/// comme « Referer » ; aucune requête n'atteint réellement ce domaine, la page
/// du lecteur est fournie par l'application.
const kEmbedOrigin = 'https://com.zelvora.tv';
const _pageUrl = '$kEmbedOrigin/lecteur';

enum EmbedPhase { searching, playing, noLive, ended, error }

class EmbedStatus {
  const EmbedStatus(this.phase, {this.title = '', this.videoId, this.muted = false, this.error});
  final EmbedPhase phase;
  final String title;
  final String? videoId;
  final bool muted;
  final String? error;
}

/// Commandes envoyées au lecteur officiel (API officielle, sans modifier le lecteur).
class EmbedPlayerController {
  InAppWebViewController? _web;
  Future<void> unmute() async => _web?.evaluateJavascript(source: 'window.zUnmute && window.zUnmute();');
  Future<void> togglePause() async => _web?.evaluateJavascript(source: 'window.zToggle && window.zToggle();');
}

/// Lecteur officiel (YouTube, Dailymotion ou page partenaire) affiché dans une
/// vue web intégrée à ZELVORA TV. Rien n'est superposé au lecteur.
class EmbedLivePlayer extends StatefulWidget {
  const EmbedLivePlayer({super.key, required this.channel, required this.onStatus, this.controller});
  final FreeTvChannel channel;
  final ValueChanged<EmbedStatus> onStatus;
  final EmbedPlayerController? controller;

  @override
  State<EmbedLivePlayer> createState() => _EmbedLivePlayerState();
}

/// Windows : la vue web (WebView2) doit écrire son profil dans un dossier de
/// l'utilisateur (le dossier d'installation n'est pas modifiable).
Future<WebViewEnvironment?>? _windowsEnv;
Future<WebViewEnvironment?> _environment() {
  if (kIsWeb || !Platform.isWindows) return Future.value(null);
  return _windowsEnv ??= () async {
    final version = await WebViewEnvironment.getAvailableVersion();
    if (version == null) throw StateError('webview2-absent');
    final dir = await getApplicationSupportDirectory();
    return WebViewEnvironment.create(settings: WebViewEnvironmentSettings(userDataFolder: '${dir.path}\\webview'));
  }();
}

class _EmbedLivePlayerState extends State<EmbedLivePlayer> {
  late final Future<WebViewEnvironment?> _env = _environment();
  late final String _html = embedPageHtml(widget.channel);

  void _emit(EmbedStatus s) {
    if (mounted) widget.onStatus(s);
  }

  void _onMessage(List<dynamic> args) {
    if (args.isEmpty) return;
    Map<String, dynamic> m;
    try {
      m = jsonDecode('${args.first}') as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final title = '${m['title'] ?? ''}';
    switch (m['type']) {
      case 'searching':
        _emit(const EmbedStatus(EmbedPhase.searching));
      case 'playing':
        _emit(EmbedStatus(EmbedPhase.playing, title: title, videoId: m['videoId'] as String?, muted: m['muted'] == true));
      case 'unmuted':
        _emit(EmbedStatus(EmbedPhase.playing, title: title, videoId: m['videoId'] as String?));
      case 'muted':
        _emit(EmbedStatus(EmbedPhase.playing, title: title, videoId: m['videoId'] as String?, muted: true));
      case 'nolive':
        _emit(const EmbedStatus(EmbedPhase.noLive));
      case 'ended':
        _emit(const EmbedStatus(EmbedPhase.ended));
      case 'error':
        _emit(EmbedStatus(EmbedPhase.error, error: '${m['code']}'));
      case 'log':
        AppLog.instance.warn('TV gratuite (${widget.channel.id}) : ${m['msg']}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<WebViewEnvironment?>(
      future: _env,
      builder: (context, snap) {
        if (snap.hasError) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _emit(const EmbedStatus(EmbedPhase.error, error: 'webview2-absent')));
          return const ColoredBox(color: Colors.black);
        }
        if (snap.connectionState != ConnectionState.done) return const ColoredBox(color: Colors.black);
        final windows = !kIsWeb && Platform.isWindows;
        return InAppWebView(
          webViewEnvironment: snap.data,
          // Android : page fournie avec son adresse de base (= Referer).
          initialData: windows ? null : InAppWebViewInitialData(data: _html, baseUrl: WebUri(_pageUrl)),
          // Windows : la vue web ne sait pas donner une adresse à une page fournie,
          // on intercepte donc l'ouverture de l'adresse du lecteur.
          initialUrlRequest: windows ? URLRequest(url: WebUri(_pageUrl)) : null,
          shouldInterceptRequest: windows
              ? (controller, request) async {
                  final u = request.url;
                  if (u.host != Uri.parse(kEmbedOrigin).host) return null;
                  return WebResourceResponse(
                    contentType: 'text/html',
                    contentEncoding: 'utf-8',
                    data: Uint8List.fromList(utf8.encode(_html)),
                    statusCode: 200,
                    reasonPhrase: 'OK',
                    headers: {'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store'},
                  );
                }
              : null,
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            mediaPlaybackRequiresUserGesture: false,
            allowsInlineMediaPlayback: true,
            transparentBackground: false,
            supportZoom: false,
            disableContextMenu: true,
            useHybridComposition: true,
            isInspectable: kDebugMode,
          ),
          onWebViewCreated: (c) {
            widget.controller?._web = c;
            c.addJavaScriptHandler(handlerName: 'zelvora', callback: _onMessage);
          },
          onReceivedError: (c, request, error) {
            if (request.isForMainFrame ?? false) {
              _emit(EmbedStatus(EmbedPhase.error, error: 'page: ${error.type}'));
            }
          },
          onConsoleMessage: kDebugMode ? (c, m) => debugPrint('[lecteur] ${m.message}') : null,
          // Liens du lecteur (« Regarder sur YouTube »…) : jamais d'ouverture
          // d'une autre application ; la navigation hors du lecteur est bloquée.
          shouldOverrideUrlLoading: (c, action) async {
            final u = action.request.url;
            if (u == null || !(action.isForMainFrame)) return NavigationActionPolicy.ALLOW;
            return u.host == Uri.parse(kEmbedOrigin).host ? NavigationActionPolicy.ALLOW : NavigationActionPolicy.CANCEL;
          },
          onCreateWindow: (c, action) async => false,
        );
      },
    );
  }

  @override
  void dispose() {
    // Libère le lecteur (son, réseau, mémoire) dès que l'écran est quitté.
    final web = widget.controller?._web;
    widget.controller?._web = null;
    web?.evaluateJavascript(source: 'window.zStop && window.zStop();').catchError((_) => null);
    super.dispose();
  }
}

/// Page HTML qui charge le lecteur officiel. Exposée pour les tests.
String embedPageHtml(FreeTvChannel c) {
  final cfg = jsonEncode({
    'mode': c.mode.name,
    'channelId': c.youtubeChannelId,
    'videoId': c.videoId,
    'url': c.url,
    'name': c.name,
  }).replaceAll('</', '<\\/');
  final body = switch (c.mode) {
    FreeTvMode.youtube => _youtubeScript,
    _ => _iframeScript,
  };
  return '''<!doctype html>
<html lang="fr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body{margin:0;width:100%;height:100%;background:#000;overflow:hidden}
#p,iframe{position:absolute;left:0;top:0;width:100%;height:100%;border:0}</style>
</head><body><div id="p"></div>
<script>
var CFG = $cfg;
function send(t, d) { d = d || {}; d.type = t;
  try { window.flutter_inappwebview.callHandler('zelvora', JSON.stringify(d)); } catch (e) {} }
window.onerror = function (m) { send('log', { msg: String(m) }); };
$body
</script></body></html>''';
}

/// YouTube : recherche du direct en cours uniquement avec l'API officielle du
/// lecteur (IFrame Player API). Une vidéo n'est lue que si YouTube l'indique
/// comme un direct (isLive) ET qu'elle démarre réellement : une émission
/// enregistrée n'est jamais présentée comme un direct.
const _youtubeScript = r'''
var player = null, started = false, lastErr = null, current = null, searching = true;
function sleep(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
var tag = document.createElement('script');
tag.src = 'https://www.youtube.com/iframe_api';
tag.onerror = function () { send('error', { code: 'api' }); };
document.head.appendChild(tag);

function onYouTubeIframeAPIReady() {
  player = new YT.Player('p', {
    width: '100%', height: '100%',
    playerVars: { playsinline: 1, rel: 0, autoplay: 0, origin: location.origin,
                  widget_referrer: location.origin + '/' },
    events: {
      onReady: function () { run(); },
      onStateChange: function (e) {
        if (!started) return;
        if (e.data === 0) send('ended');
      },
      onError: function (e) {
        lastErr = e.data;
        if (started) send('error', { code: e.data });
      }
    }
  });
}

// Teste une vidéo : chargée sans le son et masquée par l'écran « Recherche du
// direct », elle n'est gardée que si YouTube la signale comme direct (isLive)
// et qu'elle démarre réellement. Une vidéo enregistrée est arrêtée aussitôt.
async function tryLive(id) {
  lastErr = null; started = false; current = id;
  player.mute();
  player.loadVideoById(id);
  var live = false;
  for (var i = 0; i < 45; i++) {
    await sleep(150);
    if (lastErr !== null) return false;
    var d = player.getVideoData() || {};
    var s = player.getPlayerState();
    if (d.video_id !== id) continue;
    if (!live) {
      if (d.isLive === true) live = true;
      // L'information « direct » arrive en même temps que la lecture : une
      // vidéo qui joue sans être un direct est une émission enregistrée.
      else if ((s === 1 && i >= 3) || i > 20) { player.stopVideo(); return false; }
    }
    if (live && s === 1 && player.getDuration() > 0) return true;
    if (s === 0) { player.stopVideo(); return false; }
  }
  // Direct programmé mais pas encore commencé, ou direct qui ne démarre pas.
  player.stopVideo();
  return false;
}

async function confirmPlaying(id) {
  started = true;
  player.unMute(); player.setVolume(100);
  await sleep(1200);
  var muted = false;
  if (player.getPlayerState() !== 1) {
    // Lecture avec le son refusée par la vue web : on garde le son coupé,
    // l'utilisateur le réactive avec OK.
    player.mute(); player.playVideo(); muted = true;
  }
  var d = player.getVideoData();
  var wasMuted = muted || player.isMuted();
  send('playing', { videoId: id, title: d.title || '', muted: wasMuted });
  // Le son peut aussi être réactivé (ou coupé) avec les boutons du lecteur
  // YouTube : on suit son état pour que l'indication « Son coupé » reste juste.
  var watch = setInterval(function () {
    if (!player) { clearInterval(watch); return; }
    var m = player.isMuted() || player.getVolume() === 0;
    if (m !== wasMuted) {
      wasMuted = m;
      var v = player.getVideoData();
      send(m ? 'muted' : 'unmuted', { videoId: v.video_id, title: v.title || '' });
    }
  }, 1000);
}

async function run() {
  send('searching');
  var tried = {};
  try {
    if (CFG.videoId) {
      tried[CFG.videoId] = 1;
      if (await tryLive(CFG.videoId)) { await confirmPlaying(CFG.videoId); return; }
    }
    if (CFG.channelId && CFG.channelId.indexOf('UC') === 0) {
      // Liste officielle des directs de la chaîne (du plus récent au plus ancien).
      lastErr = null;
      player.cuePlaylist({ listType: 'playlist', list: 'UULV' + CFG.channelId.substring(2) });
      var list = null;
      for (var i = 0; i < 30; i++) {
        await sleep(200);
        if (lastErr !== null) break;
        list = player.getPlaylist && player.getPlaylist();
        if (list && list.length) break;
      }
      list = list || [];
      for (var j = 0; j < Math.min(list.length, 6); j++) {
        var id = list[j];
        if (tried[id]) continue;
        tried[id] = 1;
        if (await tryLive(id)) { await confirmPlaying(id); return; }
      }
    }
  } catch (e) { send('log', { msg: 'recherche: ' + e }); }
  stopAll();
  send('nolive');
}

function stopAll() {
  try { if (player) { player.stopVideo(); player.destroy(); player = null; } } catch (e) {}
}
window.zStop = stopAll;
window.zUnmute = function () {
  if (!player) return; player.unMute(); player.setVolume(100);
  var d = player.getVideoData();
  send('unmuted', { videoId: d.video_id, title: d.title || '' });
};
window.zToggle = function () {
  if (!player) return;
  if (player.getPlayerState() === 1) player.pauseVideo(); else player.playVideo();
};
''';

/// Dailymotion / lecteur partenaire : le lecteur officiel est affiché tel quel.
const _iframeScript = r'''
var src = CFG.mode === 'dailymotion'
  ? 'https://geo.dailymotion.com/player.html?video=' + encodeURIComponent(CFG.videoId)
  : CFG.url;
var f = document.createElement('iframe');
f.allow = 'autoplay; fullscreen; encrypted-media; picture-in-picture';
f.referrerPolicy = 'strict-origin-when-cross-origin';
f.src = src;
f.onload = function () { send('playing', { title: CFG.name }); };
document.getElementById('p').appendChild(f);
send('searching');
window.zStop = function () { f.src = 'about:blank'; };
''';
