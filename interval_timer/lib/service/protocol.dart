import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../workout/workout_plan.dart';

/// Key under which the running workout (program, clock, progress) is
/// persisted, so the service can resume after a system restart.
const workoutStateKey = 'workout_state';

/// Prefix of the keys under which the service leaves finished runs for the
/// app to move into its history.
const runRecordKeyPrefix = 'run_record_';

/// Stopped runs shorter than this are not kept.
const minRecordMs = 30000;

abstract final class TaskCommand {
  static const pause = 'pause';
  static const resume = 'resume';
  static const stop = 'stop';
  static const sync = 'sync';

  /// Starts the distance step without waiting for a GPS fix.
  static const skipGps = 'skipGps';

  /// Ends the current step and starts the next.
  static const skipStep = 'skipStep';

  /// Replaces what is left of the workout; sent with the new blocks under
  /// `blocks`.
  static const edit = 'edit';
}

abstract final class TaskMessage {
  static const snapshot = 'snapshot';
  static const stopped = 'stopped';

  /// A run record was left under [runRecordKeyPrefix].
  static const record = 'record';
}

abstract final class NotificationButtonId {
  static const pause = 'pause';
  static const resume = 'resume';
  static const stop = 'stop';
  static const skipGps = 'skipGps';
  static const skipStep = 'skipStep';
}

String phaseLabel(Phase phase) => switch (phase) {
  Phase.prep => '預備',
  Phase.warmup => '熱身',
  Phase.work => '跑步',
  Phase.rest => '休息',
  Phase.cooldown => '緩和',
};

String notificationTitle(WorkoutSnapshot s) {
  if (s.status == RunStatus.finished) return '完成';
  if (s.status == RunStatus.waitingGps) return '等待 GPS';
  if (s.label.isEmpty) return phaseLabel(s.phase);
  return '${phaseLabel(s.phase)}・${s.label}';
}

/// What is left of the current step: metres for distance steps.
String segmentLeftText(WorkoutSnapshot s) => s.inDistanceStep
    ? formatDistance(s.segmentRemainingM ?? 0)
    : formatDuration(s.segmentRemainingSec);

/// "配速 7'19"", or "配速 --" without a usable reading.
String paceText(int? secPerKm) =>
    '配速 ${secPerKm == null ? '--' : formatPace(secPerKm)}';

/// While resting, how the run step before went: "410 m・配速 7'19"". Null
/// at other times, before the first run step, or without GPS.
String? lastRunText(WorkoutSnapshot s) {
  final run = s.lastRun;
  if (run == null || run.distanceM == null || s.phase != Phase.rest) {
    return null;
  }
  if (s.status != RunStatus.running && s.status != RunStatus.paused) {
    return null;
  }
  return '${formatDistance(run.distanceM!)}・${paceText(run.paceSecPerKm)}';
}

String notificationText(WorkoutSnapshot s) {
  final lastRun = lastRunText(s);
  if (lastRun != null && s.status == RunStatus.running) {
    return '剩 ${segmentLeftText(s)}・上一段 $lastRun';
  }
  if (s.hasDistance) {
    final done = '已跑 ${formatDistance(s.distanceM)}';
    return switch (s.status) {
      RunStatus.finished =>
        '${formatDistance(s.distanceM)}・${formatDuration(s.elapsedMs ~/ 1000)}',
      RunStatus.paused => '已暫停・$done',
      RunStatus.waitingGps => '定位中，也可以直接開始',
      RunStatus.running => '剩 ${segmentLeftText(s)}・$done',
    };
  }
  final total = formatDuration(s.totalMs ~/ 1000);
  return switch (s.status) {
    RunStatus.finished => '全程 $total',
    RunStatus.paused => '已暫停・全程剩 ${formatDuration(s.totalRemainingSec)}',
    RunStatus.waitingGps => '定位中',
    RunStatus.running =>
      '剩 ${formatDuration(s.segmentRemainingSec)}・全程剩 ${formatDuration(s.totalRemainingSec)}',
  };
}

List<NotificationButton> notificationButtons(WorkoutSnapshot s) =>
    switch (s.status) {
      RunStatus.finished => const [],
      RunStatus.paused => const [
        NotificationButton(id: NotificationButtonId.resume, text: '繼續'),
        NotificationButton(id: NotificationButtonId.stop, text: '結束'),
      ],
      RunStatus.waitingGps => const [
        NotificationButton(id: NotificationButtonId.skipGps, text: '直接開始'),
        NotificationButton(id: NotificationButtonId.stop, text: '結束'),
      ],
      RunStatus.running => const [
        NotificationButton(id: NotificationButtonId.pause, text: '暫停'),
        NotificationButton(id: NotificationButtonId.skipStep, text: '下一段'),
        NotificationButton(id: NotificationButtonId.stop, text: '結束'),
      ],
    };
