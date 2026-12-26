import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/zelvora_api.dart' show kZelvoraPublicSite;
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../data/source_repository.dart';
import '../../domain/iptv_source.dart';
import '../../state/provider_prefs.dart';
import '../../state/sources_state.dart';
import '../player/playback.dart';
import '../../state/parental_state.dart';
import '../profiles/profiles_page.dart';
import '../update/update_service.dart';
import 'backup_section.dart';
import 'site_pairing.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(sourcesProvider);
    final prefs = ref.watch(providerPrefsProvider).value ?? ProviderPrefs.empty;
    return PageScaffold(
      title: 'Réglages',
      children: [
        _Section(
          title: 'Mes sources IPTV',
          children: [
            const Text(
              'Ajoutez uniquement des sources auxquelles vous avez légalement accès. '
              'ZELVORA TV ne fournit aucune chaîne ni aucun contenu. '
              'Vos liens et identifiants sont chiffrés sur cet appareil.',
              style: TextStyle(color: AppColors.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 16),
            const SiteStatus(),
            ...switch (sources) {
              AsyncData(:final value) => [
                  for (final s in prefs.sorted(value)) _SourceTile(source: s, all: value, prefs: prefs),
                  if (value.length > 1)
                    SwitchListTile(
                      key: const Key('hide-duplicates'),
                      contentPadding: EdgeInsets.zero,
                      value: prefs.hideDuplicates,
                      onChanged: (v) => ref.read(providerPrefsProvider.notifier).setHideDuplicates(v),
                      title: const Text('Masquer les doublons (mode « Tous les fournisseurs »)'),
                      subtitle: const Text(
                          'Une chaîne est masquée seulement si un fournisseur prioritaire a le même lien, '
                          'ou le même identifiant de guide et le même nom. Rien n’est supprimé.',
                          style: TextStyle(color: AppColors.textSecondary)),
                    ),
                ],
              AsyncError() => [const Text('Impossible de lire les sources enregistrées.')],
              _ => [const LinearProgressIndicator()],
            },
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              _SourceButton(
                icon: Icons.playlist_add_rounded,
                label: 'Playlist M3U / M3U8',
                onPressed: () => showDialog(context: context, builder: (_) => const AddM3uDialog()),
              ),
              _SourceButton(
                icon: Icons.dns_rounded,
                label: 'Compte Xtream Codes',
                onPressed: () => showDialog(context: context, builder: (_) => const AddXtreamDialog()),
              ),
              _SourceButton(
                key: const Key('site-pairing'),
                icon: Icons.qr_code_2_rounded,
                label: 'Configurer depuis le site internet',
                onPressed: () => showDialog(context: context, builder: (_) => const SitePairingDialog()),
              ),
            ]),
          ],
        ),
        const _Section(title: 'Lecture vidéo', children: [_CompatSwitch()]),
        const _Section(title: 'Profils', children: [ProfilesSection()]),
        const _Section(title: 'Contrôle parental', children: [ParentalSwitch()]),
        const _Section(title: 'Sauvegarde et assistance', children: [BackupSection()]),
        const _Section(
          title: 'Mise à jour',
          children: [
            Text('ZELVORA TV · version $kAppVersion', style: TextStyle(color: AppColors.textSecondary)),
            SizedBox(height: 12),
            UpdateCheck(),
          ],
        ),
        const _Section(
          title: 'À propos',
          children: [
            Text(
              'ZELVORA TV est un lecteur : il n’héberge et ne vend aucune chaîne, aucun film ni aucune série. '
              'La rubrique « TV gratuite » affiche seulement les directs publiés par les chaînes elles-mêmes dans leur lecteur officiel (YouTube), '
              'ou autorisés par écrit par la chaîne. '
              'Vous ajoutez vos propres sources (playlist M3U ou compte Xtream Codes), auxquelles vous devez avoir légalement accès. '
              'Vos identifiants restent chiffrés sur cet appareil et ne sont envoyés qu’à votre fournisseur. '
              'Les playlists ajoutées depuis le site officiel transitent par lui, chiffrées, puis y sont effacées dès leur réception.',
              key: Key('legal-notice'),
              style: TextStyle(color: AppColors.textSecondary),
            ),
            SizedBox(height: 8),
            _SiteLinks(),
          ],
        ),
      ],
    );
  }
}

