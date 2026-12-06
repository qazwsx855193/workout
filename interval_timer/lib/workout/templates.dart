/// Built-in workouts to start from. Each opens as an unsaved copy; the time
/// kept on distance steps is what switching them back to time gives.
library;

import 'blocks.dart';
import 'workout_plan.dart';

class WorkoutTemplate {
  const WorkoutTemplate({
    required this.name,
    required this.summary,
    required this.build,
  });

  final String name;

  /// One line describing the structure.
  final String summary;

  /// A fresh copy with new ids, so edits never touch the template.
  final CustomWorkout Function() build;
}

StepBlock _warmup() =>
    StepBlock.create(Phase.warmup, 10 * 60, bpm: defaultWarmupBpm);

StepBlock _cooldown() => StepBlock.create(Phase.cooldown, 5 * 60);

StepBlock _run(int metres) =>
    StepBlock.create(Phase.work, 90, meters: metres, bpm: Limits.defaultBpm);

StepBlock _rest(int sec) => StepBlock.create(Phase.rest, sec);

CustomWorkout _workout(
  String name,
  List<Block> blocks, {
  bool trackDistance = false,
}) => CustomWorkout(
  id: newBlockId(),
  name: name,
  prepSec: 10,
  blocks: blocks,
  // Time-only templates are for outdoor runs too: record the distance.
  trackDistance: trackDistance,
);

CustomWorkout _repeats(String name, int metres, int count, int restSec) =>
    _workout(name, [
      _warmup(),
      RepeatBlock.create(
        count: count,
        children: [_run(metres), _rest(restSec)],
      ),
      _cooldown(),
    ]);

const _pyramid = [200, 400, 600, 800, 600, 400, 200];

final workoutTemplates = <WorkoutTemplate>[
  WorkoutTemplate(
    name: '400 m × 8',
    summary: '熱身・400 m × 8・休息 1:30・緩和',
    build: () => _repeats('400 m × 8', 400, 8, 90),
  ),
  WorkoutTemplate(
    name: '800 m × 5',
    summary: '熱身・800 m × 5・休息 2:00・緩和',
    build: () => _repeats('800 m × 5', 800, 5, 120),
  ),
  WorkoutTemplate(
    name: '1 km × 5',
    summary: '熱身・1 km × 5・休息 2:00・緩和',
    build: () => _repeats('1 km × 5', 1000, 5, 120),
  ),
  WorkoutTemplate(
    name: '距離金字塔',
    summary: '200→400→600→800→600→400→200 m・休息 1:00',
    build: () => _workout('距離金字塔', [
      _warmup(),
      for (var i = 0; i < _pyramid.length; i++) ...[
        _run(_pyramid[i]),
        if (i < _pyramid.length - 1) _rest(60),
      ],
      _cooldown(),
    ]),
  ),
  WorkoutTemplate(
    name: '1 分快 1 分慢 × 10',
    summary: '熱身・快 1:00／慢 1:00 × 10・緩和',
    build: () => _workout('1 分快 1 分慢 × 10', [
      _warmup(),
      RepeatBlock.create(
        count: 10,
        children: [
          StepBlock.create(Phase.work, 60, bpm: Limits.defaultBpm),
          _rest(60),
        ],
      ),
      _cooldown(),
    ], trackDistance: true),
  ),
  WorkoutTemplate(
    name: '節奏跑',
    summary: '熱身 2 km・節奏 20:00・緩和 1 km',
    build: () => _workout('節奏跑', [
      StepBlock.create(
        Phase.warmup,
        10 * 60,
        meters: 2000,
        bpm: defaultWarmupBpm,
      ),
      StepBlock.create(Phase.work, 20 * 60, bpm: Limits.defaultBpm),
      StepBlock.create(Phase.cooldown, 5 * 60, meters: 1000),
    ]),
  ),
];
