import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/workout_plan.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('rest metronome round-trips and defaults off for old data', () {
    const c = WorkoutConfig(
      prepSec: 10,
      workSec: 90,
      restSec: 60,
      sets: 4,
      metronomeOn: true,
      bpm: 172,
      restMetronomeOn: true,
      restBpm: 140,
    );
    expect(WorkoutConfig.fromJson(c.toJson()), c);

    final old = WorkoutConfig.fromJson({
      'prepSec': 10,
      'workSec': 90,
      'restSec': 60,
      'sets': 4,
      'metronomeOn': true,
      'bpm': 172,
    });
    expect(old.restMetronomeOn, isFalse);
    expect(old.restBpm, Limits.defaultRestBpm);
    expect(old.bpm, 172);
  });

  test('basic interval gives run and rest their own tempo', () {
    const base = WorkoutConfig(prepSec: 0, workSec: 60, restSec: 30, sets: 2);
    List<int?> bpms(WorkoutConfig c) => [
      for (final s in flattenBlocks(basicIntervalBlocks(c))) s.bpm,
    ];

    expect(bpms(base), [null, null, null]);
    expect(bpms(base.copyWith(metronomeOn: true, bpm: 170)), [170, null, 170]);
    expect(bpms(base.copyWith(restMetronomeOn: true, restBpm: 140)), [
      null,
      140,
      null,
    ]);
    expect(
      bpms(
        base.copyWith(
          metronomeOn: true,
          bpm: 170,
          restMetronomeOn: true,
          restBpm: 140,
        ),
      ),
      [170, 140, 170],
    );
  });

  test('saving the basic interval as a workout keeps the same plan', () {
    final controller = WorkoutController();
    controller.updateConfig(
      WorkoutConfig.defaults.copyWith(
        metronomeOn: true,
        bpm: 168,
        restMetronomeOn: true,
        restBpm: 145,
      ),
    );
    final w = controller.saveConfigAsWorkout();
    expect(w.name, '1:30 × 8');
    expect(w.prepSec, controller.config.prepSec);
    expect(w.totalSec, controller.config.totalSec);

    final saved = flattenBlocks(w.blocks);
    final basic = flattenBlocks(basicIntervalBlocks(controller.config));
    expect(
      saved.map((s) => (s.phase, s.durationSec, s.bpm)).toList(),
      basic.map((s) => (s.phase, s.durationSec, s.bpm)).toList(),
    );

    // Saved blocks get their own ids, and a second save gets a new name.
    expect(w.blocks.single.id, isNot('basic'));
    expect(controller.saveConfigAsWorkout().name, '1:30 × 8 (2)');
  });

  test('track distance round-trips, defaults on and reaches the program', () {
    final c = WorkoutConfig.defaults.copyWith(trackDistance: false);
    expect(WorkoutConfig.fromJson(c.toJson()), c);
    expect(c, isNot(WorkoutConfig.defaults));
    expect(WorkoutConfig.fromJson({'prepSec': 10}).trackDistance, isTrue);
    expect(
      WorkoutConfig.fromJson({'trackDistance': 'yes'}).trackDistance,
      isTrue,
    );

    expect(basicIntervalProgram(c).usesGps, isFalse);
    final program = basicIntervalProgram(WorkoutConfig.defaults);
    expect(program.trackDistance, isTrue);
    expect(program.hasDistance, isFalse);
    expect(program.usesGps, isTrue);
  });

  test('saving the basic interval as a workout keeps track distance', () {
    final controller = WorkoutController();
    expect(controller.saveConfigAsWorkout().trackDistance, isTrue);
    controller.updateConfig(controller.config.copyWith(trackDistance: false));
    expect(controller.saveConfigAsWorkout().trackDistance, isFalse);
  });

  test('saved settings get distance recording turned on, only once', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('flutter_foreground_task/methods');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final workout = CustomWorkout.starter(
      name: '課表 6',
    ).copyWith(trackDistance: false);
    SharedPreferences.setMockInitialValues({
      'config': jsonEncode(
        WorkoutConfig.defaults.copyWith(sets: 5, trackDistance: false).toJson(),
      ),
      'workouts': jsonEncode([workout.toJson()]),
    });

    final first = WorkoutController();
    await first.init();
    expect(first.config.sets, 5);
    expect(first.config.trackDistance, isTrue);
    expect(first.workouts.single.name, '課表 6');
    expect(first.workouts.single.trackDistance, isTrue);

    // Switched off by hand: stays off after a restart.
    first.updateConfig(first.config.copyWith(trackDistance: false));
    first.updateWorkout(first.workouts.single.copyWith(trackDistance: false));
    final second = WorkoutController();
    await second.init();
    expect(second.config.trackDistance, isFalse);
    expect(second.workouts.single.trackDistance, isFalse);
  });
}