class _SourceTile extends ConsumerWidget {
  const _SourceTile({required this.source, required this.all, required this.prefs});
  final IptvSource source;
  final List<IptvSource> all;
  final ProviderPrefs prefs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(channelCacheProvider)[source.id]?.length;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: Icon(
            switch (source.kind) {
              SourceKind.m3uFile => Icons.insert_drive_file_rounded,
              SourceKind.m3uUrl => Icons.link_rounded,
              SourceKind.xtream => Icons.dns_rounded,
            },
            color: AppColors.accent),
        title: Text.rich(TextSpan(children: [
          TextSpan(text: source.displayName),
          if (prefs.defaultId == source.id)
            const TextSpan(text: '  · par défaut', style: TextStyle(color: AppColors.accentSoft, fontSize: 13)),
          if (prefs.disabled.contains(source.id))
            const TextSpan(text: '  · désactivé', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        ])),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${source.kind == SourceKind.xtream ? 'Xtream Codes' : 'M3U'} · ${source.displayLocation}'
              '${count != null && source.active ? ' · $count chaînes' : ''}'
              '${source.remoteId != null ? ' · depuis le site' : ''}${source.active ? '' : ' · désactivée sur le site'}',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            if (ref.watch(channelsProvider).value?.errors[source.name] case final err?)
              Text('Chargement impossible : $err', style: const TextStyle(color: AppColors.live, fontSize: 13)),
            const SizedBox(height: 4),
            SubscriptionLine(source: source),
          ],
        ),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          _SourceMenu(source: source, all: all, prefs: prefs),
          IconButton(
          tooltip: 'Supprimer',
          icon: const Icon(Icons.delete_outline_rounded),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Supprimer cette source ?'),
                content: Text('« ${source.name} » et ses chaînes seront retirées de l’application.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
                ],
              ),
            );
            if (ok == true) await ref.read(sourcesProvider.notifier).remove(source.id);
          },
        ),
        ]),
      ),
    );
  }
}

/// Gestion d'un fournisseur : défaut, priorité, activation, nom.
class _SourceMenu extends ConsumerWidget {
  const _SourceMenu({required this.source, required this.all, required this.prefs});
  final IptvSource source;
  final List<IptvSource> all;
  final ProviderPrefs prefs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.read(providerPrefsProvider.notifier);
    final sorted = prefs.sorted(all);
    final i = sorted.indexWhere((s) => s.id == source.id);
    final isDefault = prefs.defaultId == source.id;
    final disabled = prefs.disabled.contains(source.id);
    return PopupMenuButton<String>(
      key: Key('source-menu-${source.id}'),
      tooltip: 'Gérer ce fournisseur',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (v) async {
        switch (v) {
          case 'default':
            await p.setDefault(isDefault ? null : source.id);
          case 'up':
            await p.move(all, source.id, -1);
          case 'down':
            await p.move(all, source.id, 1);
          case 'toggle':
            await p.setEnabled(source.id, disabled);
          case 'rename':
            final ctl = TextEditingController(text: source.displayName);
            final name = await showDialog<String>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Renommer le fournisseur'),
                content: TextField(
                  key: const Key('source-rename-field'),
                  controller: ctl,
                  autofocus: true,
                  decoration: InputDecoration(hintText: source.name),
                  onSubmitted: (v) => Navigator.pop(c, v),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
                  FilledButton(
                      key: const Key('source-rename-ok'), onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Enregistrer')),
                ],
              ),
            );
            if (name != null) await ref.read(sourcesProvider.notifier).rename(source.id, name);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: 'default', child: Text(isDefault ? 'Ne plus utiliser par défaut' : 'Utiliser par défaut')),
        if (i > 0) const PopupMenuItem(value: 'up', child: Text('Monter (priorité)')),
        if (i >= 0 && i < sorted.length - 1) const PopupMenuItem(value: 'down', child: Text('Descendre (priorité)')),
        PopupMenuItem(value: 'toggle', child: Text(disabled ? 'Activer' : 'Désactiver temporairement')),
        const PopupMenuItem(value: 'rename', child: Text('Renommer')),
      ],
    );
  }
}

