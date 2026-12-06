/// Pure-Dart workout model: configuration, timeline, audio cues and
/// snapshots. No Flutter or plugin imports, so it runs in any isolate and in
/// plain unit tests.
library;

enum Phase { prep, work, rest }

enum CueType {
  /// Short countdown beep in the last 3 seconds before a phase change.
  tick,

  /// A work (run) phase starts.
  work,

  /// A rest phase starts.
  rest,

  /// The whole workout is finished.
  finish,
}

enum RunStatus { running, paused, finished }

class WorkoutConfig {
  const WorkoutConfig({
    required this.prepSec,
    required this.workSec,
    required this.restSec,
    required this.sets,
    this.metronomeOn = false,
    this.bpm = 170,
    this.metronomeVolume = 60,
  });

  static const defaults = WorkoutConfig(
    prepSec: 10,
    workSec: 90,
    restSec: 60,
    sets: 8,
  );

  static const minBpm = 60;
  static const maxBpm = 240;

  /// Every phase duration is a multiple of this many seconds.
  static const secondStep = 5;
  static const maxPrepSec = 10 * 60;
  static const minWorkSec = 5;
  static const maxPhaseSec = 59 * 60 + 55;
  static const minSets = 1;
  static const maxSets = 99;

  final int prepSec;
  final int workSec;
  final int restSec;
  final int sets;

  /// Metronome during run phases.
  final bool metronomeOn;
  final int bpm;

  /// Metronome loudness, 0-100. Scales only the metronome's own output.
  final int metronomeVolume;

  /// Total duration. The rest after the final set is skipped.
  int get totalSec => prepSec + sets * workSec + (sets - 1) * restSec;

  WorkoutConfig copyWith({
    int? prepSec,
    int? workSec,
    int? restSec,
    int? sets,
    bool? metronomeOn,
    int? bpm,
    int? metronomeVolume,
  }) {
    return WorkoutConfig(
      prepSec: prepSec ?? this.prepSec,
      workSec: workSec ?? this.workSec,
      restSec: restSec ?? this.restSec,
      sets: sets ?? this.sets,
      metronomeOn: metronomeOn ?? this.metronomeOn,
      bpm: bpm ?? this.bpm,
      metronomeVolume: metronomeVolume ?? this.metronomeVolume,
    ).clamped();
  }

  /// Snaps durations to the [secondStep] grid and clamps every value into
  /// range.
  WorkoutConfig clamped() {
    int snap(int sec) => ((sec + secondStep ~/ 2) ~/ secondStep) * secondStep;
    return WorkoutConfig(
      prepSec: snap(prepSec).clamp(0, maxPrepSec),
      workSec: snap(workSec).clamp(minWorkSec, maxPhaseSec),
      restSec: snap(restSec).clamp(0, maxPhaseSec),
      sets: sets.clamp(minSets, maxSets),
      metronomeOn: metronomeOn,
      bpm: bpm.clamp(minBpm, maxBpm),
      metronomeVolume: metronomeVolume.clamp(0, 100),
    );
  }

  Map<String, Object> toJson() => {
    'prepSec': prepSec,
    'workSec': workSec,
    'restSec': restSec,
    'sets': sets,
    'metronomeOn': metronomeOn,
    'bpm': bpm,
    'metronomeVolume': metronomeVolume,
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
    return WorkoutConfig(
      prepSec: read('prepSec', defaults.prepSec),
      workSec: read('workSec', defaults.workSec),
      restSec: read('restSec', defaults.restSec),
      sets: read('sets', defaults.sets),
      metronomeOn: on is bool ? on : defaults.metronomeOn,
      bpm: read('bpm', defaults.bpm),
      metronomeVolume: read('metronomeVolume', defaults.metronomeVolume),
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
      other.metronomeVolume == metronomeVolume;

  @override
  int get hashCode => Object.hash(
    prepSec,
    workSec,
    restSec,
    sets,
    metronomeOn,
    bpm,
    metronomeVolume,
  );
}

/// A time span in which the metronome plays, with its beat grid anchored at
/// [startMs].
class MetronomeWindow {
  const MetronomeWindow(this.startMs, this.endMs);

  final int startMs;
  final int endMs;

  @override
  String toString() => 'MetronomeWindow($startMs, $endMs)';

  @override
  bool operator ==(Object other) =>
      other is MetronomeWindow &&
      other.startMs == startMs &&
      other.endMs == endMs;

  @override
  int get hashCode => Object.hash(startMs, endMs);
}

class Segment {
  const Segment({
    required this.phase,
    required this.set,
    required this.startMs,
    required this.durationMs,
  });

  final Phase phase;

  /// 1-based set number; 0 for the prep phase. A rest belongs to the set it
  /// follows.
  final int set;
  final int startMs;
  final int durationMs;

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
    required this.set,
    required this.sets,
    required this.segmentRemainingMs,
    required this.segmentDurationMs,
    required this.totalRemainingMs,
    required this.totalMs,
    required this.nextPhase,
    required this.nextDurationMs,
  });

  final RunStatus status;
  final Phase phase;
  final int set;
  final int sets;
  final int segmentRemainingMs;
  final int segmentDurationMs;
  final int totalRemainingMs;
  final int totalMs;

  /// Null when the current segment is the last one.
  final Phase? nextPhase;
  final int nextDurationMs;

