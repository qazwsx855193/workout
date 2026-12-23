import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/workout_engine.dart';
import 'package:interval_timer/workout/workout_plan.dart';

StepBlock _step(String id, Phase phase, int sec) =>
    StepBlock(id: id, phase: phase, sec: sec);

RepeatBlock _repeat(String id, int count, List<Block> children) =>
    RepeatBlock(id: id, count: count, children: children);

/// Warm-up, 6 × (60 s run, 60 s rest), 6 × (45 s run, 60 s rest), cool-down.
List<Block> _plan({int a = 6, bool withB = true}) => [
  _step('w', Phase.warmup, 300),
  _repeat('A', a, [_step('a1', Phase.work, 60), _step('a2', Phase.rest, 60)]),
  if (withB)
    _repeat('B', 6, [_step('b1', Phase.work, 45), _step('b2', Phase.rest, 60)]),
  _step('c', Phase.cooldown, 300),
];

WorkoutProgram _program(List<Block> blocks, {bool track = false}) =>
    WorkoutProgram(
      name: 't',
      prepSec: 10,
      steps: flattenBlocks(blocks),
      trackDistance: track,
      blocks: blocks,
    );

void main() {
  test('steps carry keys naming their repeats and rounds', () {
    final steps = flattenBlocks(_plan());
    expect(steps.first.key, 'w');
    expect(steps[1].key, 'A#1/a1');
    expect(steps[5].key, 'A#3/a1');
    expect(roundOf('A#3/a1', 'A'), 3);
    expect(roundOf('A#3/a1', 'B'), isNull);
    expect(isStepOf('A#3/a1', 'A'), isTrue);
    expect(isStepOf('A#3/a1', 'a1'), isTrue);
    expect(isStepOf('A#3/a1', 'a2'), isFalse);
  });

  test('turning 6 + 6 sets into 12 sets of the first mid-run', () {
    final steps = flattenBlocks(_plan());
    // Running the third 60 s run.
    final current = steps.indexWhere((s) => s.key == 'A#3/a1');
    final edited = spliceSteps(steps, current, _plan(a: 12, withB: false))!;

    expect(edited.take(current + 1).map((s) => s.key), [
      for (final s in steps.take(current + 1)) s.key,
    ]);
    final rest = edited.skip(current + 1).map((s) => s.key).toList();
    expect(rest.first, 'A#3/a2');
    expect(rest.where((k) => k.endsWith('a1')).length, 9);
    expect(rest.any((k) => k.startsWith('B')), isFalse);
    expect(rest.last, 'c');
    // Labels follow the new count, also for sets already run.
    expect(edited[1].label, '第 1 / 12 組');
    expect(edited[current].label, '第 3 / 12 組');
  });

  test('cutting a repeat down to the set in progress keeps its rest', () {
    final steps = flattenBlocks(_plan());
    final current = steps.indexWhere((s) => s.key == 'A#3/a1');
    final edited = spliceSteps(steps, current, _plan(a: 3))!;
    expect(edited[current + 1].key, 'A#3/a2');
    expect(edited[current + 2].key, 'B#1/b1');
  });

  test('the step in progress takes its edited length', () {
    final steps = flattenBlocks(_plan());
    final current = steps.indexWhere((s) => s.key == 'A#2/a2');
    final blocks = _plan();
    final a = blocks[1] as RepeatBlock;
    blocks[1] = a.copyWith(
      children: [a.children[0], _step('a2', Phase.rest, 90)],
    );
    final edited = spliceSteps(steps, current, blocks)!;
    expect(edited[current].durationSec, 90);
    // Rests already taken keep their length.
    expect(edited[current - 2].durationSec, 60);
  });

  test('during prep the whole edited workout runs', () {
    final steps = flattenBlocks(_plan());
    final edited = spliceSteps(steps, -1, _plan(a: 2))!;
    expect(
      edited.map((s) => s.key),
      flattenBlocks(_plan(a: 2)).map((s) => s.key),
    );
    expect(spliceSteps(steps, -1, const []), isNull);
  });

  test('a deleted step in progress finishes, then the run goes on', () {
    final steps = flattenBlocks(_plan());
    final current = steps.indexWhere((s) => s.key == 'A#6/a1');
    final edited = spliceSteps(steps, current, _plan(withB: false))!;
    expect(edited[current].key, 'A#6/a1');
    expect(edited[current + 1].key, 'A#6/a2');
    expect(edited[current + 2].key, 'c');
  });

  test('the engine carries on from the same moment after an edit', () {
    final program = _program(_plan());
    final engine = WorkoutEngine(program);
    // Prep 10 s, warm-up 300 s, then 1:30 into the first set.
    final at = (10 + 300 + 90) * 1000;
    engine.advance(at, 0);
    final before = engine.snapshot(at);
    expect(before.phase, Phase.rest);
    expect(before.label, '第 1 / 6 組');

    final steps = spliceSteps(
      program.steps,
      program.stepIndexOf(engine.index),
      _plan(a: 12, withB: false),
    )!;
    final next = WorkoutEngine(
      program.withSteps(steps, _plan(a: 12, withB: false)),
    );
    expect(next.restore(engine.toJson()), isTrue);
    final after = next.snapshot(at);
    expect(after.phase, Phase.rest);
    expect(after.label, '第 1 / 12 組');
    expect(after.segmentRemainingMs, before.segmentRemainingMs);
    expect(
      next.splits(elapsedMs: at).length,
      engine.splits(elapsedMs: at).length,
    );
    expect(next.endIfOver(at, 0), isEmpty);
  });

  test('a step shortened below its run time ends now', () {
    final program = _program(_plan());
    final engine = WorkoutEngine(program);
    final at = (10 + 300 + 50) * 1000; // 50 s into the first run
    engine.advance(at, 0);
    final blocks = _plan();
    final a = blocks[1] as RepeatBlock;
    blocks[1] = a.copyWith(
      children: [_step('a1', Phase.work, 30), a.children[1]],
    );
    final steps = spliceSteps(
      program.steps,
      program.stepIndexOf(engine.index),
      blocks,
    )!;
    final next = WorkoutEngine(program.withSteps(steps, blocks));
    expect(next.restore(engine.toJson()), isTrue);
    final cues = next.endIfOver(at, 0);
    expect(cues.map((c) => c.type), [CueType.rest]);
    expect(next.snapshot(at).phase, Phase.rest);
    expect(next.snapshot(at).segmentRemainingMs, 60000);
    // This rest, five more sets of the first repeat, the second, cool-down.
    expect(
      next.snapshot(at).totalRemainingMs,
      (60 + 5 * 90 + 6 * 105 + 300) * 1000,
    );
  });

  test('the saved state can be read back for editing', () {
    final program = _program(_plan());
    final engine = WorkoutEngine(program)..advance((10 + 300 + 70) * 1000, 0);
    final json = {'program': program.toJson(), 'engine': engine.toJson()};
    final live = LiveWorkout.fromState(json)!;
    expect(live.currentKey, 'A#1/a2');
    expect(live.doneKeys, {'w', 'A#1/a1'});
    expect(live.blocks.length, 4);
    expect(live.problemWith(_plan(a: 12)), isNull);
    expect(
      live.problemWith([
        StepBlock(id: 'd', phase: Phase.work, sec: 60, meters: 400),
      ]),
      LiveEditProblem.needsGps,
    );
    expect(
      LiveWorkout.fromState({
        'program': program.withoutTracking().toJson()..remove('blocks'),
      }),
      isNull,
    );
  });

  test('distance steps can be added when the run records GPS', () {
    final program = _program(_plan(), track: true);
    final live = LiveWorkout.fromState({'program': program.toJson()})!;
    expect(live.currentKey, '');
    expect(
      live.problemWith([
        StepBlock(id: 'd', phase: Phase.work, sec: 60, meters: 400),
      ]),
      isNull,
    );
  });
}
