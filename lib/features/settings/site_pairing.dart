import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_log.dart';
import '../../core/theme/app_theme.dart';
import '../../data/zelvora_api.dart';
import '../../state/cloud_state.dart';
import 'settings_page.dart' show formatDay;

/// Tests : pas d'ouverture automatique du navigateur.
final kSitePairingTest = Platform.environment.containsKey('FLUTTER_TEST');

/// Licence ZELVORA TV + synchronisation manuelle (affiché quand l'appareil est associé).
class SiteStatus extends ConsumerWidget {
  const SiteStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(cloudProvider);
    if (!s.linked) return const SizedBox.shrink();
    const muted = TextStyle(color: AppColors.textSecondary, fontSize: 13);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.cloud_done_rounded, color: AppColors.accent),
          const SizedBox(width: 10),
          const Expanded(child: Text('Associé au site ZELVORA TV', style: TextStyle(fontWeight: FontWeight.w700))),
          TextButton.icon(
            key: const Key('site-sync'),
            onPressed: s.syncing ? null : () => syncWithFeedback(context, ref),
            icon: s.syncing
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync_rounded),
            label: const Text('Synchroniser'),
          ),
        ]),
        const SizedBox(height: 4),
        LicenseLine(license: s.license),
        if (s.lastSync != null)
          Text('Dernière synchronisation : ${_hhmm(s.lastSync!)}${s.lastResult != null ? ' · ${s.lastResult}' : ''}', style: muted),
        if (s.error != null) Text(s.error!, style: const TextStyle(color: AppColors.live, fontSize: 13)),
      ]),
    );
  }
}

Future<void> syncWithFeedback(BuildContext context, WidgetRef ref) async {
  String msg;
  try {
    msg = await ref.read(cloudProvider.notifier).syncNow();
  } on ZelvoraApiException catch (e) {
    msg = e.message;
  }
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// État de la licence logicielle (information seulement : n'empêche pas d'utiliser l'application).
class LicenseLine extends StatelessWidget {
  const LicenseLine({super.key, required this.license});
  final LicenseInfo? license;

  @override
  Widget build(BuildContext context) {
    final l = license;
    final (String text, Color color) = switch (l) {
      null => ('Licence ZELVORA TV : non vérifiée', AppColors.textSecondary),
      LicenseInfo(revoked: true) => ('Appareil révoqué depuis le site', AppColors.live),
      LicenseInfo(linked: false) => ('Licence ZELVORA TV : appareil non associé', AppColors.textSecondary),
      LicenseInfo(active: true, trial: true) =>
        ('Licence ZELVORA TV : essai${l.periodEnd != null ? ' jusqu’au ${formatDay(l.periodEnd!)}' : ''}', AppColors.accentSoft),
      LicenseInfo(active: true) =>
        ('Licence ZELVORA TV : active${l.plan.isNotEmpty ? ' (${l.plan})' : ''}${l.periodEnd != null ? ' · renouvellement le ${formatDay(l.periodEnd!)}' : ''}', AppColors.accentSoft),
      LicenseInfo(expired: true) => ('Licence ZELVORA TV : expirée', AppColors.live),
      _ => ('Licence ZELVORA TV : aucun abonnement actif (${l.status})', AppColors.textSecondary),
    };
    return Text(text, key: const Key('license-line'), style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600));
  }
}

/// « Configurer depuis le site internet » : identifiant + code à saisir sur le site.
class SitePairingDialog extends ConsumerStatefulWidget {
  const SitePairingDialog({super.key});

  @override
  ConsumerState<SitePairingDialog> createState() => _SitePairingDialogState();
}

class _SitePairingDialogState extends ConsumerState<SitePairingDialog> {
  /// Vérification de l'association pendant l'affichage du code (limite du site : 100 requêtes / 5 min).
  static const _pollEvery = Duration(seconds: 8);