  /// Whole seconds left in the segment, rounded up, so the display reads
  /// 3, 2, 1 exactly when the countdown beeps play.
  int get segmentRemainingSec => (segmentRemainingMs / 1000).ceil();
  int get totalRemainingSec => (totalRemainingMs / 1000).ceil();

  double get segmentProgress =>
      segmentDurationMs == 0 ? 1 : 1 - segmentRemainingMs / segmentDurationMs;
  double get totalProgress => totalMs == 0 ? 1 : 1 - totalRemainingMs / totalMs;

  WorkoutSnapshot withStatus(RunStatus value) => WorkoutSnapshot(
    status: value,
    phase: phase,
    set: set,
    sets: sets,
    segmentRemainingMs: segmentRemainingMs,
    segmentDurationMs: segmentDurationMs,
    totalRemainingMs: totalRemainingMs,
    totalMs: totalMs,
    nextPhase: nextPhase,
    nextDurationMs: nextDurationMs,
  );

  Map<String, Object?> toJson() => {
    'status': status.name,
    'phase': phase.name,
    'set': set,
    'sets': sets,
    'segmentRemainingMs': segmentRemainingMs,
    'segmentDurationMs': segmentDurationMs,
    'totalRemainingMs': totalRemainingMs,
    'totalMs': totalMs,
    'nextPhase': nextPhase?.name,
    'nextDurationMs': nextDurationMs,
  };

  static WorkoutSnapshot? fromJson(Object? json) {
    if (json is! Map) return null;
    try {
      final next = json['nextPhase'];
      return WorkoutSnapshot(
        status: RunStatus.values.byName(json['status'] as String),
        phase: Phase.values.byName(json['phase'] as String),
        set: json['set'] as int,
        sets: json['sets'] as int,
        segmentRemainingMs: json['segmentRemainingMs'] as int,
        segmentDurationMs: json['segmentDurationMs'] as int,
        totalRemainingMs: json['totalRemainingMs'] as int,
        totalMs: json['totalMs'] as int,
        nextPhase: next == null ? null : Phase.values.byName(next as String),
        nextDurationMs: json['nextDurationMs'] as int,
      );
    } catch (_) {
      return null;
    }
  }
}

class WorkoutPlan {
  WorkoutPlan(this.config)
    : segments = _buildSegments(config),
      totalMs = config.totalSec * 1000 {
    cues = _buildCues(segments, totalMs);
  }

  static const countdownBeeps = 3;

  final WorkoutConfig config;
  final List<Segment> segments;
  final int totalMs;

  /// Sorted by time.
  late final List<Cue> cues;

  static List<Segment> _buildSegments(WorkoutConfig c) {
    final result = <Segment>[];
    var t = 0;
    void add(Phase phase, int set, int sec) {
      if (sec <= 0) return;
      result.add(
        Segment(phase: phase, set: set, startMs: t, durationMs: sec * 1000),
      );
      t += sec * 1000;
    }

    add(Phase.prep, 0, c.prepSec);
    for (var s = 1; s <= c.sets; s++) {
      add(Phase.work, s, c.workSec);
      if (s < c.sets) add(Phase.rest, s, c.restSec);
    }
    return result;
  }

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

    CueType startCue(Phase p) => p == Phase.rest ? CueType.rest : CueType.work;

    if (segments.isEmpty) return result;
    if (segments.first.phase != Phase.prep) {
      result.add(Cue(0, startCue(segments.first.phase)));
    }
    for (var i = 1; i < segments.length; i++) {
      countdownTo(segments[i].startMs, segments[i - 1].startMs);
      result.add(Cue(segments[i].startMs, startCue(segments[i].phase)));
    }
    countdownTo(totalMs, segments.last.startMs);
    result.add(Cue(totalMs, CueType.finish));
    return result;
  }

  /// Milliseconds per metronome beat.
  double get beatMs => 60000 / config.bpm;

  /// When the metronome plays: inside each run phase, from the first beat
  /// after the start signal ([leadInMs] long) until the phase ends. It keeps
  /// going through the 3-2-1 countdown, which the user asked for. Empty when
  /// the metronome is off or a run phase is shorter than the lead-in.
  List<MetronomeWindow> metronomeWindows({required int leadInMs}) {
    if (!config.metronomeOn) return const [];
    final beat = beatMs;
    final leadBeats = (leadInMs / beat).ceil();
    final result = <MetronomeWindow>[];
    for (final seg in segments) {
      if (seg.phase != Phase.work) continue;
      final start = seg.startMs + (leadBeats * beat).round();
      final end = seg.endMs;
      if (end > start) result.add(MetronomeWindow(start, end));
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
      set: seg.set,
      sets: config.sets,
      segmentRemainingMs: (seg.endMs - clampedMs).clamp(0, seg.durationMs),
      segmentDurationMs: seg.durationMs,
      totalRemainingMs: totalMs - clampedMs,
      totalMs: totalMs,
      nextPhase: next?.phase,
      nextDurationMs: next?.durationMs ?? 0,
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

/// Formats seconds as m:ss, or h:mm:ss from one hour up.
String formatDuration(int totalSeconds) {
  final s = totalSeconds < 0 ? 0 : totalSeconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$sec';
  return '$m:$sec';
}
