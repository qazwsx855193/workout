import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/protocol.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/ui/palette.dart';
import 'package:interval_timer/ui/run_screen.dart';
import 'package:interval_timer/workout/workout_engine.dart';
import 'package:interval_timer/workout/workout_plan.dart';

const program = WorkoutProgram(
  name: 'd',
  prepSec: 10,
  steps: [
    PlannedStep(phase: Phase.work, durationSec: 0, distanceM: 400),
    PlannedStep(phase: Phase.rest, durationSec: 60),
  ],
);

Future<void> pump(WidgetTester tester, WorkoutSnapshot s) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final controller = WorkoutController()..debugSnapshot = s;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: RunScreen(controller: controller),
    ),
  );
}

void main() {
  testWidgets('waiting for GPS offers to start anyway', (tester) async {
    final e = WorkoutEngine(program)..advance(8000, 0);
    final s = e.snapshot(7000, gps: GpsStatus.searching);
    expect(s.status, RunStatus.waitingGps);
    await pump(tester, s);
    expect(find.text('等待 GPS'), findsOneWidget);
    expect(find.byKey(const Key('waitingGps')), findsOneWidget);
    expect(find.byKey(const Key('skipGpsButton')), findsOneWidget);
    expect(find.text('直接開始'), findsOneWidget);
    expect(find.text('下一段  跑步 400 m'), findsOneWidget);
    expect(notificationTitle(s), '等待 GPS');
    expect(notificationButtons(s).map((b) => b.id), [
      NotificationButtonId.skipGps,
      NotificationButtonId.stop,
    ]);
  });

  testWidgets('distance step shows metres left, time and pace', (tester) async {
    final e = WorkoutEngine(program)..releaseGate();
    for (var t = 0; t <= 35000; t += 50) {
      e.advance(t, t <= 10000 ? 0 : (t - 10000) * 4 / 1000, speedMps: 4);
    }
    final s = e.snapshot(
      35000,
      distanceM: 100,
      speedMps: 4,
      gps: GpsStatus.lost,
    );
    await pump(tester, s);
    expect(
      tester.widget<Text>(find.byKey(const Key('remaining'))).data,
      '300 m',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('distanceDetail'))).data,
      '0:25   配速 4\'10"',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('runTotal'))).data,
      '0:35・100 m',
    );
    expect(find.text('GPS 訊號中斷'), findsOneWidget);
    expect(find.byKey(const Key('pauseButton')), findsOneWidget);
    expect(notificationText(s), '剩 300 m・已跑 100 m');
  });
}
