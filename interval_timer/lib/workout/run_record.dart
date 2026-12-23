/// A finished (or stopped) run as kept in the history: totals plus the
/// result of every step.
library;

import 'workout_plan.dart';

/// How one step actually went.
class RunSplit {
  const RunSplit({
    required this.phase,
    this.label = '',
    this.targetSec,
    this.targetM,
    required this.durationMs,
    this.distanceM,
    this.completed = true,
  });

  final Phase phase;
  final String label;

  /// The planned length: one of these is set.
  final int? targetSec;
  final int? targetM;

  /// Time spent in the step, pauses excluded.
  final int durationMs;

  /// Distance covered, or null when GPS wasn't used.
  final int? distanceM;

  /// False for the step the run was stopped in.
  final bool completed;

  bool get isDistance => targetM != null;

  /// Seconds per kilometre, or null without a usable distance.
  int? get paceSecPerKm {
    final m = distanceM;
    if (m == null || m < 10 || durationMs <= 0) return null;
    return (durationMs / m).round();
  }

  Map<String, Object?> toJson() => {
    'p': phase.name,
    if (label.isNotEmpty) 'l': label,
    'ts': ?targetSec,
    'tm': ?targetM,
    'd': durationMs,
    'm': ?distanceM,
    if (!completed) 'c': false,
  };

  static RunSplit? fromJson(Object? json) {
    if (json is! Map) return null;
    final phase = Phase.values.asNameMap()[json['p']];
    final d = json['d'];
    if (phase == null || d is! int || d < 0) return null;
    final l = json['l'];
    final ts = json['ts'];
    final tm = json['tm'];
    final m = json['m'];
    return RunSplit(
      phase: phase,
      label: l is String ? l : '',
      targetSec: ts is int ? ts : null,
      targetM: tm is int ? tm : null,
      durationMs: d,
      distanceM: m is int && m >= 0 ? m : null,
      completed: json['c'] != false,
    );
  }
}

class RunRecord {
  const RunRecord({
    required this.id,
    required this.startedAtMs,
    required this.name,
    required this.finished,
    required this.durationMs,
    this.distanceM,
    this.splits = const [],
  });

  /// Unique per run; also the start time in milliseconds since epoch.
  final String id;
  final int startedAtMs;
  final String name;

  /// False when the run was stopped before the end.
  final bool finished;

  /// Active time, pauses excluded.
  final int durationMs;

  /// Total distance, or null when GPS wasn't used.
  final int? distanceM;
  final List<RunSplit> splits;

  RunRecord withName(String name) => RunRecord(
    id: id,
    startedAtMs: startedAtMs,
    name: name,
    finished: finished,
    durationMs: durationMs,
    distanceM: distanceM,
    splits: splits,
  );

  bool get hasDistance => distanceM != null;

  /// The run steps, the ones worth comparing.
  List<RunSplit> get runs => [
    for (final s in splits)
      if (s.phase == Phase.work) s,
  ];

  Map<String, Object?> toJson() => {
    'id': id,
    'at': startedAtMs,
    'name': name,
    'finished': finished,
    'd': durationMs,
    'm': ?distanceM,
    'splits': [for (final s in splits) s.toJson()],
  };

  /// Parses untrusted stored data; null when it isn't a record.
  static RunRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final at = json['at'];
    final d = json['d'];
    if (id is! String || id.isEmpty || at is! int || d is! int) return null;
    final name = json['name'];
    final m = json['m'];
    final rawSplits = json['splits'];
    return RunRecord(
      id: id,
      startedAtMs: at,
      name: name is String ? name : '',
      finished: json['finished'] == true,
      durationMs: d < 0 ? 0 : d,
      distanceM: m is int && m >= 0 ? m : null,
      splits: [
        if (rawSplits is List)
          for (final s in rawSplits.take(Limits.maxSteps))
            ?RunSplit.fromJson(s),
      ],
    );
  }
}

const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

/// "12/6 週日 20:01".
String formatRunDate(int msSinceEpoch) {
  final t = DateTime.fromMillisecondsSinceEpoch(msSinceEpoch);
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return '${t.month}/${t.day} 週${_weekdays[t.weekday - 1]} $hh:$mm';
}

/// "2026/12/6 下午8:01", with the year, for screenshots kept elsewhere.
String formatRunDateFull(int msSinceEpoch) {
  final t = DateTime.fromMillisecondsSinceEpoch(msSinceEpoch);
  final half = t.hour < 12 ? '上午' : '下午';
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final mm = t.minute.toString().padLeft(2, '0');
  return '${t.year}/${t.month}/${t.day} $half$hour:$mm';
}
