/// Runs a workout step by step. Timed steps end on the clock, distance
/// steps end when enough distance is covered, so the timeline is built as it
/// goes rather than planned up front.
///
/// For workouts without distance steps the engine produces exactly the cues,
/// metronome windows and snapshots of the static [WorkoutPlan] (tests hold it
/// to that): boundaries of timed steps are computed from the previous
/// boundary, never from when a tick happened to notice them.
library;

import 'run_record.dart';
import 'workout_plan.dart';

/// One step as the engine runs it: prep plus the program's steps.
class EngineSegment {
  const EngineSegment({
    required this.phase,
    this.durationMs = 0,
    this.distanceM,
    this.bpm,
    this.label = '',
  });

  final Phase phase;
  final int durationMs;
  final int? distanceM;
  final int? bpm;
  final String label;

  bool get isDistance => distanceM != null;

  /// Rough length in milliseconds for overall progress: distance steps
  /// count at 6:00/km.
  int get weightMs =>
      isDistance ? distanceM! * WorkoutEngine.assumedMsPerMetre : durationMs;
}

/// What the metronome should do right now.
class MetronomeTarget {
  const MetronomeTarget({
    required this.key,
    required this.bpm,
    required this.phaseMs,
  });

  /// Identifies the step, so a change of step restarts the player.
  final int key;
  final int bpm;

  /// Time since the beat grid's origin, to seek into the loop.
  final int phaseMs;
}

class WorkoutEngine {
  WorkoutEngine(this.program, {this.leadInMs = 0})
    : segments = _buildSegments(program) {
    _firstDistance = segments.indexWhere((s) => s.isDistance);
    _totalWeightMs = segments.fold(0, (t, s) => t + s.weightMs);
  }

  static const assumedMsPerMetre = 360;

  /// Distance thresholds for [DistanceCue.meters].
  static const meterCues = [30, 20, 10];

  /// Seconds-mode beeps are never closer together than this.
  static const minTickGapMs = 700;

  final WorkoutProgram program;
  final List<EngineSegment> segments;

  /// Length of the start signal; the metronome's first beat waits for it.
  final int leadInMs;

  late final int _firstDistance;
  bool _gateReleased = false;
  late final int _totalWeightMs;

  int _index = 0;
  int _segStartMs = 0;
  double _segStartDistance = 0;

  /// Cues at or before this time have been handled.
  int _processedMs = -1;
  bool _started = false;
  bool _finished = false;
  int _segTicks = 0;
  int? _lastTickMs;

  /// Each finished step after prep: index, duration, distance, and whether
  /// it was skipped.
  final List<(int, int, double, bool)> _splits = [];

  bool get finished => _finished;
  int get index => _index;
  bool get hasDistance => _firstDistance >= 0;

  static List<EngineSegment> _buildSegments(WorkoutProgram p) => [
    if (p.prepSec > 0)
      EngineSegment(phase: Phase.prep, durationMs: p.prepSec * 1000),
    for (final s in p.steps.take(Limits.maxSteps))
      if (s.isDistance)
        EngineSegment(
          phase: s.phase,
          distanceM: s.distanceM,
          bpm: s.bpm,
          label: s.label,
        )
      else if (s.durationSec > 0)
        EngineSegment(
          phase: s.phase,
          durationMs: s.durationSec * 1000,
          bpm: s.bpm,
          label: s.label,
        ),
  ];

  Set<int> get bpms => {
    for (final s in segments)
      if (s.bpm != null) s.bpm!,
  };

  // --- GPS gate ---------------------------------------------------------

  /// Elapsed time at which the run holds for GPS: just before the countdown
  /// into the first distance step. Null once released or past it.
  ///
  /// Every step before the first distance step is timed, so its start is
  /// known from where the run is now, also after a skipped step.
  int? get gateMs {
    if (_gateReleased || _firstDistance < 0 || _index >= _firstDistance) {
      return null;
    }
    var start = _segStartMs;
    for (var i = _index; i < _firstDistance; i++) {
      start += segments[i].durationMs;
    }
    final g = start - WorkoutPlan.countdownBeeps * 1000;
    return g < _segStartMs ? _segStartMs : g;
  }

