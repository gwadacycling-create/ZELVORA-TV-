import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/channel_tiles.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/visuals.dart';
import '../../core/widgets/country_flag.dart';
import '../../domain/channel.dart';
import '../../state/library_state.dart';
import '../../state/order_state.dart';
import '../../state/sources_state.dart';
import '../player/playback.dart';
import '../player/player_page.dart';
import '../player/volume_control.dart';

/// TV en direct : bannière, catégories, chaînes et lecteur.
class LivePage extends ConsumerWidget {
  const LivePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(channelsProvider);
    final narrow = MediaQuery.sizeOf(context).width < 700;
    return Stack(children: [
      HeroHeader(
        height: narrow ? 170 : 230,
        sunX: 0.8,
        child: Padding(
          padding: EdgeInsets.fromLTRB(narrow ? 20 : 40, narrow ? 16 : 24, 32, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const LiveBadge(),
                const SizedBox(height: 8),
                Text('TV en direct', style: TextStyle(fontSize: narrow ? 32 : 46, fontWeight: FontWeight.w900, height: 1.1)),
                if (!narrow) ...[
                  const SizedBox(height: 6),
                  const Text(
                    'Regardez vos chaînes en direct et profitez d’une expérience TV premium sur ZELVORA TV.',
                    style: TextStyle(fontSize: 16, color: Color(0xFFE4E4E7)),
                  ),
                ],
              ]),
            ),
            if (!narrow) const TopBar(),
          ]),
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(narrow ? 12 : 32, narrow ? 150 : 200, narrow ? 12 : 32, 24),
        child: async.when(
          loading: () => const Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircularProgressIndicator(color: AppColors.accent),
              SizedBox(height: 16),
              Text('Chargement des chaînes…', style: TextStyle(color: AppColors.textSecondary)),
            ]),
          ),
          error: (e, _) => Center(child: Text('Erreur : $e')),
          data: (data) {
            final banners = [for (final e in data.errors.entries) _ErrorBanner(source: e.key, message: e.value)];
            if (data.channels.isEmpty) {
              return SingleChildScrollView(
                child: Column(children: [
                  ...banners,
                  const EmptyState(
                    icon: Icons.live_tv_rounded,
                    title: 'Aucune chaîne pour le moment',
                    message:
                        'Ajoutez une playlist M3U ou un compte Xtream Codes dans les réglages pour afficher vos chaînes ici.',
                  ),
                ]),
              );
            }
            return Column(children: [...banners, Expanded(child: _LiveLayout(data: data))]);
          },
        ),
      ),
    ]);
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.source, required this.message});
  final String source;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xEE160F1F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.5)),
      ),
      child: Text('« $source » : $message'),
    );
  }
}

class _LiveLayout extends ConsumerWidget {
  const _LiveLayout({required this.data});
  final ChannelsData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final organize = ref.watch(organizeModeProvider);
    return LayoutBuilder(builder: (context, box) {
      final showPreview = box.maxWidth > 1050;
      final showCats = box.maxWidth > 640;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showCats) ...[
            SizedBox(width: (box.maxWidth > 1250 ? 270 : 220) + (organize ? 60 : 0), child: _Categories(data: data)),
            const SizedBox(width: 22),
          ],
          SizedBox(
            width: showPreview ? 390 : null,
            child: showPreview ? const _ChannelList() : null,
          ),
          if (!showPreview)
            Expanded(
              child: showCats
                  ? const _ChannelList()
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _CategoryButton(data: data),
                      const SizedBox(height: 10),
                      const Expanded(child: _ChannelList()),
                    ]),
            ),
          if (showPreview) ...[
            const SizedBox(width: 22),
            const Expanded(child: RepaintBoundary(child: _Preview())),
          ],
        ],
      );
    });
  }
}

