import 'dart:developer' show Timeline;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

import 'app_log.dart';
import 'freeze_monitor.dart';

/// Mesure, sans rien changer au fonctionnement, ce que voit l'utilisateur :
/// - images de l'écran affichées en retard (dessin / carte graphique) ;
/// - clics de souris reçus en retard par l'application ;
/// - clics dont le relâchement n'arrive pas (bouton « resté appuyé »).
/// Chaque anomalie est notée dans le journal exportable (Réglages).
class InputMonitor {
  InputMonitor._();
  static final instance = InputMonitor._();

  static const _limit = Duration(milliseconds: 700);
  bool _started = false;

  /// Écart minimal observé entre l'heure d'un clic et l'heure de son traitement
  /// (les deux horloges n'ont pas la même origine : seul l'écart en plus compte).
  int? _baseOffset;
  final _downAt = <int, int>{};
  final _lastLog = <String, DateTime>{};

  void start() {
    if (_started) return;
    _started = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void _log(String kind, String what) {
    // Au plus une ligne par seconde et par type, pour ne pas remplir le journal.
    final now = DateTime.now();
    final last = _lastLog[kind];
    if (last != null && now.difference(last) < const Duration(seconds: 1)) return;
    _lastLog[kind] = now;
    final ctx = [FreezeMonitor.instance.context, FreezeMonitor.instance.task].where((s) => s.isNotEmpty).join(', ');
    AppLog.instance.warn('$what${ctx.isEmpty ? '' : ' ($ctx)'}');
  }

  void _onPointer(PointerEvent e) {
    if (e is! PointerDownEvent && e is! PointerUpEvent) return;
    final now = Timeline.now;
    final offset = now - e.timeStamp.inMicroseconds;
    if (_baseOffset == null || offset < _baseOffset!) _baseOffset = offset;
    final late = offset - _baseOffset!;
    if (late > _limit.inMicroseconds) {
      _log('retard', 'Clic reçu avec ${(late / 1e6).toStringAsFixed(1)} s de retard');
    }
    if (e is PointerDownEvent) {
      _downAt[e.pointer] = now;
    } else {
      final down = _downAt.remove(e.pointer);
      if (down != null && now - down > 2000000) {
        _log('bouton', 'Bouton de la souris relâché après ${((now - down) / 1e6).toStringAsFixed(1)} s');
      }
    }
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      if (t.totalSpan > _limit) {
        _log('image', 'Image affichée en retard : ${(t.totalSpan.inMilliseconds / 1000).toStringAsFixed(1)} s '
            '(calcul ${t.buildDuration.inMilliseconds} ms, dessin ${t.rasterDuration.inMilliseconds} ms)');
      }
    }
  }
}
