import 'dart:convert';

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

Future<void> pump(
  WidgetTester tester,
  WorkoutSnapshot s, {
  bool showTimedStepPace = timedStepPaceEnabled,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final controller = WorkoutController()..debugSnapshot = s;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: RunScreen(
        controller: controller,
        showTimedStepPace: showTimedStepPace,
      ),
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

  group('pace of the last run step', () {
    // Timed, like the basic interval with distance recording on.
    const timed = WorkoutProgram(
      name: 't',
      prepSec: 10,
      steps: [
        PlannedStep(phase: Phase.work, durationSec: 60),
        PlannedStep(phase: Phase.rest, durationSec: 60),
        PlannedStep(phase: Phase.work, durationSec: 60),
      ],
    );

    /// Runs at 4 m/s through the first run step, then stands still.
    WorkoutEngine runTo(int endMs) {
      final e = WorkoutEngine(timed);
      for (var t = 0; t <= endMs; t += 50) {
        final m = (t.clamp(10000, 70000) - 10000) * 4 / 1000;
        e.advance(t, m, speedMps: t <= 70000 ? 4 : 0);
      }
      return e;
    }

    testWidgets('resting shows the distance and pace of the run before', (
      tester,
    ) async {
      final s = runTo(
        100000,
      ).snapshot(100000, distanceM: 240, gps: GpsStatus.ok);
      expect(s.phase, Phase.rest);
      expect(s.lastRun?.durationMs, 60000);
      expect(s.lastRun?.distanceM, 240);
      await pump(tester, s);
      expect(
        tester.widget<Text>(find.byKey(const Key('lastRun'))).data,
        '上一段跑步  240 m・配速 4\'10"',
      );
      expect(notificationText(s), '剩 0:30・上一段 240 m・配速 4\'10"');
    });

    testWidgets('pausing during the rest keeps it on screen', (tester) async {
      final s = runTo(
        100000,
      ).snapshot(100000, distanceM: 240, paused: true, gps: GpsStatus.ok);
      await pump(tester, s);
      expect(find.byKey(const Key('lastRun')), findsOneWidget);
      expect(notificationText(s), startsWith('已暫停'));
    });

    testWidgets('nothing without GPS', (tester) async {
      final s = runTo(100000).snapshot(100000);
      expect(s.lastRun, isNull);
      await pump(tester, s);
      expect(find.byKey(const Key('lastRun')), findsNothing);
      expect(notificationText(s), '剩 0:30・全程剩 1:30');
    });

    testWidgets('nothing while running', (tester) async {
      final s = runTo(
        40000,
      ).snapshot(40000, distanceM: 120, speedMps: 4, gps: GpsStatus.ok);
      expect(s.phase, Phase.work);
      await pump(tester, s);
      expect(find.byKey(const Key('lastRun')), findsNothing);
    });

    testWidgets('live pace in a timed run step is off unless switched on', (
      tester,
    ) async {
      final s = runTo(
        40000,
      ).snapshot(40000, distanceM: 120, speedMps: 4, gps: GpsStatus.ok);
      expect(s.segmentCoveredM, 120);
      await pump(tester, s);
      expect(find.byKey(const Key('distanceDetail')), findsNothing);

      await pump(tester, s, showTimedStepPace: true);
      expect(
        tester.widget<Text>(find.byKey(const Key('distanceDetail'))).data,
        '120 m   配速 4\'10"',
      );
    });

    test(
      'a skipped run step still counts, a run of a few metres has no pace',
      () {
        final e = runTo(20000);
        final s = e.snapshot(20000, distanceM: 40, gps: GpsStatus.ok);
        e.skipStep(20000, 40);
        final r = e.snapshot(20500, distanceM: 40, gps: GpsStatus.ok);
        expect(s.lastRun, isNull);
        expect(r.lastRun?.distanceM, 40);
        expect(r.lastRun?.completed, isFalse);
        expect(lastRunText(r), '40 m・配速 4\'10"');

        final still = WorkoutEngine(timed);
        for (var t = 0; t <= 75000; t += 50) {
          still.advance(t, 5);
        }
        expect(
          lastRunText(still.snapshot(75000, distanceM: 5, gps: GpsStatus.ok)),
          '0 m・配速 --',
        );
      },
    );

    test('survives the trip from the service to the screen', () {
      final s = runTo(
        100000,
      ).snapshot(100000, distanceM: 240, gps: GpsStatus.ok);
      final back = WorkoutSnapshot.fromJson(
        jsonDecode(jsonEncode(s.toJson())),
      )!;
      expect(back.lastRun?.distanceM, 240);
      expect(back.lastRun?.durationMs, 60000);
      expect(back.segmentCoveredM, s.segmentCoveredM);
      expect(lastRunText(back), lastRunText(s));
    });
  });
}
