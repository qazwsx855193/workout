import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../workout/workout_plan.dart';

/// Key under which the running workout (config + clock) is persisted, so the
/// service can resume after a system restart.
const workoutStateKey = 'workout_state';

abstract final class TaskCommand {
  static const pause = 'pause';
  static const resume = 'resume';
  static const stop = 'stop';
  static const sync = 'sync';
}

abstract final class TaskMessage {
  static const snapshot = 'snapshot';
  static const stopped = 'stopped';
}

abstract final class NotificationButtonId {
  static const pause = 'pause';
  static const resume = 'resume';
  static const stop = 'stop';
}

String phaseLabel(Phase phase) => switch (phase) {
      Phase.prep => '預備',
      Phase.work => '跑步',
      Phase.rest => '休息',
    };

String setLabel(WorkoutSnapshot s) => '第 ${s.set} / ${s.sets} 組';

String notificationTitle(WorkoutSnapshot s) {
  if (s.status == RunStatus.finished) return '完成';
  if (s.phase == Phase.prep) return phaseLabel(s.phase);
  return '${phaseLabel(s.phase)}・${setLabel(s)}';
}

String notificationText(WorkoutSnapshot s) {
  final total = formatDuration(s.totalMs ~/ 1000);
  return switch (s.status) {
    RunStatus.finished => '${s.sets} 組・$total',
    RunStatus.paused =>
      '已暫停・全程剩 ${formatDuration(s.totalRemainingSec)}',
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
      RunStatus.running => const [
          NotificationButton(id: NotificationButtonId.pause, text: '暫停'),
          NotificationButton(id: NotificationButtonId.stop, text: '結束'),
        ],
    };
