/// Pure-Dart workout model: programs, static timeline, audio cues, metronome
/// windows and snapshots. No Flutter or plugin imports, so it runs in any
/// isolate and in plain unit tests.
library;

import 'blocks.dart';
import 'run_record.dart';

enum Phase { prep, warmup, work, rest, cooldown }

enum CueType {
  /// Short countdown beep in the last 3 seconds before a phase change.
  tick,

  /// A run phase starts (high tone).
  work,

  /// Any other phase starts: rest, warm-up, cool-down (low tone).
  rest,

  /// The whole workout is finished.
  finish,
}

/// [waitingGps]: held before the first distance step until GPS has a fix.
enum RunStatus { running, paused, waitingGps, finished }

/// How the last moments of a distance step are counted down: three beeps at
/// the predicted last 3 seconds (from current pace), or one beep each at
/// 30, 20 and 10 m left.
enum DistanceCue { seconds, meters }

enum GpsStatus {
  /// GPS is not used in this run.
  off,

  /// No usable fix yet.
  searching,

  /// Fixes are arriving.
  ok,

  /// No usable fix for a while (e.g. under a bridge); distance is estimated.
  lost,
}

/// Shared limits for durations and metronome settings.
abstract final class Limits {
  /// Every duration is a multiple of this many seconds.
  static const secondStep = 5;
  static const maxPrepSec = 10 * 60;
  static const minStepSec = 5;
  static const maxStepSec = 59 * 60 + 55;
  static const minBpm = 60;

  /// The most the digit picker can show with hundreds up to 2.
  static const maxBpm = 299;

  /// One tap of the BPM +/- buttons; the picker sets single beats.
  static const bpmStep = 5;
  static const defaultBpm = 170;
  static const defaultRestBpm = 150;

  /// Upper bound on flattened steps, so nested repeats can't explode.
  static const maxSteps = 1000;

  /// Distances are multiples of this many metres.
  static const distanceStepM = 50;
  static const minDistanceM = 50;
  static const maxDistanceM = 50000;

  static int snap(int sec) =>
      ((sec + secondStep ~/ 2) ~/ secondStep) * secondStep;

  static int snapDistance(int m) =>
      ((m + distanceStepM ~/ 2) ~/ distanceStepM) * distanceStepM;
}

/// The quick "basic interval" settings on the home screen.
class WorkoutConfig {
  const WorkoutConfig({
    required this.prepSec,
    required this.workSec,
    required this.restSec,
    required this.sets,
    this.metronomeOn = false,
    this.bpm = Limits.defaultBpm,
    this.restMetronomeOn = false,
    this.restBpm = Limits.defaultRestBpm,
    this.metronomeVolume = 60,
    this.trackDistance = true,
  });

  static const defaults = WorkoutConfig(
    prepSec: 10,
    workSec: 90,
    restSec: 60,
    sets: 8,
  );

  static const minBpm = Limits.minBpm;
  static const maxBpm = Limits.maxBpm;
  static const secondStep = Limits.secondStep;
  static const maxPrepSec = Limits.maxPrepSec;
  static const minWorkSec = Limits.minStepSec;
  static const maxPhaseSec = Limits.maxStepSec;
  static const minSets = 1;
  static const maxSets = 99;

  final int prepSec;
  final int workSec;
  final int restSec;
  final int sets;

  /// Metronome during run phases.
  final bool metronomeOn;
  final int bpm;

  /// Metronome during rest phases.
  final bool restMetronomeOn;
  final int restBpm;

  /// Metronome loudness, 0-100, shared by every workout. Scales only the
  /// metronome's own output.
  final int metronomeVolume;

  /// Record distance with GPS during the run.
  final bool trackDistance;

  /// Total duration. The rest after the final set is skipped.
  int get totalSec => prepSec + sets * workSec + (sets - 1) * restSec;

  WorkoutConfig copyWith({
    int? prepSec,
    int? workSec,
    int? restSec,
    int? sets,
    bool? metronomeOn,
    int? bpm,
    bool? restMetronomeOn,
    int? restBpm,
    int? metronomeVolume,
    bool? trackDistance,
  }) {
    return WorkoutConfig(
      prepSec: prepSec ?? this.prepSec,
      workSec: workSec ?? this.workSec,
      restSec: restSec ?? this.restSec,
      sets: sets ?? this.sets,
      metronomeOn: metronomeOn ?? this.metronomeOn,
      bpm: bpm ?? this.bpm,
      restMetronomeOn: restMetronomeOn ?? this.restMetronomeOn,
      restBpm: restBpm ?? this.restBpm,
      metronomeVolume: metronomeVolume ?? this.metronomeVolume,
      trackDistance: trackDistance ?? this.trackDistance,
    ).clamped();
  }