class _Categories extends ConsumerWidget {
  const _Categories({required this.data});
  final ChannelsData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(liveFilterProvider).category;
    // Chaînes regroupées par pays (France et Royaume-Uni en tête par défaut),
    // puis les catégories d'origine de la playlist, dans l'ordre choisi par l'utilisateur.
    final cats = ref.watch(liveCategoriesProvider);
    if (ref.watch(organizeModeProvider)) return _OrganizeCategories(data: data, cats: cats);
    final order = ref.watch(channelOrderProvider);
    void pick(String? c) => ref.read(liveFilterProvider.notifier).setCategory(c);
    // Liste construite à la demande : rapide même avec des centaines de catégories.
    final items = <Widget Function()>[
      () => _CategoryCard(
            label: 'Toutes les chaînes',
            icon: Icons.grid_view_rounded,
            count: data.channels.length,
            selected: selected == null,
            onTap: () => pick(null),
          ),
      if (cats.custom.isNotEmpty) () => const _SectionTitle('Mes catégories'),
      for (final g in cats.custom)
        () => _CategoryCard(
              label: g.name,
              icon: Icons.star_rounded,
              count: customChannels(data, g).length,
              selected: selected == g.filter,
              onTap: () => pick(g.filter),
            ),
      for (final code in cats.countries)
        () => _CategoryCard(
              label: categoryLabel(order, countryFilter(code)),
              icon: Icons.grid_view_rounded,
              leading: CountryFlagIcon(code: code),
              count: data.byCountry[code]?.length ?? 0,
              selected: selected == countryFilter(code),
              onTap: () => pick(countryFilter(code)),
            ),
      if (cats.groups.isNotEmpty) () => const _SectionTitle('Catégories de la playlist'),
      for (final g in cats.groups)
        () => _CategoryCard(
              label: categoryLabel(order, g),
              icon: categoryIcon(g),
              count: data.byCategory[g]?.length ?? 0,
              selected: g == selected,
              onTap: () => pick(g),
            ),
    ];
    return Material(
      type: MaterialType.transparency,
      child: ListView.separated(
        padding: const EdgeInsets.only(top: 6, bottom: 6, left: 2, right: 2),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, i) => items[i](),
      ),
    );
  }
}

/// Téléphone : la colonne des catégories est remplacée par ce bouton,
/// qui l'ouvre en panneau (mêmes catégories, même mode « Organiser »).
class _CategoryButton extends ConsumerWidget {
  const _CategoryButton({required this.data});
  final ChannelsData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cat = ref.watch(liveFilterProvider.select((f) => f.category));
    final label = cat == null ? 'Toutes les chaînes' : categoryLabel(ref.watch(channelOrderProvider), cat);
    return OutlinedButton.icon(
      key: const Key('category-button'),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.background,
        builder: (context) => SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.8,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            child: Consumer(builder: (context, ref, _) {
              // Choisir une catégorie (hors mode « Organiser ») ferme le panneau.
              ref.listen(liveFilterProvider.select((f) => f.category), (_, _) {
                if (!ref.read(organizeModeProvider)) Navigator.pop(context);
              });
              return _Categories(data: data);
            }),
          ),
        ),
      ),
      icon: const Icon(Icons.category_rounded),
      label: Text('Catégorie : $label', maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        alignment: Alignment.centerLeft,
        side: const BorderSide(color: AppColors.border),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14, left: 4),
        child: Text(text, style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w700, fontSize: 14)),
      );
}

/// Rangement des pays et des catégories : glisser-déposer (poignée),
/// flèches haut / bas (télécommande) et œil pour masquer.
class _OrganizeCategories extends ConsumerStatefulWidget {
  const _OrganizeCategories({required this.data, required this.cats});
  final ChannelsData data;
  final LiveCategories cats;

  @override
  ConsumerState<_OrganizeCategories> createState() => _OrganizeCategoriesState();
}

class _OrganizeCategoriesState extends ConsumerState<_OrganizeCategories> with _MoveFocus {
  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final countries = widget.cats.countries;
    final groups = widget.cats.groups;
    final custom = widget.cats.custom;
    final state = ref.watch(channelOrderProvider);
    final hidden = state.hiddenCategories;
    final order = ref.read(channelOrderProvider.notifier);
    final selected = ref.watch(liveFilterProvider).category;

    void moveCustom(int from, int to) {
      if (to < 0 || to >= custom.length) return;
      order.setGroupsOrder([for (final g in moveItem(custom, from, to)) g.id]);
      afterMove(custom[from].filter, to < from);
    }

