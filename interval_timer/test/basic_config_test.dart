import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/workout_plan.dart';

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

  test('track distance round-trips, defaults off and reaches the program', () {
    final c = WorkoutConfig.defaults.copyWith(trackDistance: true);
    expect(WorkoutConfig.fromJson(c.toJson()), c);
    expect(c, isNot(WorkoutConfig.defaults));
    expect(WorkoutConfig.fromJson({'prepSec': 10}).trackDistance, isFalse);
    expect(
      WorkoutConfig.fromJson({'trackDistance': 'yes'}).trackDistance,
      isFalse,
    );

    expect(basicIntervalProgram(WorkoutConfig.defaults).usesGps, isFalse);
    final program = basicIntervalProgram(c);
    expect(program.trackDistance, isTrue);
    expect(program.hasDistance, isFalse);
    expect(program.usesGps, isTrue);
  });

  test('saving the basic interval as a workout keeps track distance', () {
    final controller = WorkoutController();
    expect(controller.saveConfigAsWorkout().trackDistance, isFalse);
    controller.updateConfig(controller.config.copyWith(trackDistance: true));
    expect(controller.saveConfigAsWorkout().trackDistance, isTrue);
  });
}
