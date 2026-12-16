import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/ui/editor_screen.dart';
import 'package:interval_timer/ui/palette.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/workout_plan.dart';

Future<(WorkoutController, String)> pumpEditor(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);

  final controller = WorkoutController();
  final id = controller.addWorkout().id;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: WorkoutEditorScreen(controller: controller, workoutId: id),
    ),
  );
  return (controller, id);
}

String totalText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('editorTotal'))).data!;

void main() {
  testWidgets('adding a step at the root extends the workout', (tester) async {
    final (controller, id) = await pumpEditor(tester);
    final before = controller.workoutById(id)!.blocks.length;

    final addStep = find.text('單段').last;
    await tester.ensureVisible(addStep);
    await tester.tap(addStep);
    await tester.pumpAndSettle();

    expect(controller.workoutById(id)!.blocks.length, before + 1);
    expect(controller.workoutById(id)!.blocks.last, isA<StepBlock>());
  });

  testWidgets('pyramid preview follows the settings and inserts steps', (
    tester,
  ) async {
    final (controller, id) = await pumpEditor(tester);
    final before = controller.workoutById(id)!.stepCount;

    final addPyramid = find.text('金字塔').last;
    await tester.ensureVisible(addPyramid);
    await tester.tap(addPyramid);
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('pyramidPreview'))).data,
      '1:00 → 2:00 → 3:00 → 2:00 → 1:00',
    );

    await tester.tap(find.text('加入'));
    await tester.pumpAndSettle();
    // Five runs and four rests between them.
    expect(controller.workoutById(id)!.stepCount, before + 9);
  });

  testWidgets('deleting the workout returns and removes it', (tester) async {
    final (controller, id) = await pumpEditor(tester);

    await tester.tap(find.byKey(const Key('workoutMenu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除課表'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '刪除'));
    await tester.pumpAndSettle();

    expect(controller.workoutById(id), isNull);
  });

  testWidgets('swipe left deletes a step, undo restores it', (tester) async {
    final (controller, id) = await pumpEditor(tester);
    final before = controller.workoutById(id)!.blocks.length;

    await tester.drag(find.text('熱身'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('swipeDelete')));
    await tester.pumpAndSettle();
    expect(controller.workoutById(id)!.blocks.length, before - 1);
    expect(find.text('已刪除「熱身」'), findsOneWidget);

    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();
    final blocks = controller.workoutById(id)!.blocks;
    expect(blocks.length, before);
    expect((blocks.first as StepBlock).phase.name, 'warmup');
  });

  testWidgets('swiping a step inside a repeat deletes only that step', (
    tester,
  ) async {
    final (controller, id) = await pumpEditor(tester);

    await tester.drag(find.text('休息'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('swipeDelete')));
    await tester.pumpAndSettle();

    final repeat = controller.workoutById(id)!.blocks[1] as RepeatBlock;
    expect(repeat.children, hasLength(1));
    expect(find.text('已刪除「休息」'), findsOneWidget);
  });

  testWidgets('a step switches to distance and back', (tester) async {
    final (controller, id) = await pumpEditor(tester);
    expect(find.byKey(const Key('distanceCue')), findsNothing);

    await tester.tap(find.text('跑步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('距離'));
    await tester.pumpAndSettle();

    StepBlock run() =>
        (controller.workoutById(id)!.blocks[1] as RepeatBlock).children.first
            as StepBlock;
    expect(run().meters, 400);
    expect(find.byKey(const Key('stepDistance')), findsOneWidget);

    // + steps by 50 m.
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('stepDistance')),
        matching: find.byIcon(Icons.add),
      ),
    );
    await tester.pumpAndSettle();
    expect(run().meters, 450);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('450 m'), findsOneWidget);
    // Prep, warm-up, 4 rests, cool-down + 4 × 450 m.
    expect(
      tester.widget<Text>(find.byKey(const Key('editorTotal'))).data,
      '1.8 km + 19:10',
    );
    expect(find.text('總量'), findsOneWidget);

    // The countdown choice appears once there is a distance step.
    await tester.ensureVisible(find.byKey(const Key('distanceCue')));
    await tester.tap(find.text('30/20/10 m'));
    await tester.pumpAndSettle();
    expect(controller.workoutById(id)!.distanceCue, DistanceCue.meters);

    // Back to time keeps the old duration.
    await tester.tap(find.text('450 m'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('時間').last);
    await tester.pumpAndSettle();
    expect(run().meters, isNull);
    expect(run().sec, 90);
  });

  testWidgets('track distance is offered only without distance steps', (
    tester,
  ) async {
    final (controller, id) = await pumpEditor(tester);
    expect(controller.workoutById(id)!.trackDistance, isTrue);
    await tester.ensureVisible(find.byKey(const Key('trackDistance')));
    await tester.tap(find.byKey(const Key('trackDistance')));
    await tester.pumpAndSettle();
    expect(controller.workoutById(id)!.trackDistance, isFalse);

    await tester.tap(find.text('跑步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('距離'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trackDistance')), findsNothing);
    expect(find.byKey(const Key('distanceCue')), findsOneWidget);
  });
}