    void moveCountry(int from, int to) {
      if (to < 0 || to >= countries.length) return;
      order.setCountries(moveItem(countries, from, to));
      afterMove(countryFilter(countries[from]), to < from);
    }

    void moveGroup(int from, int to) {
      if (to < 0 || to >= groups.length) return;
      order.setGroups(moveItem(groups, from, to));
      afterMove(groups[from], to < from);
    }

    Widget row(String id, int i, int len, Widget leading, String label, void Function(int, int) move) => _OrganizeRow(
          key: ValueKey(id),
          index: i,
          leading: leading,
          label: label,
          menu: {
            'Renommer': () => _renameCategory(context, ref, id),
            if (id.startsWith(kCustomPrefix)) 'Supprimer': () => _deleteCategory(context, ref, id),
          },
          hidden: hidden.contains(id),
          selected: selected == id,
          upNode: node('$id/up'),
          downNode: node('$id/down'),
          onTap: () => ref.read(liveFilterProvider.notifier).setCategory(id),
          onUp: i == 0 ? null : () => move(i, i - 1),
          onDown: i == len - 1 ? null : () => move(i, i + 1),
          onToggle: () => order.toggleCategory(id),
        );

    Widget sliverList(int len, Widget Function(int) build, void Function(int, int) move) => SliverReorderableList(
          itemCount: len,
          itemBuilder: (context, i) => build(i),
          onReorderItem: move,
          proxyDecorator: (child, _, _) => Material(type: MaterialType.transparency, child: child),
        );

    return Material(
      type: MaterialType.transparency,
      child: CustomScrollView(slivers: [
        SliverPadding(
          padding: const EdgeInsets.only(top: 6, left: 2, right: 2),
          sliver: SliverToBoxAdapter(
            child: _CategoryCard(
              label: 'Toutes les chaînes',
              icon: Icons.grid_view_rounded,
              count: data.channels.length,
              selected: selected == null,
              onTap: () => ref.read(liveFilterProvider.notifier).setCategory(null),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 14, left: 4),
            child: Row(children: [
              const Expanded(
                child: Text('Mes catégories',
                    style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w700, fontSize: 14)),
              ),
              TextButton.icon(
                key: const Key('group-create'),
                onPressed: () => _createCategory(context, ref),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text('Nouvelle'),
                style: TextButton.styleFrom(foregroundColor: AppColors.accent),
              ),
            ]),
          ),
        ),
        sliverList(
          custom.length,
          (i) => row(custom[i].filter, i, custom.length, const Icon(Icons.star_rounded, color: AppColors.accent, size: 24),
              custom[i].name, moveCustom),
          moveCustom,
        ),
        const SliverToBoxAdapter(child: _SectionTitle('Pays')),
        sliverList(
          countries.length,
          (i) => row(countryFilter(countries[i]), i, countries.length, CountryFlagIcon(code: countries[i]),
              categoryLabel(state, countryFilter(countries[i])), moveCountry),
          moveCountry,
        ),
        if (groups.isNotEmpty) ...[
          const SliverToBoxAdapter(child: _SectionTitle('Catégories de la playlist')),
          sliverList(
            groups.length,
            (i) => row(groups[i], i, groups.length, Icon(categoryIcon(groups[i]), color: Colors.white, size: 24),
                categoryLabel(state, groups[i]), moveGroup),
            moveGroup,
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 6)),
      ]),
    );
  }
}

/// Après un déplacement à la télécommande, garde le focus sur la même flèche
/// de l'élément déplacé.
mixin _MoveFocus<T extends StatefulWidget> on State<T> {
  final _nodes = <String, FocusNode>{};

  FocusNode node(String id) => _nodes.putIfAbsent(id, FocusNode.new);

  void afterMove(String id, bool up) {
    final n = _nodes[up ? '$id/up' : '$id/down'];
    if (n == null || !n.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) n.requestFocus();
    });
  }

  @override
  void dispose() {
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }
}

