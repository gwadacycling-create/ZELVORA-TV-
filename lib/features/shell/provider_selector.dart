import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../state/provider_prefs.dart';
import '../../state/sources_state.dart';

/// Choix du fournisseur affiché (un seul ou tous). Visible dès 2 fournisseurs actifs.
class ProviderSelector extends ConsumerStatefulWidget {
  const ProviderSelector({super.key, this.expanded = true, this.compact = false});
  final bool expanded;

  /// Barre fine du téléphone.
  final bool compact;

  @override
  ConsumerState<ProviderSelector> createState() => _ProviderSelectorState();
}

class _ProviderSelectorState extends ConsumerState<ProviderSelector> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(sourcesProvider).value ?? const [];
    final prefs = ref.watch(providerPrefsProvider).value;
    if (prefs == null) return const SizedBox.shrink();
    final enabled = prefs.sorted([for (final s in sources) if (prefs.enabled(s)) s]);
    if (enabled.length < 2) return const SizedBox.shrink();
    final current = enabled.where((s) => s.id == prefs.selected).firstOrNull;
    final label = current?.displayName ?? 'Tous les fournisseurs';
    final pad = widget.compact ? const EdgeInsets.fromLTRB(12, 6, 12, 2) : const EdgeInsets.symmetric(horizontal: 14, vertical: 4);
    return Padding(
      padding: pad,
      child: Tooltip(
        message: widget.expanded ? '' : 'Fournisseur : $label',
        child: InkWell(
          key: const Key('provider-selector'),
          onTap: () => _pick(context),
          onFocusChange: (f) => setState(() => _focused = f),
          borderRadius: BorderRadius.circular(12),
          focusColor: Colors.transparent,
          child: Container(
            height: widget.compact ? 40 : 48,
            padding: EdgeInsets.symmetric(horizontal: widget.expanded ? 14 : 0),
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _focused ? AppColors.accent : AppColors.border, width: _focused ? 2 : 1),
            ),
            child: Row(
              mainAxisAlignment: widget.expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                const Icon(Icons.dns_rounded, color: AppColors.accentSoft, size: 22),
                if (widget.expanded) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(label,
                        key: const Key('provider-current'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                  ),
                  const Icon(Icons.unfold_more_rounded, color: AppColors.textSecondary, size: 20),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context) async {
    final sources = ref.read(sourcesProvider).value ?? const [];
    final prefs = ref.read(providerPrefsProvider).value ?? ProviderPrefs.empty;
    final enabled = prefs.sorted([for (final s in sources) if (prefs.enabled(s)) s]);
    final choice = await showDialog<(String?,)>(
      context: context,
      builder: (c) {
        Widget option(String? id, String label, {String? note}) {
          final sel = prefs.selected == id || (id == null && !enabled.any((s) => s.id == prefs.selected));
          return ListTile(
            key: Key('provider-option-${id ?? 'all'}'),
            autofocus: sel,
            selected: sel,
            selectedColor: AppColors.accentSoft,
            leading: Icon(sel ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
            title: Text(label),
            subtitle: note == null ? null : Text(note, style: const TextStyle(color: AppColors.textSecondary)),
            onTap: () => Navigator.pop(c, (id,)),
          );
        }

        return SimpleDialog(
          title: const Text('Fournisseur IPTV'),
          children: [
            option(null, 'Tous les fournisseurs', note: prefs.hideDuplicates ? 'Doublons masqués' : null),
            for (final s in enabled) option(s.id, s.displayName, note: s.id == prefs.defaultId ? 'Par défaut' : null),
          ],
        );
      },
    );
    if (choice != null) await ref.read(providerPrefsProvider.notifier).select(choice.$1);
  }
}
