/// Modular workouts: a workout is a list of blocks, each either a single
/// step or a repeat of child blocks (which can nest). Blocks are flattened
/// into [PlannedStep]s for the engine.
library;

import 'dart:math' as math;

import 'workout_plan.dart';

/// Repeats may nest at most this deep.
const maxRepeatDepth = 3;
const minRepeatCount = 1;
const maxRepeatCount = 99;

/// Default tempo for new warm-up steps; runs use [Limits.defaultBpm].
const defaultWarmupBpm = 160;

const basicIntervalName = '基本間歇';

int _idCounter = 0;
final _random = math.Random();

/// Unique enough for list keys and persistence within one device.
String newBlockId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
    '${(_idCounter++).toRadixString(36)}'
    '${_random.nextInt(1 << 20).toRadixString(36)}';

sealed class Block {
  const Block(this.id);

  final String id;

  Map<String, Object?> toJson();

  static Block? fromJson(Object? json, {int depth = 0}) {
    if (json is! Map) return null;
    final rawId = json['id'];
    final id = rawId is String && rawId.isNotEmpty ? rawId : newBlockId();
    switch (json['t']) {
      case 'step':
        final p = Phase.values.asNameMap()[json['p']];
        final s = json['s'];
        final b = json['b'];
        final m = json['m'];
        if (p == null || p == Phase.prep || s is! int) return null;
        return StepBlock(
          id: id,
          phase: p,
          sec: s,
          meters: m is int ? m : null,
          bpm: b is int ? b : null,
        ).clamped();
      case 'repeat':
        if (depth >= maxRepeatDepth) return null;
        final n = json['n'];
        final skip = json['skip'];
        final rawChildren = json['c'];
        final children = <Block>[
          if (rawChildren is List)
            for (final c in rawChildren) ?Block.fromJson(c, depth: depth + 1),
        ];
        return RepeatBlock(
          id: id,
          count: (n is int ? n : 1).clamp(minRepeatCount, maxRepeatCount),
          skipLastRest: skip is bool ? skip : true,
          children: children,
        );
    }
    return null;
  }
}

class StepBlock extends Block {
  const StepBlock({
    required String id,
    required this.phase,
    required this.sec,
    this.meters,
    this.bpm,
  }) : super(id);

  factory StepBlock.create(Phase phase, int sec, {int? bpm, int? meters}) =>
      StepBlock(
        id: newBlockId(),
        phase: phase,
        sec: sec,
        meters: meters,
        bpm: bpm,
      ).clamped();

  /// Distance used when a step of [phase] is switched to distance.
  static int defaultMetersFor(Phase phase) => switch (phase) {
    Phase.warmup => 2000,
    Phase.cooldown => 1000,
    Phase.rest => 200,
    _ => 400,
  };

  /// One of warm-up, run, rest, cool-down (never prep).
  final Phase phase;

  /// Length when timed. Kept while the step is a distance step, so switching
  /// back restores it.
  final int sec;

  /// Set for a distance step: the step ends after this many metres.
  final int? meters;

  bool get isDistance => meters != null;

  /// Metronome tempo; null means the metronome is off for this step.
  final int? bpm;

  StepBlock copyWith({
    Phase? phase,
    int? sec,
    int? Function()? meters,
    int? Function()? bpm,
  }) => StepBlock(
    id: id,
    phase: phase ?? this.phase,
    sec: sec ?? this.sec,
    meters: meters != null ? meters() : this.meters,
    bpm: bpm != null ? bpm() : this.bpm,
  ).clamped();

  StepBlock clamped() => StepBlock(
    id: id,
    phase: phase == Phase.prep ? Phase.work : phase,
    sec: Limits.snap(sec).clamp(Limits.minStepSec, Limits.maxStepSec),
    meters: meters == null
        ? null
        : Limits.snapDistance(
            meters!,
          ).clamp(Limits.minDistanceM, Limits.maxDistanceM),
    bpm: bpm?.clamp(Limits.minBpm, Limits.maxBpm),
  );

  @override
  Map<String, Object?> toJson() => {
    't': 'step',
    'id': id,
    'p': phase.name,
    's': sec,
    if (meters != null) 'm': meters,
    if (bpm != null) 'b': bpm,
  };
}

class RepeatBlock extends Block {
  const RepeatBlock({
    required String id,
    required this.count,
    required this.children,
    this.skipLastRest = true,
  }) : super(id);

  factory RepeatBlock.create({
    int count = 4,
    List<Block> children = const [],
    bool skipLastRest = true,
  }) => RepeatBlock(
    id: newBlockId(),
    count: count,
    children: children,
    skipLastRest: skipLastRest,
  );

