import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../domain/free_tv.dart';
import '../../state/free_tv_state.dart';
import 'free_tv_widgets.dart';

/// Ouvre le lecteur de la TV gratuite ; [list] = chaînes parcourues avec Haut/Bas.
void openFreeTvChannel(BuildContext context, FreeTvChannel c, List<FreeTvChannel> list) {
  context.push('/free-tv/play', extra: FreeTvPlayArgs(c.id, [for (final x in list) x.id]));
}

class FreeTvPlayArgs {
  const FreeTvPlayArgs(this.channelId, this.listIds);
  final String channelId;
  final List<String> listIds;
}

/// Rubrique « TV gratuite » : chaînes officielles, sans abonnement IPTV ni compte.
class FreeTvPage extends ConsumerStatefulWidget {
  const FreeTvPage({super.key});

  @override
  ConsumerState<FreeTvPage> createState() => _FreeTvPageState();
}

class _FreeTvPageState extends ConsumerState<FreeTvPage> {
  /// null = toutes les catégories ; 'fav' = favoris.
  String? _filter;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(freeTvCatalogProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(freeTvCatalogProvider);
    final favs = ref.watch(freeTvFavoritesProvider);
    final active = catalog.active;
    final cats = catalog.visibleCategories;
    final favChannels = [
      for (final id in favs) ...active.where((c) => c.id == id),
    ];
    final filter = (_filter == 'fav' && favChannels.isEmpty) || (_filter != null && _filter != 'fav' && !cats.any((c) => c.id == _filter))
        ? null
        : _filter;

    final sections = <(FreeTvCategory, List<FreeTvChannel>)>[
      if (filter == 'fav') (const FreeTvCategory(id: 'fav', name: 'Mes favoris', icon: 'star'), favChannels),
      for (final cat in cats)
        if (filter == null || filter == cat.id) (cat, [for (final c in active) if (c.category == cat.id) c]),
    ];

    // Haut/Bas dans le lecteur parcourt toutes les chaînes affichées, dans l'ordre.
    final displayed = [for (final (_, list) in sections) ...list];

    return PageScaffold(
      title: 'TV gratuite',
      subtitle: 'Chaînes officielles en direct, sans abonnement ni compte.',
      children: [
        if (active.isEmpty)
          const EmptyState(
            icon: Icons.connected_tv_rounded,
            title: 'Aucune chaîne pour le moment',
            message: 'Les chaînes gratuites apparaîtront ici dès qu\'elles seront disponibles.',
            showAddSource: false,
          )
        else ...[
          Wrap(spacing: 10, runSpacing: 10, children: [
            _Chip(label: 'Toutes', selected: filter == null, onTap: () => setState(() => _filter = null)),
            if (favChannels.isNotEmpty)
              _Chip(
                label: 'Favoris',
                leading: const Icon(Icons.favorite_rounded, size: 18, color: AppColors.accent),
                selected: filter == 'fav',
                onTap: () => setState(() => _filter = 'fav'),
              ),
            for (final cat in cats)
              _Chip(
                label: cat.name,
                leading: FreeTvCategoryIcon(category: cat, width: 22),
                selected: filter == cat.id,
                onTap: () => setState(() => _filter = cat.id),
              ),
          ]),
          const SizedBox(height: 28),
          for (final (cat, list) in sections)
            if (list.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(children: [
                  FreeTvCategoryIcon(category: cat, width: 26),
                  const SizedBox(width: 10),
                  Text(cat.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                ]),
              ),
              Wrap(spacing: 16, runSpacing: 16, children: [
                for (final c in list)
                  _ChannelCard(
                    channel: c,
                    favorite: favs.contains(c.id),
                    onTap: () => openFreeTvChannel(context, c, displayed),
                    onFavorite: () => ref.read(freeTvFavoritesProvider.notifier).toggle(c.id),
                  ),
              ]),
              const SizedBox(height: 28),
            ],
          const _YouTubeNotice(),
        ],
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap, this.leading});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      avatar: leading,
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      selectedColor: AppColors.accent.withValues(alpha: 0.25),
      side: BorderSide(color: selected ? AppColors.accent : AppColors.border),
    );
  }
}

class _ChannelCard extends StatefulWidget {
  const _ChannelCard({required this.channel, required this.favorite, required this.onTap, required this.onFavorite});
  final FreeTvChannel channel;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback onFavorite;

  @override
  State<_ChannelCard> createState() => _ChannelCardState();
}

class _ChannelCardState extends State<_ChannelCard> {
  bool _focus = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.channel;
    final lit = _focus || _hover;
    return CallbackShortcuts(
      // Touche F (clavier) ou Menu (télécommande) : favori.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF): widget.onFavorite,
        const SingleActivator(LogicalKeyboardKey.contextMenu): widget.onFavorite,
      },
      child: InkWell(
        key: Key('freetv-${c.id}'),
        onTap: widget.onTap,
        onLongPress: widget.onFavorite,
        onFocusChange: (f) => setState(() => _focus = f),
        onHover: (h) => setState(() => _hover = h),
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 260,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: lit ? AppColors.surfaceHigh : AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _focus ? AppColors.accent : AppColors.border, width: _focus ? 2.5 : 1),
          ),
          child: Row(children: [
            FreeTvLogo(channel: c, size: 64),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(freeTvModeLabel(c.mode),
                    maxLines: 2, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5)),
              ]),
            ),
            ExcludeFocus(
              child: IconButton(
                tooltip: widget.favorite ? 'Retirer des favoris (F)' : 'Ajouter aux favoris (F)',
                onPressed: widget.onFavorite,
                icon: Icon(widget.favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: widget.favorite ? AppColors.accent : AppColors.textSecondary),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Mentions exigées par YouTube pour son lecteur intégré.
class _YouTubeNotice extends StatelessWidget {
  const _YouTubeNotice();

  @override
  Widget build(BuildContext context) {
    Future<void> open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView);
    const style = TextStyle(color: AppColors.textSecondary, fontSize: 12.5, height: 1.5);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text(
          'Les directs sont diffusés par les chaînes elles-mêmes, dans leur lecteur officiel (YouTube). '
          'ZELVORA TV ne stocke ni ne modifie ces vidéos. En regardant un direct YouTube, vous acceptez '
          'les Conditions d\'utilisation de YouTube ; les Règles de confidentialité de Google s\'appliquent.',
          style: style,
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 4, children: [
          TextButton(
              onPressed: () => open('https://www.youtube.com/t/terms'),
              child: const Text('Conditions d\'utilisation de YouTube')),
          TextButton(
              onPressed: () => open('https://policies.google.com/privacy'),
              child: const Text('Règles de confidentialité de Google')),
        ]),
      ]),
    );
  }
}