/// Durée de l'abonnement : date de fin et temps restant, quand la source les donne.
class SubscriptionLine extends ConsumerWidget {
  const SubscriptionLine({super.key, required this.source});
  final IptvSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const muted = TextStyle(color: AppColors.textSecondary, fontSize: 13);
    final info = ref.watch(subscriptionInfoProvider(source));
    if (info is AsyncLoading) return const Text('Abonnement : vérification…', style: muted);
    final acc = info.value;
    if (acc == null) {
      return const Text('Abonnement : durée non communiquée par cette source', style: muted);
    }
    final now = DateTime.now();
    final end = acc.expiresAt;
    final inactive = acc.status.isNotEmpty && acc.status.toLowerCase() != 'active';
    final expired = end != null && end.isBefore(now);
    final String label;
    final Color color;
    if (expired) {
      label = 'Abonnement expiré le ${formatDay(end)}';
      color = AppColors.live;
    } else if (inactive) {
      label = 'Abonnement inactif (${acc.status})';
      color = AppColors.live;
    } else if (end == null) {
      label = 'Abonnement illimité';
      color = AppColors.accentSoft;
    } else {
      final days = end.difference(now).inDays;
      label = 'Expire le ${formatDay(end)} · ${remainingLabel(days)}';
      color = days <= 7 ? AppColors.live : (days <= 30 ? AppColors.accent : AppColors.accentSoft);
    }
    final details = [
      if (acc.isTrial) 'essai',
      if (acc.createdAt != null && end != null) 'formule ${planLabel(acc.createdAt!, end)}',
      if (acc.maxConnections != null) '${acc.maxConnections} connexion${acc.maxConnections! > 1 ? 's' : ''}',
    ];
    return Text.rich(
      TextSpan(children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Icon(Icons.event_available_rounded, size: 15, color: color),
          ),
        ),
        TextSpan(text: label, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600)),
        if (details.isNotEmpty) TextSpan(text: ' · ${details.join(' · ')}', style: muted),
      ]),
    );
  }
}

String formatDay(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// « reste 3 mois », « reste 12 jours », « expire aujourd'hui ».
String remainingLabel(int days) {
  if (days <= 0) return 'expire aujourd’hui';
  if (days < 60) return 'reste $days jour${days > 1 ? 's' : ''}';
  final months = (days / 30.44).round();
  if (months < 24) return 'reste $months mois';
  return 'reste ${(days / 365.25).floor()} ans';
}

/// Durée totale de la formule (1 mois, 6 mois, 1 an…), arrondie au mois.
String planLabel(DateTime start, DateTime end) {
  final days = end.difference(start).inDays;
  if (days < 25) return '$days jour${days > 1 ? 's' : ''}';
  final months = (days / 30.44).round();
  if (months % 12 == 0) return months == 12 ? '1 an' : '${months ~/ 12} ans';
  return '$months mois';
}

/// Fenêtre d'ajout d'une playlist M3U (par lien ou par fichier).
class AddM3uDialog extends ConsumerStatefulWidget {
  const AddM3uDialog({super.key});

  @override
  ConsumerState<AddM3uDialog> createState() => _AddM3uDialogState();
}

class _AddM3uDialogState extends ConsumerState<AddM3uDialog> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  SourceKind _kind = SourceKind.m3uUrl;
  String? _filePath;
  bool _legal = false;
  bool _hideUrl = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final f = await FilePicker.pickFile(
      dialogTitle: 'Choisir une playlist M3U',
      type: FileType.custom,
      allowedExtensions: const ['m3u', 'm3u8', 'txt'],
    );
    if (f?.path != null) setState(() => _filePath = f!.path);
  }

  Future<void> _submit() async {
    if (!_legal) {
      setState(() => _error = 'Cochez « Je certifie avoir le droit d’accéder à cette source » pour continuer.');
      return;
    }
    final location = _kind == SourceKind.m3uUrl ? _url.text.trim() : (_filePath ?? '');
    if (location.isEmpty) {
      setState(() => _error = _kind == SourceKind.m3uUrl ? 'Saisissez le lien de la playlist.' : 'Choisissez un fichier.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final n = await ref.read(sourcesProvider.notifier).add(name: _name.text, kind: _kind, location: location);
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Playlist ajoutée : $n chaînes.')));
    } on SourceException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Une erreur inattendue est survenue.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('Ajouter une playlist M3U'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nom (ex. : Ma box TV)'),
            ),
            const SizedBox(height: 16),
            SegmentedButton<SourceKind>(
              segments: const [
                ButtonSegment(value: SourceKind.m3uUrl, label: Text('Lien'), icon: Icon(Icons.link_rounded)),
                ButtonSegment(value: SourceKind.m3uFile, label: Text('Fichier'), icon: Icon(Icons.folder_open_rounded)),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            const SizedBox(height: 12),
            if (_kind == SourceKind.m3uUrl)
              TextField(
                key: const Key('m3u-url'),
                controller: _url,
                obscureText: _hideUrl,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: 'Lien de la playlist (http:// ou https://)',
                  suffixIcon: IconButton(
                    tooltip: _hideUrl ? 'Afficher' : 'Masquer',
                    icon: Icon(_hideUrl ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                    onPressed: () => setState(() => _hideUrl = !_hideUrl),
                  ),
                ),
                onSubmitted: (_) => _busy ? null : _submit(),
              )
            else
              Row(children: [
                OutlinedButton.icon(
                  onPressed: _pickFile,
                  icon: const Icon(Icons.folder_open_rounded),
                  label: const Text('Parcourir…'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(_filePath?.split(RegExp(r'[\\/]')).last ?? 'Aucun fichier choisi',
                      overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.textSecondary)),
                ),
              ]),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _legal,
              onChanged: (v) => setState(() => _legal = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Je certifie avoir le droit d’accéder à cette source.', style: TextStyle(fontSize: 14)),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_error!, style: const TextStyle(color: AppColors.accentSoft)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.onAccent))
              : const Text('Ajouter'),
        ),
      ],
    );
  }
}

