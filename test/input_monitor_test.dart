import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zelvora_tv/core/app_log.dart';
import 'package:zelvora_tv/core/input_monitor.dart';

void main() {
  testWidgets('clic resté appuyé : noté dans le journal', (tester) async {
    InputMonitor.instance.start();
    await tester.pumpWidget(const MaterialApp(home: SizedBox.expand()));
    final g = await tester.startGesture(const Offset(50, 50));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2200)));
    await g.up();
    expect(AppLog.instance.lines.any((l) => l.contains('relâché après')), isTrue);
  });
}
