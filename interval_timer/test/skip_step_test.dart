import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/protocol.dart';
import 'package:interval_timer/workout/workout_engine.dart';
import 'package:interval_timer/workout/workout_plan.dart';

const timed = WorkoutProgram(
  name: 't',
  prepSec: 5,
  steps: [
    PlannedStep(phase: Phase.work, durationSec: 30),
    PlannedStep(phase: Phase.rest, durationSec: 20),
    PlannedStep(phase: Phase.work, durationSec: 30),
  ],
);

const withDistance = WorkoutProgram(
  name: 'd',
  prepSec: 10,
  steps: [
    PlannedStep(phase: Phase.warmup, durationSec: 60),
    PlannedStep(phase: Phase.work, durationSec: 0, distanceM: 400),
    PlannedStep(phase: Phase.rest, durationSec: 60),
  ],
);

List<Cue> runUntil(WorkoutEngine e, int from, int to, [double d = 0]) => [
  for (var t = from; t <= to; t += 50) ...e.advance(t, d),
];

void main() {
  test('skipping a timed step starts the next one right away', () {
    final e = WorkoutEngine(timed);
    runUntil(e, 0, 15000); // 10 s into the first run
    final cues = e.skipStep(15000, 0);
    expect(cues.map((c) => (c.atMs, c.type)), [(15000, CueType.rest)]);
    // The rest now ends 20 s after the skip, with its countdown.
    final after = runUntil(e, 15050, 36000);
    expect(after.map((c) => (c.atMs, c.type)), [
      (32000, CueType.tick),
      (33000, CueType.tick),
      (34000, CueType.tick),
      (35000, CueType.work),
    ]);
    final splits = e.splits(elapsedMs: 36000);
    expect(splits.first.durationMs, 10000);
    expect(splits.first.completed, isFalse);
    expect(splits[1].completed, isTrue);
  });

  test('skipping the last step finishes', () {
    final e = WorkoutEngine(timed);
    runUntil(e, 0, 60000);
    final cues = e.skipStep(60000, 0);
    expect(cues.last.type, CueType.finish);
    expect(e.finished, isTrue);
    expect(e.skipStep(60500, 0), isEmpty);
  });

  test('a skip never replays a cue on the next tick', () {
    final e = WorkoutEngine(timed);
    runUntil(e, 0, 15000);
    e.skipStep(15000, 0);
    expect(e.advance(15000, 0), isEmpty);
  });

  test('skipping earlier steps moves the GPS hold earlier', () {
    final e = WorkoutEngine(withDistance);
    expect(e.gateMs, 67000); // 10 s prep + 60 s warm-up - 3 s
    runUntil(e, 0, 2000);
    e.skipStep(2000, 0); // skip prep
    expect(e.gateMs, 59000);
    expect(e.isHeldAt(58000), isFalse);
    expect(e.isHeldAt(59000), isTrue);
  });

  test('skipping into the first distance step stops waiting for GPS', () {
    final e = WorkoutEngine(withDistance);
    runUntil(e, 0, 20000);
    final cues = e.skipStep(20000, 0); // skip warm-up
    expect(cues.single.type, CueType.work);
    expect(e.gateMs, isNull);
    expect(e.isHeldAt(30000), isFalse);
    expect(e.snapshot(20000).segmentDistanceM, 400);
  });

  test('a skipped distance step keeps what was run', () {
    final e = WorkoutEngine(withDistance)..releaseGate();
    runUntil(e, 0, 70000);
    runUntil(e, 70050, 100000, 120);
    e.skipStep(100000, 120);
    final split = e.splits(elapsedMs: 100000, distanceM: 120)[1];
    expect(split.targetM, 400);
    expect(split.distanceM, 120);
    expect(split.completed, isFalse);
    expect(split.durationMs, 30000);

    // Survives a restart.
    final r = WorkoutEngine(withDistance)..restore(e.toJson());
    expect(r.splits(elapsedMs: 100000, distanceM: 120)[1].completed, isFalse);
  });

  test('the notification offers the skip only while running', () {
    final e = WorkoutEngine(timed);
    final running = e.snapshot(1000);
    expect(notificationButtons(running).map((b) => b.id), [
      NotificationButtonId.pause,
      NotificationButtonId.skipStep,
      NotificationButtonId.stop,
    ]);
    final paused = e.snapshot(1000, paused: true);
    expect(
      notificationButtons(paused).map((b) => b.id),
      isNot(contains(NotificationButtonId.skipStep)),
    );
  });
}