  final int count;
  final List<Block> children;

  /// Drop trailing rest steps on the final repetition when the workout ends
  /// there. With anything left to do, the rest is kept.
  final bool skipLastRest;

  RepeatBlock copyWith({
    int? count,
    List<Block>? children,
    bool? skipLastRest,
  }) => RepeatBlock(
    id: id,
    count: (count ?? this.count).clamp(minRepeatCount, maxRepeatCount),
    children: children ?? this.children,
    skipLastRest: skipLastRest ?? this.skipLastRest,
  );

  @override
  Map<String, Object?> toJson() => {
    't': 'repeat',
    'id': id,
    'n': count,
    'skip': skipLastRest,
    'c': [for (final c in children) c.toJson()],
  };
}

/// Steps the blocks expand to, ignoring the skip-last-rest trimming; used to
/// reject workouts that would exceed [Limits.maxSteps] before expanding.
int expandedStepCount(List<Block> blocks) {
  var n = 0;
  for (final b in blocks) {
    n += switch (b) {
      StepBlock() => 1,
      RepeatBlock(:final count, :final children) =>
        count * expandedStepCount(children),
    };
    if (n > Limits.maxSteps) return n;
  }
  return n;
}

bool isWithinStepLimit(List<Block> blocks) =>
    expandedStepCount(blocks) <= Limits.maxSteps;

/// Nesting depth of repeats: 0 for plain steps.
int repeatDepth(List<Block> blocks) {
  var d = 0;
  for (final b in blocks) {
    if (b is RepeatBlock) d = math.max(d, 1 + repeatDepth(b.children));
  }
  return d;
}

/// A step's position in one enclosing repeat.
typedef RepeatPosition = ({int index, int count, String noun});

/// A repeat that contains other repeats counts rounds (輪); one that holds
/// only steps counts sets (組).
String repeatNoun(RepeatBlock r) =>
    r.children.any((c) => c is RepeatBlock) ? '輪' : '組';

/// Label for a step's position inside repeats, outermost first. Only the two
/// innermost levels are shown.
String positionLabel(List<RepeatPosition> positions) {
  String part(RepeatPosition p) => '第 ${p.index} / ${p.count} ${p.noun}';
  if (positions.isEmpty) return '';
  if (positions.length == 1) return part(positions.last);
  return '${part(positions[positions.length - 2])}・${part(positions.last)}';
}

/// Expands blocks into steps. Throws [StateError] when the result would
/// exceed [Limits.maxSteps].
List<PlannedStep> flattenBlocks(List<Block> blocks) {
  if (!isWithinStepLimit(blocks)) {
    throw StateError('Workout exceeds ${Limits.maxSteps} steps');
  }
  final out = <PlannedStep>[];

  // [atEnd]: nothing comes after the list. [keyPrefix]: the enclosing
  // repeats and their rounds, see [stepKey].
  void walk(
    List<Block> list,
    List<RepeatPosition> positions,
    String keyPrefix, {
    required bool atEnd,
  }) {
    for (final (at, block) in list.indexed) {
      switch (block) {
        case StepBlock():
          out.add(
            PlannedStep(
              phase: block.phase,
              durationSec: block.isDistance ? 0 : block.sec,
              distanceM: block.meters,
              bpm: block.bpm,
              label: positionLabel(positions),
              key: '$keyPrefix${block.id}',
            ),
          );
        case RepeatBlock():
          final noun = repeatNoun(block);
          final blockAtEnd =
              atEnd && expandedStepCount(list.sublist(at + 1)) == 0;
          for (var i = 1; i <= block.count; i++) {
            final before = out.length;
            final last = blockAtEnd && i == block.count;
            walk(
              block.children,
              [...positions, (index: i, count: block.count, noun: noun)],
              '$keyPrefix${block.id}$_roundMark$i$_keySeparator',
              atEnd: last,
            );
            if (last && block.skipLastRest) {
              while (out.length > before && out.last.phase == Phase.rest) {
                out.removeLast();
              }
            }
          }
      }
    }
  }

  walk(blocks, const [], '', atEnd: true);
  return out;
}

// A step's key lists the repeats around it with their round, then the
// step's own id: "<repeat id>#<round>/<step id>".
const _roundMark = '#';
const _keySeparator = '/';

/// The round of the repeat [repeatId] that the step [key] is in, or null
/// when the step is not inside that repeat.
int? roundOf(String key, String repeatId) {
  for (final part in key.split(_keySeparator)) {
    final mark = part.lastIndexOf(_roundMark);
    if (mark > 0 && part.substring(0, mark) == repeatId) {
      return int.tryParse(part.substring(mark + 1));
    }
  }
  return null;
}