/// Ligne en mode « Organiser » : poignée, contenu, flèches haut / bas, œil.
class _OrganizeRow extends StatelessWidget {
  const _OrganizeRow({
    super.key,
    required this.index,
    required this.leading,
    required this.label,
    required this.hidden,
    required this.upNode,
    required this.downNode,
    required this.onToggle,
    this.subtitle,
    this.selected = false,
    this.onTap,
    this.onUp,
    this.onDown,
    this.height = 60,
    this.menu = const {},
    this.checked,
    this.onCheck,
  });
  final int index;

  /// Actions du menu « ⋮ » (libellé -> action).
  final Map<String, VoidCallback> menu;

  /// Case de sélection (chaînes) : null = pas de case.
  final bool? checked;
  final VoidCallback? onCheck;
  final Widget leading;
  final String label;
  final String? subtitle;
  final bool hidden;
  final bool selected;
  final FocusNode upNode;
  final FocusNode downNode;
  final VoidCallback? onTap;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final VoidCallback onToggle;
  final double height;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, String tip, VoidCallback? onPressed, {FocusNode? focusNode, Key? key}) => IconButton(
          key: key,
          focusNode: focusNode,
          tooltip: tip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(34, 27),
            fixedSize: const Size(34, 27),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: Icon(icon, size: 22),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        height: height,
        padding: const EdgeInsets.only(left: 2, right: 4),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF1B1426) : const Color(0xE616161B),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? AppColors.accent : AppColors.border, width: selected ? 2 : 1),
        ),
        child: Row(children: [
          if (checked != null)
            Checkbox(key: const Key('order-check'), value: checked, onChanged: (_) => onCheck?.call()),
          ReorderableDragStartListener(
            index: index,
            child: const MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                child: Icon(Icons.drag_indicator_rounded, color: AppColors.textSecondary),
              ),
            ),
          ),
          Expanded(
            child: Opacity(
              opacity: hidden ? 0.4 : 1,
              child: InkWell(
                onTap: onTap,
                canRequestFocus: false,
                borderRadius: BorderRadius.circular(8),
                child: Row(children: [
                  leading,
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
          Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            btn(Icons.keyboard_arrow_up_rounded, 'Monter', onUp, focusNode: upNode, key: const Key('order-up')),
            btn(Icons.keyboard_arrow_down_rounded, 'Descendre', onDown, focusNode: downNode, key: const Key('order-down')),
          ]),
          btn(hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded, hidden ? 'Afficher' : 'Masquer', onToggle,
              key: const Key('order-hide')),
          if (menu.isNotEmpty)
            PopupMenuButton<VoidCallback>(
              key: const Key('order-menu'),
              tooltip: 'Plus d’actions',
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.more_vert_rounded, size: 22),
              onSelected: (action) => action(),
              itemBuilder: (_) => [for (final e in menu.entries) PopupMenuItem(value: e.value, child: Text(e.key))],
            ),
        ]),
      ),
    );
  }
}

class _CategoryCard extends StatefulWidget {
  const _CategoryCard(
      {required this.label, required this.icon, required this.count, required this.selected, required this.onTap, this.leading});
  final String label;
  final IconData icon;
  final Widget? leading;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_CategoryCard> createState() => _CategoryCardState();
}