/// Fenêtre d'ajout d'un compte Xtream Codes (serveur, identifiant, mot de passe).
class AddXtreamDialog extends ConsumerStatefulWidget {
  const AddXtreamDialog({super.key});

  @override
  ConsumerState<AddXtreamDialog> createState() => _AddXtreamDialogState();
}

class _AddXtreamDialogState extends ConsumerState<AddXtreamDialog> {
  final _name = TextEditingController();
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _legal = false;
  bool _hidePass = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _server, _user, _pass]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_legal) {
      setState(() => _error = 'Cochez « Je certifie avoir le droit d’accéder à cette source » pour continuer.');
      return;
    }
    if (_server.text.trim().isEmpty || _user.text.trim().isEmpty || _pass.text.isEmpty) {
      setState(() => _error = 'Renseignez le serveur, l’identifiant et le mot de passe.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final n = await ref.read(sourcesProvider.notifier).add(
            name: _name.text,
            kind: SourceKind.xtream,
            location: _server.text,
            username: _user.text,
            password: _pass.text,
          );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Compte Xtream ajouté : $n chaînes.')));
    } on SourceException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Une erreur inattendue est survenue.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('Ajouter un compte Xtream Codes'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(controller: _name, autofocus: true, decoration: const InputDecoration(labelText: 'Nom (ex. : Mon abonnement)')),
            const SizedBox(height: 8),
            TextField(
              key: const Key('xt-server'),
              controller: _server,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Adresse du serveur (ex. : http://serveur.com:8080)'),
            ),
            const SizedBox(height: 8),
            TextField(key: const Key('xt-user'), controller: _user, decoration: const InputDecoration(labelText: 'Identifiant')),
            const SizedBox(height: 8),
            TextField(
              key: const Key('xt-pass'),
              controller: _pass,
              obscureText: _hidePass,
              decoration: InputDecoration(
                labelText: 'Mot de passe',
                suffixIcon: IconButton(
                  tooltip: _hidePass ? 'Afficher' : 'Masquer',
                  icon: Icon(_hidePass ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                  onPressed: () => setState(() => _hidePass = !_hidePass),
                ),
              ),
              onSubmitted: (_) => _busy ? null : _submit(),
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _legal,
              onChanged: (v) => setState(() => _legal = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Je certifie avoir le droit d’accéder à ce service.', style: TextStyle(fontSize: 14)),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_error!, style: const TextStyle(color: AppColors.accentSoft)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.onAccent))
              : const Text('Se connecter'),
        ),
      ],
    );
  }
}

class _SourceButton extends StatelessWidget {
  const _SourceButton({super.key, required this.icon, required this.label, required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _CompatSwitch extends ConsumerStatefulWidget {
  const _CompatSwitch();

  @override
  ConsumerState<_CompatSwitch> createState() => _CompatSwitchState();
}

class _CompatSwitchState extends ConsumerState<_CompatSwitch> {
  late bool _value = ref.read(videoCompatModeProvider);

  @override
  Widget build(BuildContext context) {
    final changed = _value != ref.read(videoCompatModeProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _value,
        title: const Text('Mode compatibilité vidéo'),
        subtitle: const Text(
          'À activer si le son fonctionne mais que l’image reste noire. '
          'Désactive l’accélération de la carte graphique.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        onChanged: (v) async {
          setState(() => _value = v);
          await ref.read(secureStoreProvider).write(kVideoCompatKey, v ? '1' : '0');
        },
      ),
      if (changed)
        const Text('Redémarrez ZELVORA TV pour appliquer ce réglage.', style: TextStyle(color: AppColors.accentSoft)),
    ]);
  }
}

/// Recherche et installation manuelle d'une mise à jour (Réglages).
class UpdateCheck extends ConsumerStatefulWidget {
  const UpdateCheck({super.key});

  @override
  ConsumerState<UpdateCheck> createState() => _UpdateCheckState();
}

class _UpdateCheckState extends ConsumerState<UpdateCheck> {
  bool _checking = false;
  bool _checked = false;
  UpdateInfo? _found;
  double? _progress;
  String? _error;