  /// Snaps durations to the 5-second grid and clamps every value into range.
  WorkoutConfig clamped() {
    return WorkoutConfig(
      prepSec: Limits.snap(prepSec).clamp(0, maxPrepSec),
      workSec: Limits.snap(workSec).clamp(minWorkSec, maxPhaseSec),
      restSec: Limits.snap(restSec).clamp(0, maxPhaseSec),
      sets: sets.clamp(minSets, maxSets),
      metronomeOn: metronomeOn,
      bpm: bpm.clamp(minBpm, maxBpm),
      restMetronomeOn: restMetronomeOn,
      restBpm: restBpm.clamp(minBpm, maxBpm),
      metronomeVolume: metronomeVolume.clamp(0, 100),
      trackDistance: trackDistance,
    );
  }

  Map<String, Object> toJson() => {
    'prepSec': prepSec,
    'workSec': workSec,
    'restSec': restSec,
    'sets': sets,
    'metronomeOn': metronomeOn,
    'bpm': bpm,
    'restMetronomeOn': restMetronomeOn,
    'restBpm': restBpm,
    'metronomeVolume': metronomeVolume,
    'trackDistance': trackDistance,
  };

  /// Parses untrusted stored data; anything malformed falls back to defaults
  /// and every value is clamped into range.
  static WorkoutConfig fromJson(Object? json) {
    if (json is! Map) return defaults;
    int read(String key, int fallback) {
      final value = json[key];
      return value is int ? value : fallback;
    }

    final on = json['metronomeOn'];
    final restOn = json['restMetronomeOn'];
    final track = json['trackDistance'];
    return WorkoutConfig(
      prepSec: read('prepSec', defaults.prepSec),
      workSec: read('workSec', defaults.workSec),
      restSec: read('restSec', defaults.restSec),
      sets: read('sets', defaults.sets),
      metronomeOn: on is bool ? on : defaults.metronomeOn,
      bpm: read('bpm', defaults.bpm),
      restMetronomeOn: restOn is bool ? restOn : defaults.restMetronomeOn,
      restBpm: read('restBpm', defaults.restBpm),
      metronomeVolume: read('metronomeVolume', defaults.metronomeVolume),
      trackDistance: track is bool ? track : defaults.trackDistance,
    ).clamped();
  }

  @override
  bool operator ==(Object other) =>
      other is WorkoutConfig &&
      other.prepSec == prepSec &&
      other.workSec == workSec &&
      other.restSec == restSec &&
      other.sets == sets &&
      other.metronomeOn == metronomeOn &&
      other.bpm == bpm &&
      other.restMetronomeOn == restMetronomeOn &&
      other.restBpm == restBpm &&
      other.metronomeVolume == metronomeVolume &&
      other.trackDistance == trackDistance;

  @override
  int get hashCode => Object.hash(
    prepSec,
    workSec,
    restSec,
    sets,
    metronomeOn,
    bpm,
    restMetronomeOn,
    restBpm,
    metronomeVolume,
    trackDistance,
  );
}

/// One step of a flattened program.
class PlannedStep {
  const PlannedStep({
    required this.phase,
    required this.durationSec,
    this.distanceM,
    this.bpm,
    this.label = '',
    this.key = '',
  });

  final Phase phase;

  /// Identifies the step within its workout's blocks, so a workout edited
  /// mid-run continues where it was; empty when not built from blocks.
  final String key;

  /// Length of a timed step; 0 for a distance step.
  final int durationSec;

  /// Set for a distance step: it ends after this many metres.
  final int? distanceM;

  bool get isDistance => distanceM != null;

  /// Metronome tempo for this step; null when the metronome is off.
  final int? bpm;

  /// Position inside repeats, e.g. "第 2 / 3 輪・第 3 / 4 組"; empty outside.
  final String label;

  Map<String, Object?> toJson() => {
    'p': phase.name,
    's': durationSec,
    if (distanceM != null) 'm': distanceM,
    if (bpm != null) 'b': bpm,
    if (label.isNotEmpty) 'l': label,
    if (key.isNotEmpty) 'k': key,
  };

