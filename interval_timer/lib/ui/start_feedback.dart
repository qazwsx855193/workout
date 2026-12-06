import 'package:flutter/material.dart';

import '../service/workout_controller.dart';
import '../workout/blocks.dart';

/// Starts [workout]; if it can't start, says why on [messenger] and
/// returns false.
Future<bool> startWorkoutWithFeedback(
  ScaffoldMessengerState messenger,
  WorkoutController controller,
  CustomWorkout workout,
) => startWithFeedback(
  messenger,
  controller,
  () => controller.startWorkout(workout),
);

/// Runs [start]; if the run can't start, says why on [messenger] and
/// returns false.
Future<bool> startWithFeedback(
  ScaffoldMessengerState messenger,
  WorkoutController controller,
  Future<StartProblem?> Function() start,
) async {
  final problem = await start();
  // Nothing from the previous screen should linger over the run.
  if (problem == null || problem == StartProblem.noTracking) {
    messenger.clearSnackBars();
  }
  if (problem == null) return true;
  messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const Key('startProblem'),
        persist: false,
        duration: const Duration(seconds: 5),
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 100),
        content: Text(switch (problem) {
          StartProblem.locationOff => '請先開啟定位',
          StartProblem.locationDenied ||
          StartProblem.locationBlocked => '距離段需要定位權限',
          StartProblem.noTracking => '沒有定位權限，這次不記錄距離',
        }),
        // A plain denial is asked again on the next start; the others need
        // the settings page.
        action: problem == StartProblem.locationDenied
            ? null
            : SnackBarAction(
                label: '設定',
                onPressed: () => controller.openSettingsFor(problem),
              ),
      ),
    );
  return problem == StartProblem.noTracking;
}
