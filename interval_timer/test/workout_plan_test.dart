import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/workout_plan.dart';

WorkoutPlan planFor(WorkoutConfig c) => WorkoutPlan(basicIntervalProgram(c));

void main() {
  group('WorkoutConfig', () {
    test('total skips the rest after the last set', () {
      const c = WorkoutConfig(prepSec: 10, workSec: 90, restSec: 60, sets: 8);
      expect(c.totalSec, 10 + 8 * 90 + 7 * 60);
      expect(planFor(c).totalMs, c.totalSec * 1000);
    });

    test('single set has no rest', () {
      const c = WorkoutConfig(prepSec: 5, workSec: 30, restSec: 60, sets: 1);
      expect(c.totalSec, 35);
      expect(planFor(c).totalMs, 35000);
    });

    test('fromJson clamps and tolerates garbage', () {
      expect(WorkoutConfig.fromJson('nope'), WorkoutConfig.defaults);
      final c = WorkoutConfig.fromJson({
        'prepSec': -3,
        'workSec': 1,
        'restSec': 'x',
        'sets': 500,
      });
      expect(c.prepSec, 0);
      expect(c.workSec, WorkoutConfig.minWorkSec);
      expect(c.restSec, WorkoutConfig.defaults.restSec);
      expect(c.sets, WorkoutConfig.maxSets);
    });

    test('json round trip', () {
      const c = WorkoutConfig(prepSec: 10, workSec: 45, restSec: 15, sets: 3);
      expect(WorkoutConfig.fromJson(c.toJson()), c);
    });

    test('durations snap to the 5-second grid', () {
      final c = WorkoutConfig.fromJson({
        'prepSec': 7,
        'workSec': 92,
        'restSec': 3599,
        'sets': 4,
      });
      expect(c.prepSec, 5);
      expect(c.workSec, 90);
      expect(c.restSec, WorkoutConfig.maxPhaseSec);
      expect(c.copyWith(workSec: 2).workSec, WorkoutConfig.minWorkSec);
      expect(c.copyWith(prepSec: 8).prepSec, 10);
    });
  });

  group('basic interval timeline', () {
    test('prep, alternating run/rest with set labels, no trailing rest', () {
      final p = planFor(
        const WorkoutConfig(prepSec: 10, workSec: 30, restSec: 20, sets: 2),
      );
      expect(p.segments.map((s) => s.phase).toList(), [
        Phase.prep,
        Phase.work,
        Phase.rest,
        Phase.work,
      ]);
      expect(p.segments.map((s) => s.label).toList(), [
        '',
        '第 1 / 2 組',
        '第 1 / 2 組',
        '第 2 / 2 組',
      ]);
      expect(p.totalMs, 90000);
    });

    test('zero prep and zero rest are skipped', () {
      final p = planFor(
        const WorkoutConfig(prepSec: 0, workSec: 30, restSec: 0, sets: 3),
      );
      expect(p.segments.map((s) => s.phase).toList(), [
        Phase.work,
        Phase.work,
        Phase.work,
      ]);
    });
  });

  group('cues', () {
    test('3 ticks then a start signal at each boundary, finish at end', () {
      final p = planFor(
        const WorkoutConfig(prepSec: 10, workSec: 30, restSec: 20, sets: 2),
      );
      expect(p.cues, const [
        Cue(7000, CueType.tick),
        Cue(8000, CueType.tick),
        Cue(9000, CueType.tick),
        Cue(10000, CueType.work),
        Cue(37000, CueType.tick),
        Cue(38000, CueType.tick),
        Cue(39000, CueType.tick),
        Cue(40000, CueType.rest),
        Cue(57000, CueType.tick),
        Cue(58000, CueType.tick),
        Cue(59000, CueType.tick),
        Cue(60000, CueType.work),
        Cue(87000, CueType.tick),
        Cue(88000, CueType.tick),
        Cue(89000, CueType.tick),
        Cue(90000, CueType.finish),
      ]);
    });

    test('warm-up and cool-down start with the low tone', () {
      final p = WorkoutPlan(
        const WorkoutProgram(
          name: 't',
          prepSec: 0,
          steps: [
            PlannedStep(phase: Phase.warmup, durationSec: 10),
            PlannedStep(phase: Phase.work, durationSec: 10),
            PlannedStep(phase: Phase.cooldown, durationSec: 10),
          ],
        ),
      );
      final starts = p.cues.where((c) => c.type != CueType.tick).toList();
      expect(starts, const [
        Cue(0, CueType.rest),
        Cue(10000, CueType.work),
        Cue(20000, CueType.rest),
        Cue(30000, CueType.finish),
      ]);
    });

    test('no prep: start signal plays at time zero', () {
      final p = planFor(
        const WorkoutConfig(prepSec: 0, workSec: 10, restSec: 5, sets: 1),
      );
      expect(p.cues.first, const Cue(0, CueType.work));
    });

    test('short segment only gets ticks inside itself', () {
      final p = WorkoutPlan(
        const WorkoutProgram(
          name: 't',
          prepSec: 2,
          steps: [PlannedStep(phase: Phase.work, durationSec: 10)],
        ),
      );
      expect(p.cues.where((c) => c.atMs <= 2000).toList(), const [
        Cue(1000, CueType.tick),
        Cue(2000, CueType.work),
      ]);
    });
  });

  group('metronome', () {
    test('config round trip and clamping', () {
      const c = WorkoutConfig(
        prepSec: 10,
        workSec: 60,
        restSec: 30,
        sets: 2,
        metronomeOn: true,
        bpm: 172,
        metronomeVolume: 40,
      );
      expect(WorkoutConfig.fromJson(c.toJson()), c);
      final wild = WorkoutConfig.fromJson({
        'metronomeOn': 'yes',
        'bpm': 999,
        'metronomeVolume': -5,
      });
      expect(wild.metronomeOn, isFalse);
      expect(wild.bpm, WorkoutConfig.maxBpm);
      expect(wild.metronomeVolume, 0);
    });

    test('older saved configs get metronome defaults', () {
      final c = WorkoutConfig.fromJson({
        'prepSec': 10,
        'workSec': 90,
        'restSec': 60,
        'sets': 8,
      });
      expect(c.metronomeOn, isFalse);
      expect(c.bpm, 170);
      expect(c.metronomeVolume, 60);
    });

    test('off means no windows', () {
      expect(
        planFor(WorkoutConfig.defaults).metronomeWindows(leadInMs: 650),
        isEmpty,
      );
    });

    test('basic: run phases only, after lead-in, through countdown', () {
      // 120 bpm = 500 ms per beat; a 650 ms lead-in rounds up to 2 beats.
      final p = planFor(
        const WorkoutConfig(
          prepSec: 10,
          workSec: 30,
          restSec: 20,
          sets: 2,
          metronomeOn: true,
          bpm: 120,
        ),
      );
      expect(p.metronomeWindows(leadInMs: 650), const [
        MetronomeWindow(11000, 40000, 120),
        MetronomeWindow(61000, 90000, 120),
      ]);
      expect(p.bpms, {120});
    });

    test('per-step tempos', () {
      final p = WorkoutPlan(
        const WorkoutProgram(
          name: 't',
          prepSec: 0,
          steps: [
            PlannedStep(phase: Phase.warmup, durationSec: 20, bpm: 60),
            PlannedStep(phase: Phase.work, durationSec: 20, bpm: 120),
            PlannedStep(phase: Phase.rest, durationSec: 20),
          ],
        ),
      );
      expect(p.metronomeWindows(leadInMs: 650), const [
        MetronomeWindow(1000, 20000, 60),
        MetronomeWindow(21000, 40000, 120),
      ]);
      expect(p.bpms, {60, 120});
    });

    test('step shorter than the lead-in gets no window', () {
      final p = WorkoutPlan(
        const WorkoutProgram(
          name: 't',
          prepSec: 0,
          steps: [PlannedStep(phase: Phase.work, durationSec: 5, bpm: 60)],
        ),
      );
      expect(p.metronomeWindows(leadInMs: 650), const [
        MetronomeWindow(1000, 5000, 60),
      ]);
      expect(p.metronomeWindows(leadInMs: 5000), isEmpty);
    });
  });

  group('snapshotAt', () {
    final p = planFor(
      const WorkoutConfig(prepSec: 10, workSec: 30, restSec: 20, sets: 2),
    );

    test('start is prep', () {
      final s = p.snapshotAt(0);
      expect(s.phase, Phase.prep);
      expect(s.label, '');
      expect(s.segmentRemainingSec, 10);
      expect(s.nextPhase, Phase.work);
      expect(s.nextDurationMs, 30000);
      expect(s.status, RunStatus.running);
    });

    test('display shows 3 exactly when the first tick fires', () {
      expect(p.snapshotAt(6999).segmentRemainingSec, 4);
      expect(p.snapshotAt(7000).segmentRemainingSec, 3);
      expect(p.snapshotAt(9999).segmentRemainingSec, 1);
    });

    test('boundary belongs to the next segment', () {
      final s = p.snapshotAt(10000);
      expect(s.phase, Phase.work);
      expect(s.label, '第 1 / 2 組');
      expect(s.segmentRemainingSec, 30);
    });

    test('rest belongs to the set it follows', () {
      final s = p.snapshotAt(45000);
      expect(s.phase, Phase.rest);
      expect(s.label, '第 1 / 2 組');
    });

    test('last segment has no next phase', () {
      final s = p.snapshotAt(70000);
      expect(s.phase, Phase.work);
      expect(s.label, '第 2 / 2 組');
      expect(s.nextPhase, isNull);
      expect(s.totalRemainingSec, 20);
    });

    test('finished at and past the end', () {
      expect(p.snapshotAt(90000).status, RunStatus.finished);
      final s = p.snapshotAt(999999);
      expect(s.status, RunStatus.finished);
      expect(s.totalRemainingMs, 0);
    });

    test('paused flag', () {
      expect(p.snapshotAt(5000, paused: true).status, RunStatus.paused);
    });

    test('json round trip', () {
      final s = p.snapshotAt(45000);
      final r = WorkoutSnapshot.fromJson(s.toJson())!;
      expect(r.toJson(), s.toJson());
      expect(WorkoutSnapshot.fromJson({'bad': 1}), isNull);
    });
  });

  group('WorkoutProgram json', () {
    test('round trip', () {
      final prog = basicIntervalProgram(
        const WorkoutConfig(
          prepSec: 10,
          workSec: 30,
          restSec: 20,
          sets: 2,
          metronomeOn: true,
        ),
      );
      final r = WorkoutProgram.fromJson(prog.toJson())!;
      expect(r.toJson(), prog.toJson());
    });

    test('rejects garbage, drops bad steps, caps step count', () {
      expect(WorkoutProgram.fromJson('x'), isNull);
      expect(WorkoutProgram.fromJson({'steps': []}), isNull);
      final r = WorkoutProgram.fromJson({
        'prepSec': 99999,
        'steps': [
          {'p': 'prep', 's': 10},
          {'p': 'nope', 's': 10},
          {'p': 'work', 's': 30, 'b': 1000},
          for (var i = 0; i < 2000; i++) {'p': 'rest', 's': 5},
        ],
      })!;
      expect(r.prepSec, Limits.maxPrepSec);
      expect(r.steps.first.phase, Phase.work);
      expect(r.steps.first.bpm, Limits.maxBpm);
      expect(r.steps.length, lessThanOrEqualTo(Limits.maxSteps));
    });
  });

  group('WorkoutClock', () {
    test('pauses, resumes and restores without drift', () {
      var now = DateTime(2026, 1, 1, 8);
      final clock = WorkoutClock(now: () => now);
      clock.start();
      now = now.add(const Duration(seconds: 5));
      expect(clock.elapsedMs, 5000);
      clock.pause();
      now = now.add(const Duration(minutes: 3));
      expect(clock.elapsedMs, 5000);
      clock.start();
      now = now.add(const Duration(seconds: 2));
      expect(clock.elapsedMs, 7000);

      final restored = WorkoutClock(now: () => now)..restore(clock.toJson());
      now = now.add(const Duration(seconds: 1));
      expect(restored.elapsedMs, 8000);
      expect(restored.isRunning, isTrue);
    });
  });

  test('formatDuration', () {
    expect(formatDuration(0), '0:00');
    expect(formatDuration(90), '1:30');
    expect(formatDuration(3599), '59:59');
    expect(formatDuration(3600), '1:00:00');
    expect(formatDuration(3725), '1:02:05');
  });
}