  PlannedStep withLabel(String label) => PlannedStep(
    phase: phase,
    durationSec: durationSec,
    distanceM: distanceM,
    bpm: bpm,
    label: label,
    key: key,
  );

  static PlannedStep? fromJson(Object? json) {
    if (json is! Map) return null;
    final p = json['p'];
    final s = json['s'];
    final b = json['b'];
    final l = json['l'];
    final m = json['m'];
    final k = json['k'];
    if (p is! String) return null;
    final phase = Phase.values.asNameMap()[p];
    if (phase == null || phase == Phase.prep) return null;
    final distance = m is int
        ? m.clamp(Limits.minDistanceM, Limits.maxDistanceM)
        : null;
    if (distance == null && s is! int) return null;
    return PlannedStep(
      phase: phase,
      durationSec: distance != null
          ? 0
          : (s as int).clamp(1, Limits.maxStepSec),
      distanceM: distance,
      bpm: b is int ? b.clamp(Limits.minBpm, Limits.maxBpm) : null,
      label: l is String ? l : '',
      key: k is String ? k : '',
    );
  }
}

/// Everything the workout service needs to run one workout.
class WorkoutProgram {
  const WorkoutProgram({
    required this.name,
    required this.prepSec,
    required this.steps,
    this.metronomeVolume = 60,
    this.distanceCue = DistanceCue.seconds,
    this.trackDistance = false,
    this.blocks,
  });

  final String name;
  final int prepSec;
  final List<PlannedStep> steps;
  final int metronomeVolume;
  final DistanceCue distanceCue;

  /// Records distance with GPS even without distance steps.
  final bool trackDistance;

  /// The blocks [steps] were built from, as last edited; null for runs
  /// started before workouts could be edited mid-run.
  final List<Block>? blocks;

  bool get hasDistance => steps.any((s) => s.isDistance);

  /// Whether the run needs GPS at all.
  bool get usesGps => hasDistance || trackDistance;

  /// The same program without GPS recording (distance steps stay).
  WorkoutProgram withoutTracking() => WorkoutProgram(
    name: name,
    prepSec: prepSec,
    steps: steps,
    metronomeVolume: metronomeVolume,
    distanceCue: distanceCue,
    blocks: blocks,
  );

  /// The same program running [steps], built from [blocks].
  WorkoutProgram withSteps(List<PlannedStep> steps, List<Block> blocks) =>
      WorkoutProgram(
        name: name,
        prepSec: prepSec,
        steps: steps,
        metronomeVolume: metronomeVolume,
        distanceCue: distanceCue,
        trackDistance: trackDistance,
        blocks: blocks,
      );

  /// Index of the step that the engine's segment [segmentIndex] runs; -1
  /// for prep.
  int stepIndexOf(int segmentIndex) => segmentIndex - (prepSec > 0 ? 1 : 0);

  /// Prep plus every timed step; distance steps are not included.
  int get totalSec => prepSec + steps.fold(0, (t, s) => t + s.durationSec);

  int get totalDistanceM => steps.fold(0, (t, s) => t + (s.distanceM ?? 0));

  Map<String, Object?> toJson() => {
    'name': name,
    'prepSec': prepSec,
    'volume': metronomeVolume,
    'distanceCue': distanceCue.name,
    'trackDistance': trackDistance,
    'steps': [for (final s in steps) s.toJson()],
    if (blocks != null) 'blocks': [for (final b in blocks!) b.toJson()],
  };

  /// Parses untrusted stored data. Returns null when nothing runnable is
  /// left; values are clamped and the step count is capped.
  static WorkoutProgram? fromJson(Object? json) {
    if (json is! Map) return null;
    final rawSteps = json['steps'];
    if (rawSteps is! List) return null;
    final steps = <PlannedStep>[];
    for (final raw in rawSteps.take(Limits.maxSteps)) {
      final step = PlannedStep.fromJson(raw);
      if (step != null) steps.add(step);
    }
    if (steps.isEmpty) return null;
    final name = json['name'];
    final prep = json['prepSec'];
    final volume = json['volume'];
    final cue = DistanceCue.values.asNameMap()[json['distanceCue']];
    final rawBlocks = json['blocks'];
    return WorkoutProgram(
      name: name is String ? name : '',
      prepSec: prep is int ? prep.clamp(0, Limits.maxPrepSec) : 0,
      steps: steps,
      metronomeVolume: volume is int ? volume.clamp(0, 100) : 60,
      distanceCue: cue ?? DistanceCue.seconds,
      trackDistance: json['trackDistance'] == true,
      blocks: rawBlocks is List
          ? [for (final b in rawBlocks) ?Block.fromJson(b)]
          : null,
    );
  }
}

