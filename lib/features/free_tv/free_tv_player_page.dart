import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit_video/media_kit_video.dart' show defaultEnterNativeFullscreen, defaultExitNativeFullscreen;

import '../../core/app_log.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/channel.dart';
import '../../domain/free_tv.dart';
import '../../state/free_tv_state.dart';
import '../player/playback.dart';
import '../player/player_page.dart' show nativeFullscreenProvider;
import 'embed_player.dart';
import 'free_tv_page.dart' show FreeTvPlayArgs;
import 'free_tv_widgets.dart';

/// Construit le lecteur intégré (remplaçable dans les tests, où il n'y a pas de vue web).
typedef EmbedBuilder = Widget Function(
    FreeTvChannel channel, ValueChanged<EmbedStatus> onStatus, EmbedPlayerController controller);
final freeTvEmbedBuilderProvider = Provider<EmbedBuilder>(
  (ref) => (c, onStatus, controller) =>
      EmbedLivePlayer(key: ValueKey(c.id), channel: c, onStatus: onStatus, controller: controller),
);

/// Lecteur plein écran de la TV gratuite.
/// Télécommande / clavier : Haut/Bas = chaîne précédente/suivante, OK = son
/// (s'il a été coupé) ou pause, F = favori, Retour/Échap = liste des chaînes.
/// Rien n'est affiché par-dessus le lecteur officiel : les informations sont
/// dans la barre au-dessus de la vidéo.
class FreeTvPlayerPage extends ConsumerStatefulWidget {
  const FreeTvPlayerPage({super.key, required this.args});
  final FreeTvPlayArgs args;

  @override
  ConsumerState<FreeTvPlayerPage> createState() => _FreeTvPlayerPageState();
}

class _FreeTvPlayerPageState extends ConsumerState<FreeTvPlayerPage> {
  late String _id = widget.args.channelId;
  EmbedStatus _status = const EmbedStatus(EmbedPhase.searching);
  final _controller = EmbedPlayerController();
  final _focus = FocusNode(debugLabel: 'freetv-player');
  late final bool _native = ref.read(nativeFullscreenProvider);
  int _attempt = 0;
  Timer? _zapDebounce;
  String? _reported;

  @override
  void initState() {
    super.initState();
    // Le direct IPTV éventuellement en cours est arrêté (un seul lecteur à la fois).
    Future.microtask(() => ref.read(currentChannelProvider.notifier).stop());
    if (_native) defaultEnterNativeFullscreen();
  }

  @override
  void dispose() {
    _zapDebounce?.cancel();
    _focus.dispose();
    if (_native) defaultExitNativeFullscreen();
    super.dispose();
  }

  FreeTvChannel? get _channel {
    for (final c in ref.read(freeTvCatalogProvider).active) {
      if (c.id == _id) return c;
    }
    return null;
  }

  List<FreeTvChannel> get _list {
    final active = ref.read(freeTvCatalogProvider).active;
    final list = [
      for (final id in widget.args.listIds) ...active.where((c) => c.id == id),
    ];
    return list.isEmpty ? active : list;
  }

  void _zap(int delta) {
    final list = _list;
    if (list.length < 2) return;
    final i = list.indexWhere((c) => c.id == _id);
    final next = list[((i < 0 ? 0 : i) + delta) % list.length];
    setState(() {
      _id = next.id;
      _status = const EmbedStatus(EmbedPhase.searching);
    });
  }

