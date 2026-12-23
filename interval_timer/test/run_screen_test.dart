import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/ui/palette.dart';
import 'package:interval_timer/ui/run_screen.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/workout_plan.dart';

Future<WorkoutController> pumpRun(WidgetTester tester) async {
  final controller = WorkoutController();
  controller.debugSnapshot = WorkoutPlan(
    basicIntervalProgram(WorkoutConfig.defaults),
  ).snapshotAt(20000);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: ListenableBuilder(
        listenable: controller,
        builder: (_, _) => RunScreen(controller: controller),
      ),
    ),
  );
  return controller;
}

void main() {
  testWidgets('screen stays off by default and a tap stops', (tester) async {
    final controller = await pumpRun(tester);
    expect(controller.keepScreenOn, isFalse);
    expect(find.text('長按按鈕操作'), findsNothing);

    await tester.tap(find.byKey(const Key('stopButton')));
    await tester.pumpAndSettle();
    expect(find.text('結束這次訓練？'), findsOneWidget);
  });

  testWidgets('keep-screen-on needs long presses', (tester) async {
    final controller = await pumpRun(tester);

    await tester.tap(find.byKey(const Key('keepScreenOn')));
    await tester.pumpAndSettle();
    expect(controller.keepScreenOn, isTrue);
    expect(find.text('長按按鈕操作'), findsOneWidget);

    await tester.tap(find.byKey(const Key('stopButton')));
    await tester.pumpAndSettle();
    expect(find.text('結束這次訓練？'), findsNothing);

    await tester.longPress(find.byKey(const Key('stopButton')));
    await tester.pumpAndSettle();
    expect(find.text('結束這次訓練？'), findsOneWidget);
  });

  testWidgets('editing the run needs a long press while the screen is kept '
      'on', (tester) async {
    final controller = await pumpRun(tester);
    // No run in the service here, so opening it ends in a note instead.
    const note = '這次的課表無法調整';

    await tester.tap(find.byKey(const Key('liveEdit')));
    await tester.pumpAndSettle();
    expect(find.text(note), findsOneWidget);
    ScaffoldMessenger.of(
      tester.element(find.byType(RunScreen)),
    ).removeCurrentSnackBar();
    await tester.pumpAndSettle();

    controller.setKeepScreenOn(true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('liveEdit')));
    await tester.pumpAndSettle();
    expect(find.text(note), findsNothing);

    await tester.longPress(find.byKey(const Key('liveEdit')));
    await tester.pumpAndSettle();
    expect(find.text(note), findsOneWidget);
  });
}