/// Whether the step [key] comes from the block [blockId] or a repeat of it.
bool isStepOf(String key, String blockId) => key
    .split(_keySeparator)
    .any((p) => p == blockId || p.startsWith('$blockId$_roundMark'));

/// The steps a running workout continues with when its blocks are replaced
/// by [blocks] while it runs step [current] of [steps] (-1 during prep).
///
/// Steps already run stay as they were, the one in progress keeps running
/// (as edited, when [blocks] still has it), and the rest comes from [blocks]
/// after the last step the run has reached. Null when [blocks] can't run or
/// the result would exceed [Limits.maxSteps].
List<PlannedStep>? spliceSteps(
  List<PlannedStep> steps,
  int current,
  List<Block> blocks,
) {
  if (!isWithinStepLimit(blocks)) return null;
  final next = flattenBlocks(blocks);
  if (current < 0 || current >= steps.length) {
    return next.isEmpty ? null : next;
  }
  final reached = {
    for (final s in steps.take(current + 1))
      if (s.key.isNotEmpty) s.key,
  };
  final byKey = {for (final s in next) s.key: s};
  var resume = 0;
  for (final (i, s) in next.indexed) {
    if (reached.contains(s.key)) resume = i + 1;
  }
  final now = steps[current];
  final out = [
    // Done steps keep what they were; only their round labels follow.
    for (final s in steps.take(current))
      s.withLabel(byKey[s.key]?.label ?? s.label),
    byKey[now.key] ?? now,
    ...next.skip(resume),
  ];
  return out.length <= Limits.maxSteps ? out : null;
}

/// Why edited blocks can't replace a running workout.
enum LiveEditProblem {
  /// Over [Limits.maxSteps] steps.
  tooLong,

  /// Nothing left to run.
  empty,

  /// Distance steps in a run started without GPS.
  needsGps,
}

/// A running workout as the service last saved it, for editing mid-run.
class LiveWorkout {
  const LiveWorkout({
    required this.program,
    required this.blocks,
    required this.segmentIndex,
  });

  final WorkoutProgram program;
  final List<Block> blocks;

  /// The engine's step in progress, counting prep.
  final int segmentIndex;

  int get _current => program.stepIndexOf(segmentIndex);

  /// Key of the step in progress; empty during prep.
  String get currentKey => _current >= 0 && _current < program.steps.length
      ? program.steps[_current].key
      : '';

  /// Keys of the steps already run.
  Set<String> get doneKeys => {
    for (final s in program.steps.take(_current.clamp(0, program.steps.length)))
      s.key,
  };

  /// Reads the service's saved state; null when it can't be edited (started
  /// by an older version, or unreadable).
  static LiveWorkout? fromState(Object? state) {
    if (state is! Map) return null;
    final program = WorkoutProgram.fromJson(state['program']);
    final blocks = program?.blocks;
    if (program == null || blocks == null) return null;
    final engine = state['engine'];
    final index = engine is Map ? engine['index'] : null;
    return LiveWorkout(
      program: program,
      blocks: blocks,
      segmentIndex: index is int && index >= 0 ? index : 0,
    );
  }

  LiveEditProblem? problemWith(List<Block> edited) {
    if (!isWithinStepLimit(edited)) return LiveEditProblem.tooLong;
    final steps = flattenBlocks(edited);
    if (!program.usesGps && steps.any((s) => s.isDistance)) {
      return LiveEditProblem.needsGps;
    }
    if (spliceSteps(program.steps, _current, edited) == null) {
      return steps.isEmpty ? LiveEditProblem.empty : LiveEditProblem.tooLong;
    }
    return null;
  }
}

class CustomWorkout {
  const CustomWorkout({
    required this.id,
    required this.name,
    required this.prepSec,
    required this.blocks,
    this.distanceCue = DistanceCue.seconds,
    this.trackDistance = true,
  });

  /// A sensible starting point for a new workout.
  factory CustomWorkout.starter({required String name}) => CustomWorkout(
    id: newBlockId(),
    name: name,
    prepSec: 10,
    blocks: [
      StepBlock.create(Phase.warmup, 10 * 60, bpm: defaultWarmupBpm),
      RepeatBlock.create(
        count: 4,
        children: [
          StepBlock.create(Phase.work, 90, bpm: Limits.defaultBpm),
          StepBlock.create(Phase.rest, 60),
        ],
      ),
      StepBlock.create(Phase.cooldown, 5 * 60),
    ],
  );

  static const maxNameLength = 30;

  final String id;
  final String name;
  final int prepSec;
  final List<Block> blocks;

