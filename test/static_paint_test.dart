import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zelvora_tv/core/widgets/visuals.dart';

/// Temps moyen pour dessiner [paint] dans une image de taille [s] (en ms).
Future<double> _cost(void Function(Canvas) paint, Size s) async {
  final sw = Stopwatch()..start();
  for (var i = 0; i < 10; i++) {
    final r = ui.PictureRecorder();
    paint(Canvas(r));
    final img = await r.endRecording().toImage(s.width.toInt(), s.height.toInt());
    img.dispose();
  }
  return sw.elapsedMicroseconds / 10000;
}

void main() {
  test('décor des bannières : redessiner l’image prête coûte bien moins que redessiner les flous', () async {
    const size = Size(1650, 230);
    const painter = SunsetPainter();
    final r = ui.PictureRecorder();
    painter.paint(Canvas(r), size);
    final ready = await r.endRecording().toImage(1650, 230);
    final full = await _cost((c) => painter.paint(c, size), size);
    final cached = await _cost((c) => c.drawImage(ready, Offset.zero, Paint()), size);
    // ignore: avoid_print
    print('Par image de la vidéo : décor redessiné ${full.toStringAsFixed(1)} ms, image prête ${cached.toStringAsFixed(1)} ms');
    expect(cached, lessThan(full / 2));
  });

  testWidgets('même rendu, dessiné une seule fois', (tester) async {
    var paints = 0;
    final painter = _Counting(() => paints++);
    await tester.pumpWidget(Center(child: SizedBox(width: 300, height: 100, child: StaticPaint(painter: painter))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(find.byType(RawImage), findsOneWidget);
    final before = paints;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(paints, before);
  });
}

class _Counting extends CustomPainter {
  _Counting(this.onPaint);
  final VoidCallback onPaint;
  @override
  void paint(Canvas canvas, Size size) {
    onPaint();
    canvas.drawCircle(size.center(Offset.zero), 20, Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
  }

  @override
  bool shouldRepaint(_Counting old) => false;
}
