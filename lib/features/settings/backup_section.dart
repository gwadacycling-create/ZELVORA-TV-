import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_log.dart';
import '../../core/theme/app_theme.dart';
import '../../data/backup.dart';
import '../../state/backup_state.dart';
import '../update/update_service.dart';

/// Réglages > Sauvegarde et assistance : sauvegarde chiffrée et journal.
class BackupSection extends ConsumerWidget {
  const BackupSection({super.key});

  static String _stamp() {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}';
  }

  Future<void> _save(BuildContext context, String name, String text, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final uri = await FilePicker.saveFile(
        dialogTitle: 'Enregistrer',
        fileName: name,
        bytes: Uint8List.fromList(utf8.encode(text)),
      );
      if (uri != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e, st) {
      AppLog.instance.error('Enregistrement du fichier $name impossible', e, st);
      messenger.showSnackBar(const SnackBar(content: Text('Impossible d’enregistrer le fichier à cet endroit.')));
    }
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final password = await showDialog<String>(context: context, builder: (_) => const _PasswordDialog(confirm: true));
    if (password == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await ref.read(backupServiceProvider).export(password, appVersion: kAppVersion);
      if (!context.mounted) return;
      await _save(context, 'zelvora-sauvegarde-${_stamp()}.${Backup.fileExtension}', file, 'Sauvegarde enregistrée.');
    } on BackupException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final f = await FilePicker.pickFile(dialogTitle: 'Choisir une sauvegarde ZELVORA TV');
    if (f == null || !context.mounted) return;
    final String text;
    try {
      text = utf8.decode(await f.xFile.readAsBytes());
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Ce fichier n’est pas une sauvegarde ZELVORA TV.')));
      return;
    }
    if (!context.mounted) return;
    final password = await showDialog<String>(context: context, builder: (_) => const _PasswordDialog(confirm: false));
    if (password == null) return;
    try {
      final r = await ref.read(backupServiceProvider).restore(text, password);
      messenger.showSnackBar(SnackBar(
        content: Text('Sauvegarde restaurée : ${r.addedSources} source(s) ajoutée(s), ${r.profiles} profil(s).'),
      ));
    } on BackupException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e, st) {
      AppLog.instance.error('Restauration impossible', e, st);
      messenger.showSnackBar(const SnackBar(content: Text('La restauration a échoué.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'La sauvegarde contient vos sources, profils, favoris, historique et reprises. '
          'Elle est chiffrée avec le mot de passe que vous choisissez : gardez-le, il sera demandé pour la restaurer. '
          'Le journal aide le support à comprendre un problème ; les liens et identifiants y sont masqués.',
          style: TextStyle(color: AppColors.textSecondary, height: 1.5),
        ),
        const SizedBox(height: 16),
        Wrap(spacing: 12, runSpacing: 12, children: [
          _Button(
            key: const Key('backup-export'),
            icon: Icons.save_alt_rounded,
            label: 'Exporter une sauvegarde',
            onPressed: () => _export(context, ref),
          ),
          _Button(
            key: const Key('backup-restore'),
            icon: Icons.settings_backup_restore_rounded,
            label: 'Restaurer une sauvegarde',
            onPressed: () => _restore(context, ref),
          ),
          _Button(
            key: const Key('log-export'),
            icon: Icons.description_outlined,
            label: 'Exporter le journal',
            onPressed: () async {
              final text = await AppLog.instance.export();
              if (context.mounted) await _save(context, 'zelvora-journal-${_stamp()}.txt', text, 'Journal enregistré.');
            },
          ),
        ]),
      ],
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({super.key, required this.icon, required this.label, required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
}

/// Saisie du mot de passe de la sauvegarde (deux fois à l'export).
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.confirm});
  final bool confirm;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _ok() {
    if (_a.text.length < Backup.minPasswordLength) {
      setState(() => _error = 'Au moins ${Backup.minPasswordLength} caractères.');
      return;
    }
    if (widget.confirm && _a.text != _b.text) {
      setState(() => _error = 'Les deux mots de passe sont différents.');
      return;
    }
    Navigator.pop(context, _a.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Mot de passe de la sauvegarde'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.confirm)
              const Text(
                'Ce mot de passe protège vos identifiants IPTV. Sans lui, la sauvegarde ne pourra pas être restaurée.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            TextField(
              key: const Key('backup-password'),
              controller: _a,
              autofocus: true,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mot de passe'),
              onSubmitted: (_) => widget.confirm ? null : _ok(),
            ),
            if (widget.confirm)
              TextField(
                key: const Key('backup-password2'),
                controller: _b,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Confirmer le mot de passe'),
                onSubmitted: (_) => _ok(),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: const TextStyle(color: AppColors.accent)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(key: const Key('backup-password-ok'), onPressed: _ok, child: const Text('Valider')),
      ],
    );
  }
}