/// A time span in which the metronome plays at [bpm], with its beat grid
/// anchored at [startMs].
class MetronomeWindow {
  const MetronomeWindow(this.startMs, this.endMs, this.bpm);

  final int startMs;
  final int endMs;
  final int bpm;

  @override
  String toString() => 'MetronomeWindow($startMs, $endMs, $bpm)';

  @override
  bool operator ==(Object other) =>
      other is MetronomeWindow &&
      other.startMs == startMs &&
      other.endMs == endMs &&
      other.bpm == bpm;

  @override
  int get hashCode => Object.hash(startMs, endMs, bpm);
}

class Segment {
  const Segment({
    required this.phase,
    required this.startMs,
    required this.durationMs,
    this.bpm,
    this.label = '',
  });

  final Phase phase;
  final int startMs;
  final int durationMs;
  final int? bpm;
  final String label;

  int get endMs => startMs + durationMs;
}

class Cue {
  const Cue(this.atMs, this.type);

  final int atMs;
  final CueType type;

  @override
  String toString() => 'Cue($atMs, ${type.name})';

  @override
  bool operator ==(Object other) =>
      other is Cue && other.atMs == atMs && other.type == type;

  @override
  int get hashCode => Object.hash(atMs, type);
}

class WorkoutSnapshot {
  const WorkoutSnapshot({
    required this.status,
    required this.phase,
    required this.label,
    required this.bpm,
    required this.segmentRemainingMs,
    required this.segmentDurationMs,
    required this.totalRemainingMs,
    required this.totalMs,
    required this.nextPhase,
    required this.nextDurationMs,
    this.nextDistanceM,
    this.hasDistance = false,
    this.elapsedMs = 0,
    this.segmentElapsedMs = 0,
    this.segmentRemainingM,
    this.segmentDistanceM,
    this.distanceM = 0,
    this.paceSecPerKm,
    this.gps = GpsStatus.off,
    this.segmentCoveredM,
    this.lastRun,
  });

  final RunStatus status;
  final Phase phase;
  final String label;
  final int? bpm;
  final int segmentRemainingMs;
  final int segmentDurationMs;
  final int totalRemainingMs;
  final int totalMs;

  /// Null when the current segment is the last one.
  final Phase? nextPhase;
  final int nextDurationMs;
  final int? nextDistanceM;

  /// The workout has distance steps: totals are estimates, so the run screen
  /// shows elapsed time and distance instead of time left.
  final bool hasDistance;
  final int elapsedMs;
  final int segmentElapsedMs;

  /// Set while in a distance step.
  final int? segmentRemainingM;
  final int? segmentDistanceM;

  /// Distance covered in the whole workout.
  final int distanceM;
  final int? paceSecPerKm;
  final GpsStatus gps;

  /// Distance covered so far in the current step, when recording distance.
  final int? segmentCoveredM;

  /// The latest finished run step, when recording distance, so its pace can
  /// be shown during the rest that follows.
  final RunSplit? lastRun;

  bool get inDistanceStep => segmentDistanceM != null;

  /// Whole seconds left in the segment, rounded up, so the display reads
  /// 3, 2, 1 exactly when the countdown beeps play.
  int get segmentRemainingSec => (segmentRemainingMs / 1000).ceil();
  int get totalRemainingSec => (totalRemainingMs / 1000).ceil();

  double get segmentProgress {
    final target = segmentDistanceM;
    if (target != null) return 1 - (segmentRemainingM ?? 0) / target;
    return segmentDurationMs == 0
        ? 1
        : 1 - segmentRemainingMs / segmentDurationMs;
  }

  double get totalProgress => totalMs == 0 ? 1 : 1 - totalRemainingMs / totalMs;

  Map<String, Object?> toJson() => {
    'status': status.name,
    'phase': phase.name,
    'label': label,
    'bpm': bpm,
    'segmentRemainingMs': segmentRemainingMs,
    'segmentDurationMs': segmentDurationMs,
    'totalRemainingMs': totalRemainingMs,
    'totalMs': totalMs,
    'nextPhase': nextPhase?.name,
    'nextDurationMs': nextDurationMs,
    'nextDistanceM': nextDistanceM,
    'hasDistance': hasDistance,
    'elapsedMs': elapsedMs,
    'segmentElapsedMs': segmentElapsedMs,
    'segmentRemainingM': segmentRemainingM,
    'segmentDistanceM': segmentDistanceM,
    'distanceM': distanceM,
    'paceSecPerKm': paceSecPerKm,
    'gps': gps.name,
    'segmentCoveredM': segmentCoveredM,
    'lastRun': lastRun?.toJson(),
  };

