import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/workout_engine.dart';
import 'package:interval_timer/workout/workout_plan.dart';

const leadIn = 650;

/// Runs [engine] over [times] (elapsed ms) with no distance and returns
/// every cue it emitted.
List<Cue> runCues(WorkoutEngine engine, Iterable<int> times) => [
  for (final t in times) ...engine.advance(t, 0),
];

Iterable<int> ticks(int endMs, {int step = 50}) sync* {
  for (var t = 0; t <= endMs; t += step) {
    yield t;
  }
}

/// Irregular spacing, including long freezes.
Iterable<int> jumpy(int endMs) sync* {
  const steps = [37, 50, 1700, 13, 260, 4999, 50, 50, 999];
  var t = 0;
  var i = 0;
  while (t <= endMs) {
    yield t;
    t += steps[i++ % steps.length];
  }
  yield endMs + 1;
}

final timedPrograms = <String, WorkoutProgram>{
  'basic defaults': basicIntervalProgram(WorkoutConfig.defaults),
  'no prep, no rest': basicIntervalProgram(
    const WorkoutConfig(prepSec: 0, workSec: 20, restSec: 0, sets: 3),
  ),
  'metronome run and rest': basicIntervalProgram(
    const WorkoutConfig(
      prepSec: 5,
      workSec: 15,
      restSec: 10,
      sets: 2,
      metronomeOn: true,
      bpm: 170,
      restMetronomeOn: true,
      restBpm: 150,
    ),
  ),
  'starter workout': CustomWorkout.starter(
    name: 'x',
  ).toProgram(metronomeVolume: 60),
  'very short steps': const WorkoutProgram(
    name: 'short',
    prepSec: 2,
    steps: [
      PlannedStep(phase: Phase.work, durationSec: 1, bpm: 200),
      PlannedStep(phase: Phase.rest, durationSec: 2),
      PlannedStep(phase: Phase.cooldown, durationSec: 5, bpm: 120),
    ],
  ),
};