class _CategoryCardState extends State<_CategoryCard> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    return InkWell(
      onTap: widget.onTap,
      onFocusChange: (f) => setState(() => _active = f),
      onHover: (h) => setState(() => _active = h),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 60,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          gradient: sel
              ? LinearGradient(colors: [AppColors.accent.withValues(alpha: 0.95), AppColors.accentEnd.withValues(alpha: 0.85)])
              : null,
          color: sel ? null : (_active ? AppColors.surfaceHigh : const Color(0xE616161B)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: sel || _active ? AppColors.accent : AppColors.border, width: sel || _active ? 2 : 1),
          boxShadow: sel ? AppColors.glow(0.35) : null,
        ),
        child: Row(children: [
          widget.leading ?? Icon(widget.icon, color: Colors.white, size: 24),
          const SizedBox(width: 14),
          Expanded(
            child: Text(widget.label,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          Text('${widget.count}', style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

class _ChannelList extends ConsumerWidget {
  const _ChannelList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(visibleChannelsProvider);
    final current = ref.watch(currentChannelProvider);
    final organize = ref.watch(organizeModeProvider);
    final wide = MediaQuery.sizeOf(context).width > 1330;
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text('Chaînes (${list.length})',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            ),
            if (organize)
              IconButton(
                key: const Key('order-reset'),
                tooltip: 'Revenir à l’ordre d’origine',
                onPressed: () => _confirmReset(context, ref),
                icon: const Icon(Icons.restart_alt_rounded),
              ),
            TextButton.icon(
              key: const Key('organize-toggle'),
              onPressed: ref.read(organizeModeProvider.notifier).toggle,
              icon: Icon(organize ? Icons.check_rounded : Icons.swap_vert_rounded, size: 20),
              label: Text(organize ? 'Terminer' : 'Organiser', style: const TextStyle(fontWeight: FontWeight.w700)),
              style: TextButton.styleFrom(foregroundColor: organize ? AppColors.accent : Colors.white),
            ),
          ]),
          if (organize)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Glissez la poignée ou utilisez les flèches pour ranger. L’œil masque ou affiche.',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            ),
          if (organize) _SelectionBar(visible: list),
          const SizedBox(height: 10),
          TextField(
            decoration: InputDecoration(
              hintText: 'Rechercher une chaîne',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: const Color(0xE616161B),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
              enabledBorder:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
            ),
            onChanged: ref.read(liveFilterProvider.notifier).setQuery,
          ),
          const SizedBox(height: 10),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('Aucune chaîne trouvée', style: TextStyle(color: AppColors.textSecondary)))
                : organize
                    ? _OrganizeChannels(list: list)
                    : ListView.builder(
                    itemCount: list.length,
                    itemExtent: 82,
                    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                    itemBuilder: (context, i) {
                      final c = list[i];
                      final playing = current?.key == c.key;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: ChannelTile(
                          channel: c,
                          number: i + 1,
                          playing: playing,
                          onTap: () {
                            final n = ref.read(currentChannelProvider.notifier);
                            if (playing || !wide) {
                              if (!playing) n.play(c);
                              context.push('/player');
                            } else {
                              n.play(c);
                            }
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Chaînes cochées en mode « Organiser » (identifiants stables).
final selectedChannelsProvider = NotifierProvider<SelectedChannelsNotifier, Set<String>>(SelectedChannelsNotifier.new);

class SelectedChannelsNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    // Sélection vidée en quittant le mode « Organiser ».
    ref.watch(organizeModeProvider);
    return const {};
  }

  void toggle(String key) => state = state.contains(key) ? ({...state}..remove(key)) : {...state, key};
  void addAll(Iterable<String> keys) => state = {...state, ...keys};
  void clear() => state = const {};
}

Future<String?> _askName(BuildContext context, {required String title, String initial = '', String action = 'Valider'}) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('group-name'),
        controller: ctl,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Ex. : Caraïbes – Antilles'),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(key: const Key('group-name-ok'), onPressed: () => Navigator.pop(context, ctl.text), child: Text(action)),
      ],
    ),
  );
}

Future<void> _createCategory(BuildContext context, WidgetRef ref, [List<String> keys = const []]) async {
  final name = await _askName(context, title: 'Nouvelle catégorie', action: 'Créer');
  if (name == null) return;
  await ref.read(channelOrderProvider.notifier).createGroup(name, keys);
}

Future<void> _renameCategory(BuildContext context, WidgetRef ref, String filter) async {
  final current = categoryLabel(ref.read(channelOrderProvider), filter);
  final custom = filter.startsWith(kCustomPrefix);
  final name = await _askName(context, title: custom ? 'Renommer la catégorie' : 'Renommer (laisser vide pour le nom d’origine)',
      initial: current);
  if (name == null) return;
  await ref.read(channelOrderProvider.notifier).rename(filter, name);
}

Future<void> _deleteCategory(BuildContext context, WidgetRef ref, String filter) async {
  final name = categoryLabel(ref.read(channelOrderProvider), filter);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Supprimer « $name » ?'),
      content: const Text('Seule votre catégorie est supprimée : les chaînes restent dans leurs catégories d’origine.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
        FilledButton(key: const Key('group-delete-ok'), onPressed: () => Navigator.pop(context, true), child: const Text('Supprimer')),
      ],
    ),
  );
  if (ok != true) return;
  if (ref.read(liveFilterProvider).category == filter) ref.read(liveFilterProvider.notifier).setCategory(null);
  await ref.read(channelOrderProvider.notifier).deleteGroup(filter.substring(kCustomPrefix.length));
}