  static WorkoutSnapshot? fromJson(Object? json) {
    if (json is! Map) return null;
    try {
      final next = json['nextPhase'];
      return WorkoutSnapshot(
        status: RunStatus.values.byName(json['status'] as String),
        phase: Phase.values.byName(json['phase'] as String),
        label: json['label'] as String,
        bpm: json['bpm'] as int?,
        segmentRemainingMs: json['segmentRemainingMs'] as int,
        segmentDurationMs: json['segmentDurationMs'] as int,
        totalRemainingMs: json['totalRemainingMs'] as int,
        totalMs: json['totalMs'] as int,
        nextPhase: next == null ? null : Phase.values.byName(next as String),
        nextDurationMs: json['nextDurationMs'] as int,
        nextDistanceM: json['nextDistanceM'] as int?,
        hasDistance: json['hasDistance'] as bool? ?? false,
        elapsedMs: json['elapsedMs'] as int? ?? 0,
        segmentElapsedMs: json['segmentElapsedMs'] as int? ?? 0,
        segmentRemainingM: json['segmentRemainingM'] as int?,
        segmentDistanceM: json['segmentDistanceM'] as int?,
        distanceM: json['distanceM'] as int? ?? 0,
        paceSecPerKm: json['paceSecPerKm'] as int?,
        gps: GpsStatus.values.asNameMap()[json['gps']] ?? GpsStatus.off,
        segmentCoveredM: json['segmentCoveredM'] as int?,
        lastRun: RunSplit.fromJson(json['lastRun']),
      );
    } catch (_) {
      return null;
    }
  }
}

class WorkoutPlan {
  WorkoutPlan(this.program) : segments = _buildSegments(program) {
    totalMs = segments.isEmpty ? 0 : segments.last.endMs;
    cues = _buildCues(segments, totalMs);
  }

  static const countdownBeeps = 3;

  final WorkoutProgram program;
  final List<Segment> segments;
  late final int totalMs;

  /// Sorted by time.
  late final List<Cue> cues;

  static List<Segment> _buildSegments(WorkoutProgram p) {
    final result = <Segment>[];
    var t = 0;
    void add(Phase phase, int sec, {int? bpm, String label = ''}) {
      if (sec <= 0) return;
      result.add(
        Segment(
          phase: phase,
          startMs: t,
          durationMs: sec * 1000,
          bpm: bpm,
          label: label,
        ),
      );
      t += sec * 1000;
    }

    add(Phase.prep, p.prepSec);
    for (final s in p.steps.take(Limits.maxSteps)) {
      add(s.phase, s.durationSec, bpm: s.bpm, label: s.label);
    }
    return result;
  }

  static CueType startCueFor(Phase p) =>
      p == Phase.work ? CueType.work : CueType.rest;

  static List<Cue> _buildCues(List<Segment> segments, int totalMs) {
    final result = <Cue>[];

    // Countdown ticks only fall inside the segment that is ending, so a very
    // short segment never gets a beep on top of its own start signal.
    void countdownTo(int boundaryMs, int previousStartMs) {
      for (var k = countdownBeeps; k >= 1; k--) {
        final at = boundaryMs - k * 1000;
        if (at > previousStartMs) result.add(Cue(at, CueType.tick));
      }
    }

    if (segments.isEmpty) return result;
    if (segments.first.phase != Phase.prep) {
      result.add(Cue(0, startCueFor(segments.first.phase)));
    }
    for (var i = 1; i < segments.length; i++) {
      countdownTo(segments[i].startMs, segments[i - 1].startMs);
      result.add(Cue(segments[i].startMs, startCueFor(segments[i].phase)));
    }
    countdownTo(totalMs, segments.last.startMs);
    result.add(Cue(totalMs, CueType.finish));
    return result;
  }

  /// Distinct tempos used anywhere in the workout.
  Set<int> get bpms => {
    for (final s in segments)
      if (s.bpm != null) s.bpm!,
  };