  /// Whether the run must hold at [elapsedMs] (GPS not released yet).
  bool isHeldAt(int elapsedMs) {
    final g = gateMs;
    return g != null && elapsedMs >= g;
  }

  void releaseGate() => _gateReleased = true;

  // --- Advancing ----------------------------------------------------------

  /// Moves the run forward to [elapsedMs] with [distanceM] covered so far and
  /// returns the cues that became due, in order. [speedMps] drives the
  /// seconds-mode countdown of distance steps. With [emit] false the state
  /// advances silently (used when restoring after a restart).
  List<Cue> advance(
    int elapsedMs,
    double distanceM, {
    double speedMps = 0,
    bool emit = true,
  }) {
    final out = <Cue>[];
    if (_finished || segments.isEmpty) return out;
    var t = elapsedMs;
    final g = gateMs;
    if (g != null && t >= g) t = g - 1;
    if (t < 0) return out;

    void add(int at, CueType type) {
      if (emit && at > _processedMs) out.add(Cue(at, type));
    }

    if (!_started) {
      _started = true;
      if (segments.first.phase != Phase.prep) {
        add(0, WorkoutPlan.startCueFor(segments.first.phase));
      }
    }

    while (!_finished) {
      final seg = segments[_index];
      if (!seg.isDistance) {
        final end = _segStartMs + seg.durationMs;
        for (var k = WorkoutPlan.countdownBeeps; k >= 1; k--) {
          final at = end - k * 1000;
          if (at > _segStartMs && at <= t) add(at, CueType.tick);
        }
        if (t < end) break;
        _enterNext(end, distanceM, add);
      } else {
        final remaining = seg.distanceM! - (distanceM - _segStartDistance);
        if (remaining <= 0) {
          _enterNext(t, distanceM, add);
          continue;
        }
        _distanceTicks(seg, remaining, t, speedMps, add);
        break;
      }
    }
    if (t > _processedMs) _processedMs = t;
    return out;
  }

  void _distanceTicks(
    EngineSegment seg,
    double remaining,
    int t,
    double speedMps,
    void Function(int, CueType) add,
  ) {
    switch (program.distanceCue) {
      case DistanceCue.meters:
        // Only thresholds shorter than the step itself.
        final due = meterCues
            .where((m) => m < seg.distanceM!)
            .where((m) => remaining <= m)
            .length;
        while (_segTicks < due) {
          _segTicks++;
          add(t, CueType.tick);
        }
      case DistanceCue.seconds:
        if (speedMps <= 0) return;
        // Not right after the start signal.
        if (t - _segStartMs < 1000) return;
        final predictedSec = remaining / speedMps;
        final due = [3, 2, 1].where((k) => predictedSec <= k).length;
        final last = _lastTickMs;
        if (_segTicks < due && (last == null || t - last >= minTickGapMs)) {
          _segTicks++;
          _lastTickMs = t;
          add(t, CueType.tick);
        }
    }
  }

  void _enterNext(
    int atMs,
    double distanceM,
    void Function(int, CueType) add, {
    bool skipped = false,
  }) {
    if (segments[_index].phase != Phase.prep) {
      _splits.add((
        _index,
        atMs - _segStartMs,
        distanceM - _segStartDistance,
        skipped,
      ));
    }
    _index++;
    _segTicks = 0;
    _lastTickMs = null;
    if (_index >= segments.length) {
      _index = segments.length - 1;
      _finished = true;
      _segStartMs = atMs;
      add(atMs, CueType.finish);
      return;
    }
    _segStartMs = atMs;
    _segStartDistance = distanceM;
    add(atMs, WorkoutPlan.startCueFor(segments[_index].phase));
  }

  /// Ends the current step now and starts the next one, or finishes after
  /// the last. Returns the cues to play. Skipping into the first distance step
  /// also stops waiting for GPS: it is a deliberate start.
  List<Cue> skipStep(int elapsedMs, double distanceM) {
    final out = advance(elapsedMs, distanceM);
    if (_finished || segments.isEmpty) return out;
    final g = gateMs;
    final t = g != null && elapsedMs > g ? g : elapsedMs;
    if (_index + 1 == _firstDistance) _gateReleased = true;
    _enterNext(
      t,
      distanceM,
      (at, type) => out.add(Cue(at, type)),
      skipped: true,
    );
    if (t > _processedMs) _processedMs = t;
    return out;
  }