  Future<void> _check() async {
    setState(() { _checking = true; _error = null; });
    final info = await ref.read(updateServiceProvider).check();
    if (!mounted) return;
    setState(() { _checking = false; _checked = true; _found = info; });
  }

  Future<void> _install(UpdateInfo info) async {
    setState(() { _progress = 0; _error = null; });
    try {
      await ref.read(updateServiceProvider).install(info, onProgress: (p) => setState(() => _progress = p));
    } catch (_) {
      if (mounted) setState(() { _progress = null; _error = 'La mise à jour a échoué. Réessayez plus tard.'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(updatesSupportedProvider)) {
      return Text(
        kIsStoreBuild
            ? 'Les mises à jour sont installées par la boutique d’applications.'
            : 'Sur Android, installez la dernière version (fichier APK) depuis la page des versions de ZELVORA TV.',
        style: TextStyle(color: AppColors.textSecondary),
      );
    }
    final found = _found;
    final String status;
    if (_error != null) {
      status = _error!;
    } else if (_progress != null) {
      status = 'Téléchargement de la version ${found?.version}… ${(_progress! * 100).round()} %';
    } else if (_checking) {
      status = 'Recherche en cours…';
    } else if (found != null) {
      status = 'Nouvelle version disponible : ${found.version}';
    } else if (_checked) {
      status = 'Vous avez la dernière version.';
    } else {
      status = 'Les mises à jour s\'installent automatiquement au démarrage.';
    }
    return Wrap(
      spacing: 16,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (found != null && _progress == null)
          FilledButton.icon(
            key: const Key('update-install'),
            onPressed: () => _install(found),
            icon: const Icon(Icons.download_rounded),
            label: Text('Installer la version ${found.version}'),
          )
        else
          OutlinedButton.icon(
            key: const Key('update-check'),
            onPressed: _checking || _progress != null ? null : _check,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Rechercher une mise à jour'),
          ),
        Text(status, style: const TextStyle(color: AppColors.textSecondary)),
      ],
    );
  }
}

/// Contrôle parental : masque les catégories adultes, code PIN pour désactiver.
class ParentalSwitch extends ConsumerWidget {
  const ParentalSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(parentalProvider);
    return SwitchListTile(
      key: const Key('parental-switch'),
      contentPadding: EdgeInsets.zero,
      value: p.enabled,
      title: const Text('Masquer les contenus adultes'),
      subtitle: const Text(
        'Cache les catégories et titres adultes (chaînes, films, séries). Un code PIN est demandé pour désactiver.',
        style: TextStyle(color: AppColors.textSecondary),
      ),
      onChanged: (v) async {
        final messenger = ScaffoldMessenger.of(context);
        final n = ref.read(parentalProvider.notifier);
        if (v) {
          final pin = await askPin(context, 'Choisissez un code PIN');
          if (pin == null) return;
          if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
            messenger.showSnackBar(const SnackBar(content: Text('Le code doit contenir 4 chiffres.')));
            return;
          }
          await n.enable(pin);
        } else {
          if (!context.mounted) return;
          final pin = await askPin(context, 'Code PIN du contrôle parental');
          if (pin == null) return;
          if (!await n.disable(pin)) {
            messenger.showSnackBar(const SnackBar(content: Text('Code incorrect.')));
          }
        }
      },
    );
  }
}

/// Site officiel de ZELVORA TV (GitHub Pages).
const kSiteUrl = 'https://gwadacycling-create.github.io/ZELVORA-TV-/';

/// Liens vers le site : confidentialité, conditions, assistance.
class _SiteLinks extends StatelessWidget {
  const _SiteLinks();

  static Future<void> _open(BuildContext context, String url) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
    // Pas de navigateur (fréquent sur Android TV) : on affiche l'adresse.
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ouvrez cette adresse sur un autre appareil : $url')));
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget link(String label, String page) => TextButton(
          onPressed: () => _open(context, '$kSiteUrl$page'),
          style: TextButton.styleFrom(foregroundColor: AppColors.accent, padding: const EdgeInsets.symmetric(horizontal: 8)),
          child: Text(label),
        );
    return Wrap(spacing: 4, children: [
      link('Politique de confidentialité', 'confidentialite.html'),
      link('Conditions d’utilisation', 'conditions.html'),
      link('Assistance', 'assistance.html'),
      TextButton(
        onPressed: () => _open(context, kZelvoraPublicSite),
        style: TextButton.styleFrom(foregroundColor: AppColors.accent, padding: const EdgeInsets.symmetric(horizontal: 8)),
        child: const Text('Site officiel'),
      ),
    ]);
  }
}