  /// How distance steps count down; only matters when [hasDistance].
  final DistanceCue distanceCue;

  /// Records distance with GPS even without distance steps.
  final bool trackDistance;

  bool get canRun =>
      blocks.isNotEmpty &&
      isWithinStepLimit(blocks) &&
      flattenBlocks(blocks).isNotEmpty;

  /// Prep plus every timed step; distance steps are not included.
  int get totalSec {
    if (!isWithinStepLimit(blocks)) return 0;
    return prepSec + flattenBlocks(blocks).fold(0, (t, s) => t + s.durationSec);
  }

  int get totalDistanceM {
    if (!isWithinStepLimit(blocks)) return 0;
    return flattenBlocks(blocks).fold(0, (t, s) => t + (s.distanceM ?? 0));
  }

  bool get hasDistance {
    bool any(List<Block> list) => list.any(
      (b) => switch (b) {
        StepBlock() => b.isDistance,
        RepeatBlock() => b.count > 0 && any(b.children),
      },
    );
    return any(blocks);
  }

  /// "24:10" for timed workouts, "3.2 km + 12:00" with distance steps.
  String get totalText {
    if (!hasDistance) return formatDuration(totalSec);
    final distance = formatDistance(totalDistanceM);
    return totalSec > 0 ? '$distance + ${formatDuration(totalSec)}' : distance;
  }

  int get stepCount =>
      isWithinStepLimit(blocks) ? flattenBlocks(blocks).length : 0;

  CustomWorkout copyWith({
    String? name,
    int? prepSec,
    List<Block>? blocks,
    DistanceCue? distanceCue,
    bool? trackDistance,
  }) => CustomWorkout(
    id: id,
    name: name ?? this.name,
    prepSec: Limits.snap(prepSec ?? this.prepSec).clamp(0, Limits.maxPrepSec),
    blocks: blocks ?? this.blocks,
    distanceCue: distanceCue ?? this.distanceCue,
    trackDistance: trackDistance ?? this.trackDistance,
  );

  WorkoutProgram toProgram({required int metronomeVolume}) => WorkoutProgram(
    name: name,
    prepSec: prepSec,
    steps: flattenBlocks(blocks),
    metronomeVolume: metronomeVolume,
    distanceCue: distanceCue,
    trackDistance: trackDistance,
    blocks: blocks,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'prepSec': prepSec,
    'distanceCue': distanceCue.name,
    'trackDistance': trackDistance,
    'blocks': [for (final b in blocks) b.toJson()],
  };

  static CustomWorkout? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final prep = json['prepSec'];
    final rawBlocks = json['blocks'];
    final blocks = <Block>[
      if (rawBlocks is List)
        for (final b in rawBlocks) ?Block.fromJson(b),
    ];
    final track = json['trackDistance'];
    return CustomWorkout(
      id: id is String && id.isNotEmpty ? id : newBlockId(),
      name: name is String && name.trim().isNotEmpty
          ? name.trim().substring(
              0,
              math.min(name.trim().length, maxNameLength),
            )
          : '課表',
      prepSec: Limits.snap(prep is int ? prep : 10).clamp(0, Limits.maxPrepSec),
      blocks: blocks,
      distanceCue:
          DistanceCue.values.asNameMap()[json['distanceCue']] ??
          DistanceCue.seconds,
      trackDistance: track is bool ? track : true,
    );
  }
}

/// The home screen's basic interval as blocks: sets × (run, rest), without
/// the rest after the final set.
List<Block> basicIntervalBlocks(WorkoutConfig c) => [
  RepeatBlock(
    id: 'basic',
    count: c.sets,
    skipLastRest: true,
    children: [
      StepBlock(
        id: 'basic-run',
        phase: Phase.work,
        sec: c.workSec,
        bpm: c.metronomeOn ? c.bpm : null,
      ),
      if (c.restSec > 0)
        StepBlock(
          id: 'basic-rest',
          phase: Phase.rest,
          sec: c.restSec,
          bpm: c.restMetronomeOn ? c.restBpm : null,
        ),
    ],
  ),
];

WorkoutProgram basicIntervalProgram(WorkoutConfig c) {
  final blocks = basicIntervalBlocks(c);
  return WorkoutProgram(
    name: basicIntervalName,
    prepSec: c.prepSec,
    steps: flattenBlocks(blocks),
    metronomeVolume: c.metronomeVolume,
    trackDistance: c.trackDistance,
    blocks: blocks,
  );
}

/// Pyramid generator input.
class PyramidSpec {
  const PyramidSpec({
    required this.startSec,
    required this.peakSec,
    required this.stepSec,
    required this.restSec,
    this.bpm,
  });