  /// Ends the step in progress at [elapsedMs] when it is timed and should
  /// already have ended (it was shortened mid-run), so the next step starts
  /// now rather than in the past. Returns the cues to play.
  List<Cue> endIfOver(int elapsedMs, double distanceM) {
    if (_finished || segments.isEmpty) return const [];
    final seg = segments[_index];
    if (seg.isDistance || _segStartMs + seg.durationMs > elapsedMs) {
      return const [];
    }
    final out = <Cue>[];
    _enterNext(elapsedMs, distanceM, (at, type) => out.add(Cue(at, type)));
    if (elapsedMs > _processedMs) _processedMs = elapsedMs;
    return out;
  }

  // --- Metronome ----------------------------------------------------------

  /// The metronome to play at [elapsedMs], or null for silence. Inside a step
  /// with a tempo it starts on the first beat after the start signal and
  /// keeps going until the step ends, through the countdown.
  MetronomeTarget? metronomeAt(int elapsedMs) {
    if (_finished || segments.isEmpty) return null;
    final seg = segments[_index];
    final bpm = seg.bpm;
    if (bpm == null) return null;
    final beat = 60000 / bpm;
    final start = _segStartMs + ((leadInMs / beat).ceil() * beat).round();
    if (elapsedMs < start) return null;
    if (!seg.isDistance && elapsedMs >= _segStartMs + seg.durationMs) {
      return null;
    }
    return MetronomeTarget(key: _index, bpm: bpm, phaseMs: elapsedMs - start);
  }

  // --- Snapshot -----------------------------------------------------------

  WorkoutSnapshot snapshot(
    int elapsedMs, {
    double distanceM = 0,
    double speedMps = 0,
    bool paused = false,
    GpsStatus gps = GpsStatus.off,
  }) {
    final seg = segments[_index];
    final next = _index + 1 < segments.length ? segments[_index + 1] : null;
    final status = _finished
        ? RunStatus.finished
        : isHeldAt(elapsedMs) && !paused
        ? RunStatus.waitingGps
        : paused
        ? RunStatus.paused
        : RunStatus.running;
    final t = _finished ? _segStartMs : elapsedMs;
    final segElapsed = (t - _segStartMs).clamp(0, 1 << 31);
    // Distance is only known while GPS is recording it.
    final tracking = gps != GpsStatus.off;

    int segRemainingMs;
    int segDurationMs;
    int? remainingM;
    double segFraction;
    if (_finished) {
      segRemainingMs = 0;
      segDurationMs = seg.durationMs;
      segFraction = 1;
    } else if (seg.isDistance) {
      final covered = (distanceM - _segStartDistance).clamp(
        0.0,
        seg.distanceM!.toDouble(),
      );
      final left = seg.distanceM! - covered;
      remainingM = left.ceil();
      segFraction = covered / seg.distanceM!;
      segRemainingMs = speedMps > 0 ? (left / speedMps * 1000).round() : 0;
      segDurationMs = 0;
    } else {
      final end = _segStartMs + seg.durationMs;
      segRemainingMs = (end - t).clamp(0, seg.durationMs);
      segDurationMs = seg.durationMs;
      segFraction = seg.durationMs == 0
          ? 1
          : 1 - segRemainingMs / seg.durationMs;
    }

    // Overall progress: what is left of this step plus the steps after it,
    // so steps that ran longer or shorter than planned (skipped, edited
    // mid-run) don't skew it. Exact time for timed workouts, weighted
    // otherwise.
    var doneWeight = 0.0;
    for (var i = 0; i < _index; i++) {
      doneWeight += segments[i].weightMs;
    }
    doneWeight += _finished ? seg.weightMs : seg.weightMs * segFraction;
    final totalRemaining = (_totalWeightMs - doneWeight).round().clamp(
      0,
      _totalWeightMs,
    );

    return WorkoutSnapshot(
      status: status,
      phase: seg.phase,
      label: seg.label,
      bpm: seg.bpm,
      segmentRemainingMs: segRemainingMs,
      segmentDurationMs: segDurationMs,
      totalRemainingMs: _finished ? 0 : totalRemaining,
      totalMs: _totalWeightMs,
      nextPhase: next?.phase,
      nextDurationMs: next?.durationMs ?? 0,
      nextDistanceM: next?.distanceM,
      hasDistance: hasDistance,
      elapsedMs: t,
      segmentElapsedMs: segElapsed,
      segmentRemainingM: remainingM,
      segmentDistanceM: seg.distanceM,
      distanceM: distanceM.floor(),
      paceSecPerKm: speedMps > 0 ? (1000 / speedMps).round() : null,
      gps: gps,
      segmentCoveredM: tracking && !_finished
          ? (distanceM - _segStartDistance).clamp(0, double.infinity).floor()
          : null,
      lastRun: tracking ? _lastRun : null,
    );
  }

