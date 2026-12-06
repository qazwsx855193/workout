import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/ui/palette.dart';
import 'package:interval_timer/ui/setup_screen.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/templates.dart';
import 'package:interval_timer/workout/workout_plan.dart';

List<int?> runMetres(CustomWorkout w) => [
  for (final s in flattenBlocks(w.blocks))
    if (s.phase == Phase.work) s.distanceM,
];

void main() {
  test('every template runs and has the advertised structure', () {
    for (final t in workoutTemplates) {
      final w = t.build();
      expect(w.canRun, isTrue, reason: t.name);
      expect(w.name, t.name);
    }
    WorkoutTemplate named(String n) =>
        workoutTemplates.firstWhere((t) => t.name == n);
    expect(runMetres(named('400 m × 8').build()), List.filled(8, 400));
    expect(runMetres(named('距離金字塔').build()), [
      200,
      400,
      600,
      800,
      600,
      400,
      200,
    ]);
    final fartlek = named('1 分快 1 分慢 × 10').build();
    expect(fartlek.hasDistance, isFalse);
    expect(fartlek.trackDistance, isTrue);
    expect(named('節奏跑').build().totalText, '3 km + 20:10');
  });

  test('each build is a fresh copy', () {
    final t = workoutTemplates.first;
    final a = t.build();
    final b = t.build();
    expect(a.id, isNot(b.id));
    expect(a.blocks.first.id, isNot(b.blocks.first.id));
  });

  testWidgets('templates fold open, run as a draft, and save on request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final controller = WorkoutController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ListenableBuilder(
          listenable: controller,
          builder: (_, _) => SetupScreen(controller: controller),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('tabWorkouts')));
    await tester.pumpAndSettle();
    expect(find.text('預設課表'), findsOneWidget);
    expect(find.text('400 m × 8'), findsNothing);

    await tester.tap(find.byKey(const Key('templatesHeader')));
    await tester.pumpAndSettle();
    expect(find.text('400 m × 8'), findsOneWidget);
    expect(find.text('節奏跑'), findsOneWidget);

    await tester.tap(find.text('400 m × 8'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('saveTemplate')), findsOneWidget);
    expect(find.text('× 8'), findsOneWidget);

    // Adjusting the draft doesn't save anything.
    await tester.tap(
      find.descendant(
        of: find
            .ancestor(of: find.text('× 8'), matching: find.byType(Row))
            .first,
        matching: find.byIcon(Icons.remove),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('× 7'), findsOneWidget);
    expect(controller.workouts, isEmpty);

    // Leaving drops the changes: the template opens as it was.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('400 m × 8'));
    await tester.pumpAndSettle();
    expect(find.text('× 8'), findsOneWidget);

    await tester.tap(find.byKey(const Key('saveTemplate')));
    await tester.pumpAndSettle();
    // The template's name is offered.
    await tester.tap(find.byKey(const Key('saveName')));
    await tester.pumpAndSettle();
    expect(controller.workouts.map((w) => w.name), ['400 m × 8']);
    expect(find.text('已存成「400 m × 8」'), findsOneWidget);
    // Now editing the saved workout.
    expect(find.byKey(const Key('workoutMenu')), findsOneWidget);
    expect(find.byKey(const Key('saveTemplate')), findsNothing);
  });
}
