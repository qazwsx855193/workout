/// Everything worth keeping when changing phones, as one JSON document:
/// the basic interval settings, saved workouts and run history. Used for
/// file export and import, and meant to be reused for cloud backup.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'blocks.dart';
import 'run_record.dart';
import 'workout_plan.dart';

class AppBackup {
  const AppBackup({
    required this.exportedAtMs,
    required this.config,
    required this.workouts,
    required this.history,
  });

  static const format = 'interval_timer_backup';
  static const version = 1;

  /// Larger files are refused before parsing.
  static const maxBytes = 5 * 1024 * 1024;

  final int exportedAtMs;
  final WorkoutConfig config;
  final List<CustomWorkout> workouts;
  final List<RunRecord> history;

  Map<String, Object?> toJson() => {
    'format': format,
    'version': version,
    'exportedAt': exportedAtMs,
    'config': config.toJson(),
    'workouts': [for (final w in workouts) w.toJson()],
    'history': [for (final r in history) r.toJson()],
  };

  Uint8List encode() => utf8.encode(jsonEncode(toJson()));

  /// Reads a backup file: null when it is too large, not JSON, or not a
  /// backup this version understands.
  static AppBackup? decode(
    List<int> bytes, {
    required int maxWorkouts,
    required int maxHistory,
  }) {
    if (bytes.length > maxBytes) return null;
    try {
      return fromJson(
        jsonDecode(utf8.decode(bytes)),
        maxWorkouts: maxWorkouts,
        maxHistory: maxHistory,
      );
    } catch (_) {
      // Not UTF-8 or not JSON, or nested too deeply to parse.
      return null;
    }
  }

  /// Parses an untrusted document. Null when it isn't a backup of this app
  /// or comes from a newer version; malformed entries are skipped.
  static AppBackup? fromJson(
    Object? json, {
    required int maxWorkouts,
    required int maxHistory,
  }) {
    if (json is! Map || json['format'] != format) return null;
    final v = json['version'];
    if (v is! int || v < 1 || v > version) return null;
    final at = json['exportedAt'];
    final workouts = json['workouts'];
    final history = json['history'];
    return AppBackup(
      exportedAtMs: at is int ? at : 0,
      config: WorkoutConfig.fromJson(json['config']),
      workouts: [
        if (workouts is List)
          for (final w in workouts.take(maxWorkouts)) ?_workoutFromJson(w),
      ],
      history: [
        if (history is List)
          for (final r in history.take(maxHistory)) ?RunRecord.fromJson(r),
      ],
    );
  }
}

/// A workout from a backup, which must carry its id (to be matched on the
/// next import rather than added again) and some steps.
CustomWorkout? _workoutFromJson(Object? json) {
  if (json is! Map) return null;
  final id = json['id'];
  if (id is! String || id.isEmpty) return null;
  final w = CustomWorkout.fromJson(json);
  return w == null || w.blocks.isEmpty ? null : w;
}

/// The result of merging a backup into what is on the phone.
class BackupMerge {
  const BackupMerge({
    required this.workouts,
    required this.history,
    required this.workoutsAdded,
    required this.workoutsUpdated,
    required this.workoutsSkipped,
    required this.runsAdded,
  });

  final List<CustomWorkout> workouts;
  final List<RunRecord> history;
  final int workoutsAdded;
  final int workoutsUpdated;

  /// New workouts left out because the list was full.
  final int workoutsSkipped;
  final int runsAdded;
}

/// Merges [incoming] into [workouts] and [history]; nothing is deleted.
/// - A workout with the same id takes the backup's version; new ones are
///   added after the current ones, up to [maxWorkouts].
/// - Runs are matched by id and never change, so only new ones are added;
///   the history is kept newest first, up to [maxHistory].
BackupMerge mergeBackup({
  required List<CustomWorkout> workouts,
  required List<RunRecord> history,
  required AppBackup incoming,
  required int maxWorkouts,
  required int maxHistory,
}) {
  final merged = [...workouts];
  var added = 0, updated = 0, skipped = 0;
  for (final w in incoming.workouts) {
    final i = merged.indexWhere((m) => m.id == w.id);
    if (i >= 0) {
      if (_sameJson(merged[i].toJson(), w.toJson())) continue;
      merged[i] = w;
      updated++;
    } else if (merged.length < maxWorkouts) {
      merged.add(w);
      added++;
    } else {
      skipped++;
    }
  }

  final ids = {for (final r in history) r.id};
  final newIds = {
    for (final r in incoming.history)
      if (!ids.contains(r.id)) r.id,
  };
  final kept = joinHistory(history, incoming.history, maxHistory);

  return BackupMerge(
    workouts: merged,
    history: kept,
    workoutsAdded: added,
    workoutsUpdated: updated,
    workoutsSkipped: skipped,
    runsAdded: kept.where((r) => newIds.contains(r.id)).length,
  );
}

/// Runs from both lists, each once (the first list's copy wins), newest
/// first, at most [max].
List<RunRecord> joinHistory(List<RunRecord> a, List<RunRecord> b, int max) {
  final ids = <String>{};
  final runs = [
    for (final r in [...a, ...b])
      if (ids.add(r.id)) r,
  ]..sort((x, y) => y.startedAtMs.compareTo(x.startedAtMs));
  return runs.length > max ? runs.sublist(0, max) : runs;
}

bool _sameJson(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !_sameJson(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