/// Ajoute les chaînes cochées à une ou plusieurs catégories personnalisées.
Future<void> _addSelectedToGroups(BuildContext context, WidgetRef ref) async {
  final keys = ref.read(selectedChannelsProvider).toList();
  if (keys.isEmpty) return;
  final chosen = await showDialog<Set<String>>(
    context: context,
    builder: (context) => _GroupPicker(count: keys.length),
  );
  if (chosen == null) return;
  final order = ref.read(channelOrderProvider.notifier);
  if (chosen.contains('')) {
    if (!context.mounted) return;
    await _createCategory(context, ref, keys);
    chosen.remove('');
  }
  if (chosen.isNotEmpty) await order.addToGroups(chosen, keys);
  ref.read(selectedChannelsProvider.notifier).clear();
}

class _GroupPicker extends ConsumerStatefulWidget {
  const _GroupPicker({required this.count});
  final int count;

  @override
  ConsumerState<_GroupPicker> createState() => _GroupPickerState();
}

class _GroupPickerState extends ConsumerState<_GroupPicker> {
  final _chosen = <String>{};

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(channelOrderProvider.select((o) => o.custom));
    return AlertDialog(
      title: Text('Ajouter ${widget.count} chaîne${widget.count > 1 ? 's' : ''} à…'),
      content: SizedBox(
        width: 380,
        child: ListView(shrinkWrap: true, children: [
          for (final g in groups)
            CheckboxListTile(
              key: ValueKey('pick-${g.id}'),
              value: _chosen.contains(g.id),
              onChanged: (_) => setState(() => _chosen.contains(g.id) ? _chosen.remove(g.id) : _chosen.add(g.id)),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(g.name),
            ),
          CheckboxListTile(
            key: const Key('pick-new'),
            value: _chosen.contains(''),
            onChanged: (_) => setState(() => _chosen.contains('') ? _chosen.remove('') : _chosen.add('')),
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Nouvelle catégorie…'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          key: const Key('pick-ok'),
          onPressed: _chosen.isEmpty ? null : () => Navigator.pop(context, {..._chosen}),
          child: const Text('Ajouter'),
        ),
      ],
    );
  }
}

/// Barre d'actions sur les chaînes cochées.
class _SelectionBar extends ConsumerWidget {
  const _SelectionBar({required this.visible});
  final List<Channel> visible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sel = ref.watch(selectedChannelsProvider);
    final cat = ref.watch(liveFilterProvider.select((f) => f.category));
    final notifier = ref.read(selectedChannelsProvider.notifier);
    final inCustom = cat != null && cat.startsWith(kCustomPrefix);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(sel.isEmpty ? 'Cochez des chaînes pour les regrouper' : '${sel.length} sélectionnée${sel.length > 1 ? 's' : ''}',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        TextButton(
          key: const Key('select-all'),
          onPressed: () => notifier.addAll([for (final c in visible) c.key]),
          child: const Text('Tout cocher'),
        ),
        if (sel.isNotEmpty) ...[
          FilledButton.icon(
            key: const Key('selection-add'),
            onPressed: () => _addSelectedToGroups(context, ref),
            icon: const Icon(Icons.playlist_add_rounded, size: 20),
            label: const Text('Ajouter à…'),
          ),
          if (inCustom)
            OutlinedButton.icon(
              key: const Key('selection-remove'),
              onPressed: () async {
                await ref.read(channelOrderProvider.notifier).removeFromGroup(cat.substring(kCustomPrefix.length), sel);
                notifier.clear();
              },
              icon: const Icon(Icons.playlist_remove_rounded, size: 20),
              label: const Text('Retirer'),
            ),
          TextButton(key: const Key('selection-clear'), onPressed: notifier.clear, child: const Text('Décocher')),
        ],
      ]),
    );
  }
}