  // --- Results ------------------------------------------------------------

  /// Results of the steps so far, plus the step in progress (marked not
  /// completed) when the run is stopped at [elapsedMs]. Distances are left
  /// out when [distanceM] is null (no GPS).
  List<RunSplit> splits({required int elapsedMs, double? distanceM}) {
    final withDistance = distanceM != null;
    final out = [
      for (final (i, ms, m, skipped) in _splits)
        _split(i, ms, m, withDistance: withDistance, completed: !skipped),
    ];
    if (!_finished && segments.isNotEmpty) {
      final seg = segments[_index];
      final ms = elapsedMs - _segStartMs;
      if (seg.phase != Phase.prep && ms >= 1000) {
        out.add(
          _split(
            _index,
            ms,
            (distanceM ?? 0) - _segStartDistance,
            withDistance: withDistance,
            completed: false,
          ),
        );
      }
    }
    return out;
  }

  /// The latest finished run step, with its distance.
  RunSplit? get _lastRun {
    for (final (i, ms, m, skipped) in _splits.reversed) {
      if (segments[i].phase == Phase.work) {
        return _split(i, ms, m, withDistance: true, completed: !skipped);
      }
    }
    return null;
  }

  RunSplit _split(
    int i,
    int ms,
    double metres, {
    required bool withDistance,
    required bool completed,
  }) {
    final seg = segments[i];
    return RunSplit(
      phase: seg.phase,
      label: seg.label,
      targetSec: seg.isDistance ? null : seg.durationMs ~/ 1000,
      targetM: seg.distanceM,
      durationMs: ms,
      distanceM: withDistance ? metres.round().clamp(0, 1 << 31) : null,
      completed: completed,
    );
  }

  // --- Persistence ----------------------------------------------------------

  Map<String, Object?> toJson() => {
    'index': _index,
    'segStartMs': _segStartMs,
    'segStartDistance': _segStartDistance,
    'processedMs': _processedMs,
    'started': _started,
    'finished': _finished,
    'gateReleased': _gateReleased,
    'segTicks': _segTicks,
    'splits': [
      for (final (i, ms, m, skipped) in _splits) [i, ms, m, if (skipped) 1],
    ],
  };

  /// Restores state saved by [toJson]. Returns false if it doesn't fit this
  /// program, in which case the caller fast-forwards from the start.
  bool restore(Object? json) {
    if (json is! Map) return false;
    final index = json['index'];
    final segStart = json['segStartMs'];
    final segDist = json['segStartDistance'];
    final processed = json['processedMs'];
    if (index is! int || index < 0 || index >= segments.length) return false;
    if (segStart is! int || processed is! int || segDist is! num) return false;
    _index = index;
    _segStartMs = segStart;
    _segStartDistance = segDist.toDouble();
    _processedMs = processed;
    _started = json['started'] == true;
    _finished = json['finished'] == true;
    _gateReleased = json['gateReleased'] == true;
    final ticks = json['segTicks'];
    _segTicks = ticks is int ? ticks : 0;
    _splits.clear();
    final splits = json['splits'];
    if (splits is List) {
      for (final s in splits) {
        if (s is List &&
            (s.length == 3 || s.length == 4) &&
            s[0] is int &&
            (s[0] as int) >= 0 &&
            (s[0] as int) < segments.length &&
            s[1] is int &&
            s[2] is num) {
          _splits.add((
            s[0] as int,
            s[1] as int,
            (s[2] as num).toDouble(),
            s.length == 4,
          ));
        }
      }
    }
    return true;
  }
}
