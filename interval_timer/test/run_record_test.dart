import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/run_record.dart';
import 'package:interval_timer/workout/workout_engine.dart';
import 'package:interval_timer/workout/workout_plan.dart';

const distanceProgram = WorkoutProgram(
  name: 'd',
  prepSec: 10,
  steps: [
    PlannedStep(phase: Phase.work, durationSec: 0, distanceM: 400),
    PlannedStep(phase: Phase.rest, durationSec: 60),
    PlannedStep(phase: Phase.work, durationSec: 0, distanceM: 200),
  ],
);

/// Runs at 4 m/s from the end of prep until [untilMs].
WorkoutEngine runTo(int untilMs) {
  final e = WorkoutEngine(distanceProgram)..releaseGate();
  for (var t = 0; t <= untilMs; t += 50) {
    e.advance(t, distanceAt(t), speedMps: 4);
  }
  return e;
}

double distanceAt(int t) => t <= 10000 ? 0 : (t - 10000) * 4 / 1000;

void main() {
  test('every step after prep gets a result', () {
    final e = runTo(221000);
    expect(e.finished, isTrue);
    final splits = e.splits(elapsedMs: 221000, distanceM: distanceAt(221000));
    expect(splits.map((s) => (s.phase, s.targetM, s.targetSec)), [
      (Phase.work, 400, null),
      (Phase.rest, null, 60),
      (Phase.work, 200, null),
    ]);
    expect(splits[0].durationMs, 100000);
    expect(splits[0].distanceM, 400);
    expect(splits[0].paceSecPerKm, 250);
    expect(splits[1].durationMs, 60000);
    expect(splits[1].distanceM, 240);
    expect(splits[2].durationMs, 50000);
    expect(splits.every((s) => s.completed), isTrue);
  });

  test('stopping adds the step in progress as not completed', () {
    final e = runTo(130000); // 20 s into the rest
    final splits = e.splits(elapsedMs: 130000, distanceM: distanceAt(130000));
    expect(splits, hasLength(2));
    expect(splits.last.phase, Phase.rest);
    expect(splits.last.completed, isFalse);
    expect(splits.last.durationMs, 20000);
  });

  test('no GPS: no distances, and nothing for prep alone', () {
    final e = WorkoutEngine(basicIntervalProgram(WorkoutConfig.defaults));
    for (var t = 0; t <= 5000; t += 50) {
      e.advance(t, 0);
    }
    expect(e.splits(elapsedMs: 5000), isEmpty);
    for (var t = 5000; t <= 40000; t += 50) {
      e.advance(t, 0);
    }
    final splits = e.splits(elapsedMs: 40000);
    expect(splits.first.distanceM, isNull);
    expect(splits.first.paceSecPerKm, isNull);
  });

  test('splits survive a restore', () {
    final e = runTo(130000);
    final r = WorkoutEngine(distanceProgram)..restore(e.toJson());
    expect(
      r.splits(elapsedMs: 130000, distanceM: distanceAt(130000)).length,
      2,
    );
  });

  test('record JSON round trip, and junk is rejected', () {
    final e = runTo(130000);
    final record = RunRecord(
      id: '123',
      startedAtMs: 123,
      name: '400 × 2',
      finished: false,
      durationMs: 130000,
      distanceM: 480,
      splits: e.splits(elapsedMs: 130000, distanceM: distanceAt(130000)),
    );
    final back = RunRecord.fromJson(record.toJson())!;
    expect(back.toJson(), record.toJson());
    expect(back.runs, hasLength(1));
    expect(back.splits.last.completed, isFalse);
    expect(RunRecord.fromJson({'id': 1}), isNull);
    expect(RunRecord.fromJson('x'), isNull);
  });

  test('track distance is stored with the workout and the program', () {
    final w = CustomWorkout.starter(name: 'x').copyWith(trackDistance: true);
    final back = CustomWorkout.fromJson(w.toJson())!;
    expect(back.trackDistance, isTrue);
    final p = back.toProgram(metronomeVolume: 60);
    expect(p.usesGps, isTrue);
    expect(p.hasDistance, isFalse);
    expect(WorkoutProgram.fromJson(p.toJson())!.trackDistance, isTrue);
    expect(p.withoutTracking().usesGps, isFalse);
  });

  test('formatRunDate', () {
    final ms = DateTime(2026, 12, 6, 20, 1).millisecondsSinceEpoch;
    expect(formatRunDate(ms), '12/6 週日 20:01');
    expect(formatRunDateFull(ms), '2026/12/6 下午8:01');
    expect(
      formatRunDateFull(DateTime(2026, 1, 2, 0, 5).millisecondsSinceEpoch),
      '2026/1/2 上午12:05',
    );
    expect(
      formatRunDateFull(DateTime(2026, 1, 2, 12, 30).millisecondsSinceEpoch),
      '2026/1/2 下午12:30',
    );
  });
}