Future<void> _confirmReset(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Revenir à l’ordre d’origine ?'),
      content: const Text('Les chaînes et les catégories reprennent l’ordre et les noms du fournisseur, et tout ce qui était masqué '
          'réapparaît. Vos catégories personnalisées sont conservées.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
        FilledButton(
            key: const Key('order-reset-confirm'), onPressed: () => Navigator.pop(context, true), child: const Text('Réinitialiser')),
      ],
    ),
  );
  if (ok == true) await ref.read(channelOrderProvider.notifier).reset();
}

/// Rangement des chaînes de la catégorie choisie.
class _OrganizeChannels extends ConsumerStatefulWidget {
  const _OrganizeChannels({required this.list});
  final List<Channel> list; // chaînes affichées (éventuellement filtrées par la recherche)

  @override
  ConsumerState<_OrganizeChannels> createState() => _OrganizeChannelsState();
}

class _OrganizeChannelsState extends ConsumerState<_OrganizeChannels> with _MoveFocus {
  /// Déplace une chaîne de la liste affichée ; l'ordre complet de la catégorie
  /// est enregistré (la recherche peut n'en montrer qu'une partie).
  void _move(int from, int to) {
    final shown = widget.list;
    if (to < 0 || to >= shown.length || from == to) return;
    final item = shown[from];
    final target = shown[to];
    final full = [for (final c in ref.read(orderedChannelsProvider)) c.key];
    final keys = [...full]..remove(item.key);
    final t = keys.indexOf(target.key);
    if (t < 0) return;
    keys.insert(to > from ? t + 1 : t, item.key);
    final cat = ref.read(liveFilterProvider).category ?? kAllChannelsId;
    ref.read(channelOrderProvider.notifier).setChannels(cat, keys);
    afterMove(item.key, to < from);
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    final hidden = ref.watch(channelOrderProvider.select((o) => o.hiddenChannels));
    final selected = ref.watch(selectedChannelsProvider);
    return ReorderableListView.builder(
      itemCount: list.length,
      itemExtent: 82,
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      proxyDecorator: (child, _, _) => Material(type: MaterialType.transparency, child: child),
      onReorderItem: _move,
      itemBuilder: (context, i) {
        final c = list[i];
        return _OrganizeRow(
          key: ValueKey(c.key),
          index: i,
          height: 72,
          leading: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 34,
              child: Text((i + 1).toString().padLeft(3, '0'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            ),
            ChannelLogo(url: c.logo, size: 44, fallbackIcon: categoryIcon(c.group)),
          ]),
          label: c.name,
          subtitle: c.group,
          hidden: hidden.contains(c.key),
          upNode: node('${c.key}/up'),
          downNode: node('${c.key}/down'),
          onUp: i == 0 ? null : () => _move(i, i - 1),
          onDown: i == list.length - 1 ? null : () => _move(i, i + 1),
          onToggle: () => ref.read(channelOrderProvider.notifier).toggleChannel(c.key),
          checked: selected.contains(c.key),
          onCheck: () => ref.read(selectedChannelsProvider.notifier).toggle(c.key),
        );
      },
    );
  }
}

/// Carte de chaîne : numéro, logo, nom, badge EN DIRECT.
class ChannelTile extends StatefulWidget {
  const ChannelTile({super.key, required this.channel, required this.number, required this.playing, required this.onTap, this.subtitle});
  final Channel channel;
  final String? subtitle;
  final int number;
  final bool playing;
  final VoidCallback onTap;

  @override
  State<ChannelTile> createState() => _ChannelTileState();
}