  PairCode? _code;
  String? _error;
  String? _result;
  bool _loading = true;
  bool _linked = false;
  Timer? _poll;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _begin();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _begin() async {
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });
    final cloud = ref.read(cloudProvider.notifier);
    try {
      final l = await cloud.refreshLicense();
      if (l.linked && !l.revoked) {
        _onLinked();
        return;
      }
      await _newCode();
    } on ZelvoraApiException catch (e) {
      // Identifiant d'appareil inconnu du site (par exemple créé sur l'ancienne
      // adresse du site) : on en demande un nouveau, une seule fois, pour
      // pouvoir afficher le code d'association.
      if (e.unauthorized && !_autoReset) {
        _autoReset = true;
        AppLog.instance.info('Site ZELVORA TV : appareil inconnu, nouvel enregistrement');
        try {
          await cloud.resetDevice();
          await _newCode();
          return;
        } on ZelvoraApiException catch (e2) {
          if (mounted) setState(() => _error = e2.message);
          return;
        }
      }
      if (mounted) setState(() => _error = e.unauthorized ? '${e.message} Vous pouvez réinitialiser l’appareil.' : e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _autoReset = false;

  bool _opened = false;

  Future<bool> _openSite() async {
    try {
      return await launchUrl(Uri.parse(kZelvoraPairPage), mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  Future<void> _newCode() async {
    _poll?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final c = await ref.read(cloudProvider.notifier).requestPairCode();
      if (!mounted) return;
      setState(() => _code = c);
      _poll = Timer.periodic(_pollEvery, (_) => _check());
      // Sur ordinateur, la page du site s'ouvre directement dans le navigateur
      // (le code reste affiché ici). Sur TV, on garde le QR code.
      if (!_opened && !kSitePairingTest && Platform.isWindows) {
        _opened = true;
        unawaited(_openSite());
      }
    } on ZelvoraApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool get _expired => _code != null && DateTime.now().isAfter(_code!.expiresAt);

  Future<void> _check() async {
    if (_expired) {
      _poll?.cancel();
      return;
    }
    try {
      final l = await ref.read(cloudProvider.notifier).refreshLicense();
      if (l.linked && !l.revoked) _onLinked();
    } on ZelvoraApiException catch (_) {
      // Réseau momentanément indisponible : on réessaie au prochain passage.
    }
  }

  Future<void> _onLinked() async {
    _poll?.cancel();
    if (!mounted) return;
    setState(() {
      _linked = true;
      _loading = true;
    });
    try {
      final r = await ref.read(cloudProvider.notifier).syncNow();
      if (mounted) setState(() => _result = r);
    } on ZelvoraApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reset() async {
    _poll?.cancel();
    setState(() {
      _loading = true;
      _linked = false;
      _code = null;
      _result = null;
      _error = null;
    });
    try {
      await ref.read(cloudProvider.notifier).resetDevice();
      await _begin();
    } on ZelvoraApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 640;
    final license = ref.watch(cloudProvider.select((s) => s.license));
    return AlertDialog(
      title: const Text('Configurer depuis le site internet'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(child: _body(narrow, license)),
      ),
      actions: [
        if (_error != null && !_linked) TextButton(onPressed: _loading ? null : _reset, child: const Text('Réinitialiser l’appareil')),
        if (!_linked && _code != null)
          TextButton(key: const Key('pair-renew'), onPressed: _loading ? null : _newCode, child: const Text('Nouveau code')),
        if (_linked)
          TextButton(key: const Key('pair-relink'), onPressed: _loading ? null : _reset, child: const Text('Associer à un autre compte')),
        if (_linked)
          TextButton(onPressed: _loading ? null : _onLinked, child: const Text('Synchroniser à nouveau')),
        FilledButton(
          key: const Key('pair-close'),
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: Text(_linked ? 'Terminé' : 'Annuler'),
        ),
      ],
    );
  }

  Widget _body(bool narrow, LicenseInfo? license) {
    const muted = TextStyle(color: AppColors.textSecondary, height: 1.4);
    if (_linked) {
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.check_circle_rounded, color: AppColors.accent),
          SizedBox(width: 10),
          Expanded(child: Text('Appareil associé à votre compte.', style: TextStyle(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 8),
        LicenseLine(license: license),
        const SizedBox(height: 14),
        if (_loading) const Row(children: [
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 12),
          Text('Réception des playlists…'),
        ]),
        if (_result != null) Text(_result!, key: const Key('pair-result')),
        if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.live)),
        const SizedBox(height: 10),
        const Text('Ajoutez, modifiez ou supprimez vos playlists sur le site : l’application se met à jour toute seule.', style: muted),
      ]);
    }
    if (_loading && _code == null) {
      return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    }
    if (_code == null) {
      return Text(_error ?? 'Impossible d’obtenir un code.', style: const TextStyle(color: AppColors.live));
    }
    final c = _code!;
    final left = c.expiresAt.difference(DateTime.now());
    final info = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('1. Sur votre téléphone ou ordinateur, ouvrez :', style: muted),
      const SelectableText(kZelvoraPairPage, style: TextStyle(color: AppColors.accentSoft, fontWeight: FontWeight.w600)),
      TextButton.icon(
        key: const Key('open-site'),
        onPressed: () async {
          final ok = await _openSite();
          if (!ok && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Aucun navigateur disponible : ouvrez $kZelvoraPairPage sur un autre appareil.')));
          }
        },
        icon: const Icon(Icons.open_in_new_rounded, size: 18),
        label: const Text('Ouvrir la page du site'),
        style: TextButton.styleFrom(foregroundColor: AppColors.accent, padding: EdgeInsets.zero),
      ),
      const SizedBox(height: 10),
      const Text('2. Choisissez « Associer par code » et saisissez :', style: muted),
      const SizedBox(height: 8),
      const Text('Identifiant de l’appareil', style: muted),
      SelectableText(_groups(c.deviceUid),
          key: const Key('pair-uid'), style: const TextStyle(fontFamily: 'monospace', fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      const Text('Code', style: muted),
      Text(c.code,
          key: const Key('pair-code'),
          style: TextStyle(
            fontSize: 40,
            fontWeight: FontWeight.w900,
            letterSpacing: 8,
            color: _expired ? AppColors.textSecondary : AppColors.textPrimary,
          )),
      Text(
        _expired
            ? 'Code expiré. Demandez un nouveau code.'
            : 'Valable encore ${left.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')} · en attente de l’association…',
        style: TextStyle(color: _expired ? AppColors.live : AppColors.textSecondary, fontSize: 13),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: AppColors.live))),
    ]);
    final qr = Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
      child: QrImageView(data: kZelvoraPairPage, size: narrow ? 150 : 170, padding: EdgeInsets.zero),
    );
    final qrBlock = Column(mainAxisSize: MainAxisSize.min, children: [
      qr,
      const SizedBox(height: 6),
      const Text('Scannez pour ouvrir le site', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
    ]);
    return narrow
        ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [info, const SizedBox(height: 16), Center(child: qrBlock)])
        : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: info), const SizedBox(width: 20), qrBlock]);
  }

  /// Identifiant lisible : groupes de 4 caractères.
  static String _groups(String s) => [for (var i = 0; i < s.length; i += 4) s.substring(i, i + 4 > s.length ? s.length : i + 4)].join(' ');
}