  void _retry() => setState(() {
        _attempt++;
        _status = const EmbedStatus(EmbedPhase.searching);
      });

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/free-tv');
    }
  }

  void _ok() {
    if (_status.phase == EmbedPhase.playing && _status.muted) {
      _controller.unmute();
    } else if (_status.phase == EmbedPhase.playing) {
      _controller.togglePause();
    } else if (_status.phase != EmbedPhase.searching) {
      _retry();
    }
  }

  void _onStatus(EmbedStatus s) {
    if (!mounted) return;
    setState(() => _status = s);
    final c = _channel;
    if (c == null) return;
    switch (s.phase) {
      case EmbedPhase.playing:
        AppLog.instance.info('TV gratuite : ${c.name} en direct (${s.videoId ?? c.mode.name})');
      case EmbedPhase.noLive:
        AppLog.instance.info('TV gratuite : ${c.name}, aucun direct en cours');
      case EmbedPhase.error:
        AppLog.instance.warn('TV gratuite : ${c.name}, erreur de lecture ${s.error}');
        final key = '${c.id}:${s.error}';
        if (_reported != key) {
          _reported = key;
          ref.read(freeTvApiProvider).reportError(c.id, 'erreur ${s.error}');
        }
      default:
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(freeTvCatalogProvider);
    final c = _channel;
    final favs = ref.watch(freeTvFavoritesProvider);
    void toggleFav() {
      if (c != null) ref.read(freeTvFavoritesProvider.notifier).toggle(c.id);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _close,
        const SingleActivator(LogicalKeyboardKey.goBack): _close,
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _zap(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _zap(1),
        const SingleActivator(LogicalKeyboardKey.channelUp): () => _zap(-1),
        const SingleActivator(LogicalKeyboardKey.channelDown): () => _zap(1),
        const SingleActivator(LogicalKeyboardKey.keyF): toggleFav,
        const SingleActivator(LogicalKeyboardKey.contextMenu): toggleFav,
        const SingleActivator(LogicalKeyboardKey.enter): _ok,
        const SingleActivator(LogicalKeyboardKey.select): _ok,
        const SingleActivator(LogicalKeyboardKey.space): _ok,
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): _ok,
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Column(children: [
            _TopBar(
              channel: c,
              status: _status,
              favorite: c != null && favs.contains(c.id),
              onBack: _close,
              onFavorite: toggleFav,
              onUnmute: _controller.unmute,
              category: c == null
                  ? null
                  : ref.read(freeTvCatalogProvider).categories.where((x) => x.id == c.category).firstOrNull,
            ),
            Expanded(child: c == null ? const _Message(icon: Icons.tv_off_rounded, title: 'Chaîne indisponible') : _body(c)),
          ]),
        ),
      ),
    );
  }

  Widget _body(FreeTvChannel c) {
    final phase = _status.phase;
    final message = switch (phase) {
      EmbedPhase.noLive => const _Message(
          icon: Icons.tv_off_rounded,
          title: 'Aucun direct actuellement',
          text: 'Cette chaîne ne diffuse pas de direct en ce moment. Réessayez plus tard ou passez à une autre chaîne (▲ ▼).',
        ),
      EmbedPhase.ended => const _Message(
          icon: Icons.stop_circle_outlined,
          title: 'Le direct est terminé',
          text: 'Passez à une autre chaîne (▲ ▼) ou réessayez plus tard.',
        ),
      EmbedPhase.error => _Message(
          icon: Icons.error_outline_rounded,
          title: 'Lecture impossible',
          text: _errorText(_status.error),
        ),
      _ => null,
    };
    if (message != null) {
      return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        message,
        const SizedBox(height: 20),
        FilledButton.icon(onPressed: _retry, icon: const Icon(Icons.refresh_rounded), label: const Text('Réessayer (OK)')),
      ]);
    }
    if (c.mode == FreeTvMode.hls) return _HlsView(key: ValueKey('${c.id}-$_attempt'), channel: c, onStatus: _onStatus);
    final player = KeyedSubtree(
      key: ValueKey('${c.id}-$_attempt'),
      child: ref.read(freeTvEmbedBuilderProvider)(c, _onStatus, _controller),
    );
    // Le lecteur reste toujours entièrement visible (règles YouTube) ; pendant la
    // recherche du direct, aucune vidéo ne joue.
    return Stack(fit: StackFit.expand, children: [
      player,
      if (phase == EmbedPhase.searching)
        const IgnorePointer(child: ColoredBox(color: Colors.black, child: _Message(icon: Icons.search_rounded, title: 'Recherche du direct…', busy: true))),
    ]);
  }
}