class _ChannelTileState extends State<ChannelTile> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.channel;
    final hl = widget.playing || _active;
    return InkWell(
      onTap: widget.onTap,
      onFocusChange: (f) => setState(() => _active = f),
      onHover: (h) => setState(() => _active = h),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: widget.playing ? const Color(0xFF1B1426) : const Color(0xE616161B),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: hl ? AppColors.accent : AppColors.border, width: hl ? 2 : 1),
          boxShadow: widget.playing ? AppColors.glow(0.35) : null,
        ),
        child: Row(children: [
          SizedBox(
            width: 38,
            child: Text(widget.number.toString().padLeft(3, '0'),
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          ),
          ChannelLogo(url: c.logo, size: 50, fallbackIcon: categoryIcon(c.group)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              if ((widget.subtitle ?? c.group).isNotEmpty)
                Text(widget.subtitle ?? c.group,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            ]),
          ),
          FavoriteButton(channel: c, size: 20),
          widget.playing ? const Icon(Icons.graphic_eq_rounded, color: AppColors.accent) : const LiveBadge(small: true),
        ]),
      ),
    );
  }
}

class _Preview extends ConsumerWidget {
  const _Preview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentChannelProvider);
    final playback = ref.watch(playbackProvider);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white24, width: 1.5),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24)],
            ),
            clipBehavior: Clip.antiAlias,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: current == null
                  ? Container(
                      color: Colors.black,
                      alignment: Alignment.center,
                      child: const Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.live_tv_rounded, size: 42, color: AppColors.textSecondary),
                        SizedBox(height: 10),
                        Text('Choisissez une chaîne', style: TextStyle(color: AppColors.textSecondary)),
                      ]),
                    )
                  : GestureDetector(
                      onDoubleTap: () => context.push('/player'),
                      child: Stack(fit: StackFit.expand, children: [
                        playback.view(),
                        PlaybackStatus(playback: playback, channelKey: current.key),
                        // Bandeau haut : logo, nom, EN DIRECT, plein écran.
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(14, 12, 8, 24),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                  begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xCC000000), Colors.transparent]),
                            ),
                            child: Row(children: [
                              ChannelLogo(url: current.logo, size: 40, fallbackIcon: categoryIcon(current.group)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(current.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                                  const Row(children: [
                                    Icon(Icons.circle, size: 9, color: AppColors.live),
                                    SizedBox(width: 6),
                                    Text('EN DIRECT', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                  ]),
                                ]),
                              ),
                              IconButton(
                                tooltip: 'Plein écran',
                                onPressed: () => context.push('/player'),
                                icon: const Icon(Icons.fullscreen_rounded, size: 30),
                              ),
                            ]),
                          ),
                        ),
                        // Bandeau bas : pause et volume.
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(6, 18, 10, 4),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                  begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xCC000000), Colors.transparent]),
                            ),
                            child: Row(children: [
                              IconButton(
                                tooltip: 'Pause / lecture',
                                onPressed: playback.togglePause,
                                icon: const Icon(Icons.pause_rounded, size: 30),
                              ),
                              const Spacer(),
                              const Flexible(child: VolumeControl(width: 110)),
                            ]),
                          ),
                        ),
                      ]),
                    ),
            ),
          ),
          const SizedBox(height: 18),
          if (current != null) ...[
            Text(current.name,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(current.group.isEmpty ? 'Chaîne en direct' : current.group,
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 16)),
              const _Tag('LIVE'),
            ]),
            const SizedBox(height: 18),
            Wrap(spacing: 12, runSpacing: 10, children: [
              FilledButton.icon(
                onPressed: () => context.push('/player'),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Regarder', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
              _OutlineAction(icon: Icons.list_rounded, label: 'Voir le guide', onPressed: () => context.go('/guide')),
              _OutlineAction(
                  icon: Icons.stop_rounded, label: 'Arrêter', onPressed: () => ref.read(currentChannelProvider.notifier).stop()),
            ]),
          ] else
            const Text('Cliquez sur une chaîne pour l’aperçu, puis à nouveau pour le plein écran.',
                style: TextStyle(color: AppColors.textSecondary)),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), border: Border.all(color: Colors.white54)),
      child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

class _OutlineAction extends StatelessWidget {
  const _OutlineAction({required this.icon, required this.label, required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label, style: const TextStyle(fontSize: 16)),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: const BorderSide(color: Colors.white38),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