void main() {
  group('timed workouts match the static plan exactly', () {
    for (final entry in timedPrograms.entries) {
      test(entry.key, () {
        final program = entry.value;
        final plan = WorkoutPlan(program);
        final engine = WorkoutEngine(program, leadInMs: leadIn);
        final windows = plan.metronomeWindows(leadInMs: leadIn);
        expect(engine.hasDistance, isFalse);
        expect(engine.gateMs, isNull);

        final cues = <Cue>[];
        for (final t in ticks(plan.totalMs + 200)) {
          cues.addAll(engine.advance(t, 0));

          final a = engine.snapshot(t);
          final b = plan.snapshotAt(t);
          final where = '${entry.key} @ $t';
          expect(a.status, b.status, reason: where);
          expect(a.phase, b.phase, reason: where);
          expect(a.label, b.label, reason: where);
          expect(a.bpm, b.bpm, reason: where);
          expect(a.segmentRemainingMs, b.segmentRemainingMs, reason: where);
          expect(a.segmentDurationMs, b.segmentDurationMs, reason: where);
          expect(a.totalRemainingMs, b.totalRemainingMs, reason: where);
          expect(a.totalMs, b.totalMs, reason: where);
          expect(a.nextPhase, b.nextPhase, reason: where);
          expect(a.nextDurationMs, b.nextDurationMs, reason: where);

          final m = engine.metronomeAt(t);
          final w = windows
              .where((w) => t >= w.startMs && t < w.endMs)
              .firstOrNull;
          expect(m?.bpm, w?.bpm, reason: where);
          if (m != null) expect(m.phaseMs, t - w!.startMs, reason: where);
        }
        expect(cues, plan.cues);
        expect(engine.finished, isTrue);
      });

      test('${entry.key}: same cues with irregular ticks', () {
        final program = entry.value;
        final plan = WorkoutPlan(program);
        final engine = WorkoutEngine(program, leadInMs: leadIn);
        expect(runCues(engine, jumpy(plan.totalMs)), plan.cues);
      });
    }
  });

  test('pausing and resuming at the same instant never repeats a cue', () {
    final program = basicIntervalProgram(WorkoutConfig.defaults);
    final engine = WorkoutEngine(program);
    // Paused exactly on a boundary: the same elapsed time is seen again.
    final times = [0, 5000, 10000, 10000, 10000, 12000, 100000, 100000];
    final cues = runCues(engine, times);
    expect(cues.map((c) => c.atMs).toSet().length, cues.length);
  });

  test('restore continues without replaying cues', () {
    final program = basicIntervalProgram(WorkoutConfig.defaults);
    final plan = WorkoutPlan(program);
    final first = WorkoutEngine(program);
    final before = runCues(first, ticks(95000));
    final saved = first.toJson();

    final second = WorkoutEngine(program)..restore(saved);
    final after = runCues(second, ticks(plan.totalMs + 100).skip(1901));
    expect([...before, ...after], plan.cues);
  });

  group('distance steps', () {
    WorkoutProgram program(DistanceCue cue) => WorkoutProgram(
      name: 'd',
      prepSec: 10,
      distanceCue: cue,
      steps: const [
        PlannedStep(
          phase: Phase.work,
          durationSec: 0,
          distanceM: 400,
          bpm: 170,
        ),
        PlannedStep(phase: Phase.rest, durationSec: 60),
        PlannedStep(phase: Phase.work, durationSec: 0, distanceM: 200),
      ],
    );

    /// Runner at 4 m/s from the end of prep; returns cues emitted.
    List<Cue> run(WorkoutEngine e, {required int untilMs}) {
      final out = <Cue>[];
      for (var t = 0; t <= untilMs; t += 50) {
        final d = t <= 10000 ? 0.0 : (t - 10000) * 4 / 1000;
        out.addAll(e.advance(t, d, speedMps: t <= 10000 ? 0 : 4));
      }
      return out;
    }

    test('holds before the first distance step until released', () {
      final e = WorkoutEngine(program(DistanceCue.meters));
      expect(e.gateMs, 7000);
      final cues = <Cue>[];
      for (var t = 0; t <= 20000; t += 50) {
        cues.addAll(e.advance(t, 0));
      }
      // Nothing from the countdown on.
      expect(cues, isEmpty);
      expect(e.isHeldAt(7000), isTrue);
      expect(e.snapshot(7000).status, RunStatus.waitingGps);
      expect(e.snapshot(7000, paused: true).status, RunStatus.paused);

      e.releaseGate();
      expect(e.isHeldAt(7000), isFalse);
      final after = e.advance(10000, 0);
      expect(after.map((c) => c.atMs), [7000, 8000, 9000, 10000]);
      expect(after.last.type, CueType.work);
    });

    test('ends after the distance and counts down at 30/20/10 m', () {
      final e = WorkoutEngine(program(DistanceCue.meters))..releaseGate();
      final cues = run(e, untilMs: 10000 + 100000 + 60000 + 50000 + 1000);
      final ticks = cues.where((c) => c.type == CueType.tick).toList();
      final starts = cues.where((c) => c.type != CueType.tick).toList();

      // 400 m at 4 m/s: the rest starts 100 s after the run.
      expect(starts.map((c) => (c.atMs, c.type)), [
        (10000, CueType.work),
        (110000, CueType.rest),
        (170000, CueType.work),
        (220000, CueType.finish),
      ]);
      // Prep countdown, 3 metre beeps, rest countdown, 3 metre beeps.
      expect(ticks.map((c) => c.atMs), [
        7000,
        8000,
        9000,
        102500,
        105000,
        107500,
        167000,
        168000,
        169000,
        212500,
        215000,
        217500,
      ]);
    });

    test('seconds mode beeps at the predicted last 3 seconds', () {
      final e = WorkoutEngine(program(DistanceCue.seconds))..releaseGate();
      final cues = run(e, untilMs: 111000);
      final runTicks = cues
          .where((c) => c.type == CueType.tick && c.atMs > 10000)
          .map((c) => c.atMs)
          .toList();
      expect(runTicks, [107000, 108000, 109000]);
    });

    test('snapshot shows metres left and pace', () {
      final e = WorkoutEngine(program(DistanceCue.meters))..releaseGate();
      run(e, untilMs: 35000); // 100 m into the first run
      final s = e.snapshot(35000, distanceM: 100, speedMps: 4);
      expect(s.inDistanceStep, isTrue);
      expect(s.segmentRemainingM, 300);
      expect(s.segmentDistanceM, 400);
      expect(s.segmentProgress, closeTo(0.25, 1e-9));
      expect(s.segmentElapsedMs, 25000);
      expect(s.paceSecPerKm, 250);
      expect(s.hasDistance, isTrue);
      expect(s.nextPhase, Phase.rest);
      expect(s.nextDurationMs, 60000);

      final json = WorkoutSnapshot.fromJson(s.toJson())!;
      expect(json.segmentRemainingM, 300);
      expect(json.paceSecPerKm, 250);
    });

    test('metronome plays through a distance step until it ends', () {
      final e = WorkoutEngine(program(DistanceCue.meters), leadInMs: leadIn)
        ..releaseGate();
      run(e, untilMs: 50000);
      final m = e.metronomeAt(50000);
      expect(m?.bpm, 170);
      run(e, untilMs: 111000);
      expect(e.metronomeAt(111000), isNull); // rest has no tempo
    });

    test('restore keeps the distance step origin', () {
      final e = WorkoutEngine(program(DistanceCue.meters))..releaseGate();
      run(e, untilMs: 60000);
      final r = WorkoutEngine(program(DistanceCue.meters))..restore(e.toJson());
      expect(r.index, e.index);
      expect(r.isHeldAt(60000), isFalse);
      final s = r.snapshot(60000, distanceM: 200);
      expect(s.segmentRemainingM, 200);
    });
  });
}