  static const defaults = PyramidSpec(
    startSec: 60,
    peakSec: 180,
    stepSec: 60,
    restSec: 60,
    bpm: Limits.defaultBpm,
  );

  /// Upper bound on run steps in one pyramid.
  static const maxRuns = 41;

  final int startSec;
  final int peakSec;
  final int stepSec;
  final int restSec;
  final int? bpm;

  /// Run durations climbing from [startSec] to [peakSec] and back down. The
  /// peak is always included even when it isn't on the step grid.
  List<int> get runDurations {
    final start = Limits.snap(
      startSec,
    ).clamp(Limits.minStepSec, Limits.maxStepSec);
    final peak = Limits.snap(peakSec).clamp(start, Limits.maxStepSec);
    final step = math.max(Limits.secondStep, Limits.snap(stepSec));
    final up = <int>[];
    for (var d = start; d < peak && up.length < maxRuns ~/ 2; d += step) {
      up.add(d);
    }
    return [...up, peak, ...up.reversed];
  }

  /// Alternating run and rest steps, with no rest after the last run.
  List<StepBlock> build() {
    final runs = runDurations;
    final rest = Limits.snap(restSec);
    return [
      for (var i = 0; i < runs.length; i++) ...[
        StepBlock.create(Phase.work, runs[i], bpm: bpm),
        if (rest > 0 && i < runs.length - 1) StepBlock.create(Phase.rest, rest),
      ],
    ];
  }

  int get totalSec => build().fold(0, (t, s) => t + s.sec);
}

// ---------------------------------------------------------------------------
// Tree editing. A path is the list of child indices from the root down to a
// block; the empty path is the root list itself. All functions return new
// lists and never mutate their input.

/// The child list addressed by [parentPath]: the root for an empty path,
/// otherwise the children of the repeat at that path.
List<Block> childrenAt(List<Block> root, List<int> parentPath) {
  var list = root;
  for (final i in parentPath) {
    final b = list[i];
    if (b is! RepeatBlock) throw ArgumentError('Path does not end at a repeat');
    list = b.children;
  }
  return list;
}

/// Replaces the child list at [parentPath] with the result of [edit].
List<Block> editChildren(
  List<Block> root,
  List<int> parentPath,
  List<Block> Function(List<Block> children) edit,
) {
  if (parentPath.isEmpty) return edit(root);
  final i = parentPath.first;
  final b = root[i];
  if (b is! RepeatBlock) throw ArgumentError('Path does not end at a repeat');
  return [...root]
    ..[i] = b.copyWith(
      children: editChildren(b.children, parentPath.sublist(1), edit),
    );
}

List<Block> replaceBlock(List<Block> root, List<int> path, Block block) =>
    editChildren(
      root,
      path.sublist(0, path.length - 1),
      (c) => [...c]..[path.last] = block,
    );

List<Block> removeBlock(List<Block> root, List<int> path) => editChildren(
  root,
  path.sublist(0, path.length - 1),
  (c) => [...c]..removeAt(path.last),
);

List<Block> appendBlock(List<Block> root, List<int> parentPath, Block block) =>
    editChildren(root, parentPath, (c) => [...c, block]);

List<Block> appendBlocks(
  List<Block> root,
  List<int> parentPath,
  List<Block> blocks,
) => editChildren(root, parentPath, (c) => [...c, ...blocks]);

/// Moves a child within one list, using [ReorderableListView] semantics:
/// [newIndex] counts positions before the item is removed.
List<Block> reorderBlock(
  List<Block> root,
  List<int> parentPath,
  int oldIndex,
  int newIndex,
) => editChildren(root, parentPath, (c) {
  final list = [...c];
  final target = newIndex > oldIndex ? newIndex - 1 : newIndex;
  final item = list.removeAt(oldIndex);
  list.insert(target.clamp(0, list.length), item);
  return list;
});

/// Deep copy with fresh ids, so a duplicate never shares list keys.
Block cloneBlock(Block b) => switch (b) {
  StepBlock() => StepBlock(
    id: newBlockId(),
    phase: b.phase,
    sec: b.sec,
    bpm: b.bpm,
  ),
  RepeatBlock() => RepeatBlock(
    id: newBlockId(),
    count: b.count,
    skipLastRest: b.skipLastRest,
    children: [for (final c in b.children) cloneBlock(c)],
  ),
};

/// Inserts a copy right after the block at [path].
List<Block> duplicateBlock(List<Block> root, List<int> path) => editChildren(
  root,
  path.sublist(0, path.length - 1),
  (c) => [...c]..insert(path.last + 1, cloneBlock(c[path.last])),
);
