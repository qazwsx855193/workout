import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/workout_plan.dart';

StepBlock step(Phase p, int sec, {int? bpm}) =>
    StepBlock.create(p, sec, bpm: bpm);

List<String> describe(List<PlannedStep> steps) => [
  for (final s in steps)
    '${s.phase.name} ${s.durationSec}${s.bpm != null ? ' @${s.bpm}' : ''}'
        '${s.label.isNotEmpty ? ' [${s.label}]' : ''}',
];

void main() {
  group('flattenBlocks', () {
    test('warm-up, nested repeats with round/set labels, cool-down', () {
      final blocks = <Block>[
        step(Phase.warmup, 600, bpm: 160),
        RepeatBlock.create(
          count: 2,
          children: [
            RepeatBlock.create(
              count: 2,
              children: [step(Phase.work, 90, bpm: 180), step(Phase.rest, 60)],
            ),
            step(Phase.rest, 180),
          ],
        ),
        step(Phase.cooldown, 300),
      ];
      expect(describe(flattenBlocks(blocks)), [
        'warmup 600 @160',
        'work 90 @180 [第 1 / 2 輪・第 1 / 2 組]',
        'rest 60 [第 1 / 2 輪・第 1 / 2 組]',
        'work 90 @180 [第 1 / 2 輪・第 2 / 2 組]',
        'rest 60 [第 1 / 2 輪・第 2 / 2 組]',
        'rest 180 [第 1 / 2 輪]',
        'work 90 @180 [第 2 / 2 輪・第 1 / 2 組]',
        'rest 60 [第 2 / 2 輪・第 1 / 2 組]',
        'work 90 @180 [第 2 / 2 輪・第 2 / 2 組]',
        // the cool-down still follows, so nothing is skipped
        'rest 60 [第 2 / 2 輪・第 2 / 2 組]',
        'rest 180 [第 2 / 2 輪]',
        'cooldown 300',
      ]);
    });

    test('keeps the rest between a repeat and the run that follows', () {
      RepeatBlock sets(int sec) => RepeatBlock.create(
        count: 3,
        children: [step(Phase.work, sec), step(Phase.rest, 120)],
      );
      final steps = flattenBlocks([
        step(Phase.warmup, 60),
        sets(60),
        sets(45),
        sets(30),
      ]);
      for (var i = 1; i < steps.length; i++) {
        expect(
          steps[i].phase == Phase.work && steps[i - 1].phase == Phase.work,
          isFalse,
          reason: 'step $i',
        );
      }
      expect(steps, hasLength(18));
      expect(steps.last.phase, Phase.work);
      expect(steps.fold(0, (t, s) => t + s.durationSec), 23 * 60 + 45);
    });

    test('keeps the rest between rounds without a round break', () {
      final steps = flattenBlocks([
        RepeatBlock.create(
          count: 2,
          children: [
            RepeatBlock.create(
              count: 2,
              children: [step(Phase.work, 30), step(Phase.rest, 20)],
            ),
          ],
        ),
      ]);
      expect(steps.map((s) => s.phase), [
        for (var i = 0; i < 3; i++) ...[Phase.work, Phase.rest],
        Phase.work,
      ]);
    });

    test('rests at the very end are all dropped, nested ones too', () {
      final steps = flattenBlocks([
        RepeatBlock.create(
          count: 2,
          children: [
            RepeatBlock.create(
              count: 2,
              children: [step(Phase.work, 30), step(Phase.rest, 20)],
            ),
            step(Phase.rest, 180),
          ],
        ),
        // An empty repeat adds nothing to do.
        RepeatBlock.create(count: 2),
      ]);
      expect(steps.map((s) => s.durationSec), [
        ...[30, 20, 30, 20, 180],
        ...[30, 20, 30],
      ]);
    });

    test('skipLastRest off keeps the final rest', () {
      final blocks = <Block>[
        RepeatBlock.create(
          count: 2,
          skipLastRest: false,
          children: [step(Phase.work, 30), step(Phase.rest, 30)],
        ),
      ];
      expect(flattenBlocks(blocks).last.phase, Phase.rest);
      expect(flattenBlocks(blocks).length, 4);
    });

    test('only rest steps are trimmed, not cool-down', () {
      final blocks = <Block>[
        RepeatBlock.create(
          count: 2,
          children: [step(Phase.work, 30), step(Phase.cooldown, 30)],
        ),
      ];
      expect(flattenBlocks(blocks).last.phase, Phase.cooldown);
    });

    test('labels use only the two innermost levels', () {
      final blocks = <Block>[
        RepeatBlock.create(
          count: 2,
          children: [
            RepeatBlock.create(
              count: 3,
              children: [
                RepeatBlock.create(count: 4, children: [step(Phase.work, 5)]),
              ],
            ),
          ],
        ),
      ];
      final steps = flattenBlocks(blocks);
      expect(steps.length, 24);
      expect(steps.last.label, '第 3 / 3 輪・第 4 / 4 組');
    });

    test('rejects workouts beyond the step limit', () {
      final huge = <Block>[
        RepeatBlock.create(
          count: 99,
          children: [
            RepeatBlock.create(count: 99, children: [step(Phase.work, 5)]),
          ],
        ),
      ];
      expect(isWithinStepLimit(huge), isFalse);
      expect(() => flattenBlocks(huge), throwsStateError);
    });
  });

  group('basic interval as blocks', () {
    test('matches the original sets × (run, rest) layout', () {
      const c = WorkoutConfig(
        prepSec: 10,
        workSec: 30,
        restSec: 20,
        sets: 3,
        metronomeOn: true,
        bpm: 175,
      );
      final prog = basicIntervalProgram(c);
      expect(prog.name, basicIntervalName);
      expect(prog.totalSec, c.totalSec);
      expect(describe(prog.steps), [
        'work 30 @175 [第 1 / 3 組]',
        'rest 20 [第 1 / 3 組]',
        'work 30 @175 [第 2 / 3 組]',
        'rest 20 [第 2 / 3 組]',
        'work 30 @175 [第 3 / 3 組]',
      ]);
    });
  });

  group('CustomWorkout', () {
    test('starter workout runs and has a sensible total', () {
      final w = CustomWorkout.starter(name: '測試');
      expect(w.canRun, isTrue);
      // 10 prep + 600 warm-up + 4×90 + 4×60 + 300 cool-down
      expect(w.totalSec, 10 + 600 + 360 + 240 + 300);
      expect(w.stepCount, 1 + 8 + 1);
    });

    test('json round trip preserves structure and ids', () {
      final w = CustomWorkout.starter(name: '週二');
      final r = CustomWorkout.fromJson(w.toJson())!;
      expect(r.toJson(), w.toJson());
    });

    test('fromJson drops invalid blocks and over-deep repeats', () {
      Map<String, Object?> rep(List<Object?> c) => {
        't': 'repeat',
        'n': 2,
        'c': c,
      };
      final r = CustomWorkout.fromJson({
        'name': '   ',
        'prepSec': 7,
        'blocks': [
          {'t': 'step', 'p': 'prep', 's': 10},
          {'t': 'step', 'p': 'work', 's': 2, 'b': 10},
          {'t': 'bogus'},
          rep([
            rep([
              rep([
                rep([
                  {'t': 'step', 'p': 'work', 's': 30},
                ]),
              ]),
            ]),
          ]),
        ],
      })!;
      expect(r.name, '課表');
      expect(r.prepSec, 5);
      expect(r.blocks.length, 2);
      final s = r.blocks.first as StepBlock;
      expect(s.sec, Limits.minStepSec);
      expect(s.bpm, Limits.minBpm);
      expect(repeatDepth(r.blocks), maxRepeatDepth);
    });

    test('empty workout cannot run', () {
      final w = CustomWorkout.starter(name: 'x').copyWith(blocks: []);
      expect(w.canRun, isFalse);
    });
  });

  group('PyramidSpec', () {
    test('climbs to the peak and back, no trailing rest', () {
      const spec = PyramidSpec(
        startSec: 60,
        peakSec: 180,
        stepSec: 60,
        restSec: 60,
        bpm: 170,
      );
      expect(spec.runDurations, [60, 120, 180, 120, 60]);
      final steps = spec.build();
      expect(steps.map((s) => '${s.phase.name} ${s.sec}').toList(), [
        'work 60',
        'rest 60',
        'work 120',
        'rest 60',
        'work 180',
        'rest 60',
        'work 120',
        'rest 60',
        'work 60',
      ]);
      expect(
        steps.where((s) => s.phase == Phase.work).every((s) => s.bpm == 170),
        isTrue,
      );
      expect(spec.totalSec, 540 + 240);
    });

    test('peak off the step grid is still included', () {
      const spec = PyramidSpec(
        startSec: 60,
        peakSec: 150,
        stepSec: 60,
        restSec: 0,
      );
      expect(spec.runDurations, [60, 120, 150, 120, 60]);
      expect(spec.build().every((s) => s.phase == Phase.work), isTrue);
    });

    test('peak below start collapses to a single run', () {
      const spec = PyramidSpec(
        startSec: 120,
        peakSec: 60,
        stepSec: 30,
        restSec: 30,
      );
      expect(spec.runDurations, [120]);
    });

    test('run count is capped', () {
      const spec = PyramidSpec(
        startSec: 5,
        peakSec: 3000,
        stepSec: 5,
        restSec: 5,
      );
      expect(spec.runDurations.length, lessThanOrEqualTo(PyramidSpec.maxRuns));
    });
  });
}