  /// When the metronome plays: inside each step that has a tempo, from the
  /// first beat after the start signal ([leadInMs] long) until the step ends,
  /// right through the 3-2-1 countdown (the user asked for that).
  List<MetronomeWindow> metronomeWindows({required int leadInMs}) {
    final result = <MetronomeWindow>[];
    for (final seg in segments) {
      final bpm = seg.bpm;
      if (bpm == null) continue;
      final beat = 60000 / bpm;
      final leadBeats = (leadInMs / beat).ceil();
      final start = seg.startMs + (leadBeats * beat).round();
      if (seg.endMs > start) {
        result.add(MetronomeWindow(start, seg.endMs, bpm));
      }
    }
    return result;
  }

  int segmentIndexAt(int elapsedMs) {
    if (elapsedMs <= 0) return 0;
    for (var i = 0; i < segments.length; i++) {
      if (elapsedMs < segments[i].endMs) return i;
    }
    return segments.length - 1;
  }

  WorkoutSnapshot snapshotAt(int elapsedMs, {bool paused = false}) {
    final clampedMs = elapsedMs.clamp(0, totalMs);
    final finished = elapsedMs >= totalMs;
    final index = segmentIndexAt(clampedMs);
    final seg = segments[index];
    final next = index + 1 < segments.length ? segments[index + 1] : null;
    return WorkoutSnapshot(
      status: finished
          ? RunStatus.finished
          : (paused ? RunStatus.paused : RunStatus.running),
      phase: seg.phase,
      label: seg.label,
      bpm: seg.bpm,
      segmentRemainingMs: (seg.endMs - clampedMs).clamp(0, seg.durationMs),
      segmentDurationMs: seg.durationMs,
      totalRemainingMs: totalMs - clampedMs,
      totalMs: totalMs,
      nextPhase: next?.phase,
      nextDurationMs: next?.durationMs ?? 0,
      elapsedMs: clampedMs,
      segmentElapsedMs: clampedMs - seg.startMs,
    );
  }
}

/// Elapsed-time clock that survives pauses and process restarts: elapsed time
/// is derived from wall-clock timestamps instead of counting ticks, so a
/// delayed or suspended timer never makes it drift.
class WorkoutClock {
  WorkoutClock({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  int _accumulatedMs = 0;
  int? _resumedAtMs;

  bool get isRunning => _resumedAtMs != null;

  int get elapsedMs {
    final resumedAt = _resumedAtMs;
    if (resumedAt == null) return _accumulatedMs;
    final delta = _now().millisecondsSinceEpoch - resumedAt;
    return _accumulatedMs + (delta < 0 ? 0 : delta);
  }

  void start() => _resumedAtMs ??= _now().millisecondsSinceEpoch;

  void pause() {
    if (_resumedAtMs == null) return;
    _accumulatedMs = elapsedMs;
    _resumedAtMs = null;
  }

  /// Pauses with the elapsed time held at [ms] at most, for a hold that a
  /// tick noticed slightly late.
  void pauseAt(int ms) {
    pause();
    if (_accumulatedMs > ms) _accumulatedMs = ms < 0 ? 0 : ms;
  }

  Map<String, Object?> toJson() => {
    'accumulatedMs': _accumulatedMs,
    'resumedAtMs': _resumedAtMs,
  };

  void restore(Object? json) {
    if (json is! Map) return;
    final acc = json['accumulatedMs'];
    final resumed = json['resumedAtMs'];
    _accumulatedMs = acc is int && acc >= 0 ? acc : 0;
    _resumedAtMs = resumed is int ? resumed : null;
  }
}

/// Formats metres as "400 m" or "1.25 km".
String formatDistance(int metres) {
  final m = metres < 0 ? 0 : metres;
  if (m < 1000) return '$m m';
  var km = (m / 1000).toStringAsFixed(2);
  if (km.contains('.')) {
    km = km.replaceFirst(RegExp(r'0+$'), '');
    if (km.endsWith('.')) km = km.substring(0, km.length - 1);
  }
  return '$km km';
}

/// Formats a pace in seconds per kilometre as m'ss".
String formatPace(int secPerKm) =>
    "${secPerKm ~/ 60}'${(secPerKm % 60).toString().padLeft(2, '0')}\"";

/// Formats seconds as m:ss, or h:mm:ss from one hour up.
String formatDuration(int totalSeconds) {
  final s = totalSeconds < 0 ? 0 : totalSeconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$sec';
  return '$m:$sec';
}