String _errorText(String? code) => switch (code) {
      '150' || '101' => 'La chaîne n\'autorise pas la lecture de cette vidéo en dehors de YouTube.',
      '100' => 'La vidéo n\'existe plus.',
      '2' => 'Adresse de vidéo incorrecte.',
      '5' => 'Le lecteur n\'a pas pu lire cette vidéo sur cet appareil.',
      'api' => 'Le lecteur YouTube n\'a pas pu être chargé. Vérifiez la connexion Internet.',
      'webview2-absent' => 'Le composant Microsoft Edge WebView2 est absent de cet ordinateur. Installez-le depuis le site de Microsoft, puis réessayez.',
      _ => 'Erreur ${code ?? 'inconnue'}. Vérifiez la connexion Internet puis réessayez.',
    };

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.channel,
    required this.status,
    required this.favorite,
    required this.onBack,
    required this.onFavorite,
    required this.onUnmute,
    this.category,
  });
  final FreeTvChannel? channel;
  final FreeTvCategory? category;
  final EmbedStatus status;
  final bool favorite;
  final VoidCallback onBack;
  final VoidCallback onFavorite;
  final VoidCallback onUnmute;

  @override
  Widget build(BuildContext context) {
    final c = channel;
    final live = status.phase == EmbedPhase.playing;
    return Container(
      height: 60,
      color: AppColors.background,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(children: [
        ExcludeFocus(
          child: IconButton(
            tooltip: 'Retour (Échap)',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        const SizedBox(width: 6),
        if (c != null) ...[
          FreeTvLogo(channel: c, size: 40),
          const SizedBox(width: 12),
          if (category != null) ...[FreeTvCategoryIcon(category: category, width: 24), const SizedBox(width: 10)],
          Flexible(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              if (live && status.title.isNotEmpty)
                Text(status.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5)),
            ]),
          ),
          const SizedBox(width: 12),
          if (live) const RedLiveBadge(),
        ],
        const Spacer(),
        if (live && status.muted)
          ExcludeFocus(
            child: TextButton.icon(
              onPressed: onUnmute,
              icon: const Icon(Icons.volume_off_rounded),
              label: const Text('Son coupé : appuyez sur OK'),
            ),
          ),
        const Text('▲ ▼ chaîne   ·   F favori   ·   Retour', style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5)),
        ExcludeFocus(
          child: IconButton(
            tooltip: favorite ? 'Retirer des favoris (F)' : 'Ajouter aux favoris (F)',
            onPressed: onFavorite,
            icon: Icon(favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: favorite ? AppColors.accent : AppColors.textSecondary),
          ),
        ),
      ]),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, this.text, this.busy = false});
  final IconData icon;
  final String title;
  final String? text;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          busy ? const SizedBox(width: 40, height: 40, child: CircularProgressIndicator()) : Icon(icon, size: 56, color: AppColors.accentSoft),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          if (text != null) ...[
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Text(text!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary, height: 1.5)),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Flux HLS autorisé par écrit : lu par le lecteur ZELVORA (même moteur que l'IPTV).
class _HlsView extends ConsumerStatefulWidget {
  const _HlsView({super.key, required this.channel, required this.onStatus});
  final FreeTvChannel channel;
  final ValueChanged<EmbedStatus> onStatus;

  @override
  ConsumerState<_HlsView> createState() => _HlsViewState();
}

class _HlsViewState extends ConsumerState<_HlsView> {
  late final Playback _pb = ref.read(playbackProvider);
  StreamSubscription<String>? _err;

  @override
  void initState() {
    super.initState();
    final c = widget.channel;
    _err = _pb.errors.listen((e) => widget.onStatus(EmbedStatus(EmbedPhase.error, error: e)));
    _pb.play(Channel(name: c.name, url: c.url!, logo: c.logo, group: 'TV gratuite')).then((_) {
      if (mounted) widget.onStatus(EmbedStatus(EmbedPhase.playing, title: c.description));
    });
  }

  @override
  void dispose() {
    _err?.cancel();
    _pb.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _pb.view();
}
