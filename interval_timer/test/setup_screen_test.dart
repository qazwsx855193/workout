import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/ui/controls.dart';
import 'package:interval_timer/ui/palette.dart';
import 'package:interval_timer/ui/setup_screen.dart';

Future<WorkoutController> pumpSetup(WidgetTester tester) async {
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
  return controller;
}

/// The "+" button of the setting row labelled [label].
Finder plusOf(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(SettingRow)),
  matching: find.byIcon(Icons.add),
);

void main() {
  testWidgets('total updates when sets change', (tester) async {
    final controller = await pumpSetup(tester);

    // Defaults: 0:10 prep + 8 x 1:30 run + 7 x 1:00 rest = 19:10.
    expect(find.byKey(const Key('total')), findsOneWidget);
    expect(find.text('19:10'), findsOneWidget);

    // 9 sets adds 1:30 + 1:00.
    await tester.tap(plusOf('組數'));
    await tester.pump();
    expect(controller.config.sets, 9);
    expect(find.text('21:40'), findsOneWidget);
  });

  testWidgets('time picker steps in 5 seconds', (tester) async {
    await pumpSetup(tester);

    await tester.tap(find.text('1:30')); // run duration
    await tester.pumpAndSettle();
    final picker = tester.widget<CupertinoTimerPicker>(
      find.byType(CupertinoTimerPicker),
    );
    expect(picker.secondInterval, 5);
    expect(picker.initialTimerDuration, const Duration(seconds: 90));
  });

  testWidgets('metronome switch reveals BPM and volume', (tester) async {
    final controller = await pumpSetup(tester);

    expect(find.text('BPM'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('metronomeSwitch')));
    await tester.tap(find.byKey(const Key('metronomeSwitch')));
    await tester.pumpAndSettle();
    expect(controller.config.metronomeOn, isTrue);
    expect(find.text('BPM'), findsOneWidget);
    expect(find.text('170'), findsOneWidget);

    await tester.ensureVisible(plusOf('BPM'));
    await tester.tap(plusOf('BPM'));
    await tester.pump();
    expect(controller.config.bpm, 175);

    // Dragging the slider to its far left mutes the metronome.
    final slider = find.byKey(const Key('metronomeVolume'));
    await tester.ensureVisible(slider);
    await tester.drag(slider, const Offset(-1000, 0));
    await tester.pump();
    expect(controller.config.metronomeVolume, 0);
  });

  testWidgets('adding a workout opens the editor and lists it', (tester) async {
    final controller = await pumpSetup(tester);

    await tester.tap(find.byKey(const Key('tabWorkouts')));
    await tester.pumpAndSettle();
    expect(find.text('還沒有課表'), findsOneWidget);

    await tester.tap(find.byKey(const Key('addWorkout')));
    await tester.pumpAndSettle();
    expect(controller.workouts, hasLength(1));
    // Starter: 0:10 prep + 10:00 warm-up + 4 x (1:30 + 1:00) + 5:00 = 25:10.
    expect(find.byKey(const Key('editorTotal')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('editorTotal'))).data,
      '25:10',
    );

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('課表 1'), findsOneWidget);
    expect(find.text('25:10・10 段'), findsOneWidget);
  });

  testWidgets('swipe left deletes a workout, undo restores it', (tester) async {
    final controller = await pumpSetup(tester);
    controller.addWorkout();
    controller.addWorkout();
    await tester.tap(find.byKey(const Key('tabWorkouts')));
    await tester.pumpAndSettle();

    await tester.drag(find.text('課表 1'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('swipeDelete')));
    await tester.pumpAndSettle();
    expect(controller.workouts.map((w) => w.name), ['課表 2']);
    expect(find.text('已刪除「課表 1」'), findsOneWidget);

    await tester.tap(find.text('復原'));
    await tester.pumpAndSettle();
    expect(controller.workouts.map((w) => w.name), ['課表 1', '課表 2']);
  });

  testWidgets('long press and drag reorders workouts', (tester) async {
    final controller = await pumpSetup(tester);
    controller.addWorkout();
    controller.addWorkout();
    controller.addWorkout();
    await tester.tap(find.byKey(const Key('tabWorkouts')));
    await tester.pumpAndSettle();

    final from = tester.getCenter(find.text('課表 3'));
    final to = tester.getCenter(find.text('課表 1'));
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(seconds: 1));
    for (var dy = 20.0; dy <= 200; dy += 20) {
      await gesture.moveTo(from - Offset(0, dy));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.moveTo(to - const Offset(0, 60));
    await tester.pump(const Duration(milliseconds: 500));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.workouts.map((w) => w.name), ['課表 3', '課表 1', '課表 2']);

    // A plain tap still opens the workout.
    await tester.tap(find.text('課表 1'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('editorStart')), findsOneWidget);
  });

  test('moving a workout keeps the others in order', () {
    final controller = WorkoutController()
      ..addWorkout()
      ..addWorkout()
      ..addWorkout();
    controller.moveWorkout(0, 3);
    expect(controller.workouts.map((w) => w.name), ['課表 2', '課表 3', '課表 1']);
    controller.moveWorkout(2, 0);
    expect(controller.workouts.map((w) => w.name), ['課表 1', '課表 2', '課表 3']);
    controller.moveWorkout(1, 2);
    expect(controller.workouts.map((w) => w.name), ['課表 1', '課表 2', '課表 3']);
  });

  testWidgets('messages with a button still go away on their own', (
    tester,
  ) async {
    final controller = await pumpSetup(tester);
    controller.addWorkout();
    await tester.tap(find.byKey(const Key('tabWorkouts')));
    await tester.pumpAndSettle();
    await tester.drag(find.text('課表 1'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('swipeDelete')));
    await tester.pumpAndSettle();

    // Undo stays up for 6 s.
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('復原'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('復原'), findsNothing);

    // "Saved" with its view button, 3 s.
    await tester.tap(find.byKey(const Key('tabBasic')));
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('saveAsWorkout'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saveName')));
    await tester.pumpAndSettle();
    expect(find.text('查看'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('查看'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('查看'), findsNothing);
  });

  testWidgets('swipe right on a workout goes back to the basic page', (
    tester,
  ) async {
    final controller = await pumpSetup(tester);
    controller.addWorkout();
    await tester.tap(find.byKey(const Key('tabWorkouts')));
    await tester.pumpAndSettle();
    expect(controller.homePage, 1);

    await tester.fling(find.text('課表 1'), const Offset(400, 0), 1000);
    await tester.pumpAndSettle();
    expect(controller.homePage, 0);
    expect(controller.workouts, hasLength(1));
  });

  testWidgets('rest metronome has its own switch and tempo', (tester) async {
    final controller = await pumpSetup(tester);

    final restSwitch = find.byKey(const Key('restMetronomeSwitch'));
    await tester.ensureVisible(restSwitch);
    await tester.tap(restSwitch);
    await tester.pumpAndSettle();
    expect(controller.config.restMetronomeOn, isTrue);
    expect(controller.config.metronomeOn, isFalse);

    final restPlus = find.descendant(
      of: find.byKey(const Key('restBpm')),
      matching: find.byIcon(Icons.add),
    );
    await tester.ensureVisible(restPlus);
    await tester.tap(restPlus);
    await tester.pump();
    expect(controller.config.restBpm, 155);
  });

  testWidgets('save as workout adds it to the workouts page', (tester) async {
    final controller = await pumpSetup(tester);

    final save = find.byKey(const Key('saveAsWorkout'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    // Asks for a name, starting from a suggestion.
    final field = find.byKey(const Key('workoutName'));
    expect(tester.widget<TextField>(field).controller!.text, '1:30 × 8');
    await tester.enterText(field, '  週三間歇 ');
    await tester.tap(find.byKey(const Key('saveName')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.workouts.single.name, '週三間歇');
    expect(find.text('已存成「週三間歇」'), findsOneWidget);

    // The test surface is too short for a hit test on the lifted snackbar;
    // invoke its action directly.
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();
    expect(controller.homePage, 1);
    expect(find.text('週三間歇'), findsOneWidget);
  });

  testWidgets('the name dialog refuses empty and taken names', (tester) async {
    final controller = await pumpSetup(tester);
    controller.saveConfigAsWorkout(name: '週三間歇');
    await tester.pump();

    final save = find.byKey(const Key('saveAsWorkout'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('workoutName'));
    TextButton saveButton() =>
        tester.widget<TextButton>(find.byKey(const Key('saveName')));

    await tester.enterText(field, '週三間歇');
    await tester.pump();
    expect(find.text('已經有同名的課表'), findsOneWidget);
    expect(saveButton().onPressed, isNull);

    await tester.enterText(field, '   ');
    await tester.pump();
    expect(saveButton().onPressed, isNull);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(controller.workouts, hasLength(1));
  });

  testWidgets('basic page has a track distance switch', (tester) async {
    final controller = await pumpSetup(tester);
    expect(controller.config.trackDistance, isTrue);

    final row = find.byKey(const Key('trackDistance'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pump();
    expect(controller.config.trackDistance, isFalse);
    expect(
      tester
          .widget<Switch>(
            find.descendant(of: row, matching: find.byType(Switch)),
          )
          .value,
      isFalse,
    );
  });

  testWidgets('BPM is picked digit by digit within its range', (tester) async {
    final controller = await pumpSetup(tester);
    controller.updateConfig(
      controller.config.copyWith(metronomeOn: true, bpm: 170),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(const Key('runBpm'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: row, matching: find.text('170')));
    await tester.pumpAndSettle();

    Future<void> spin(int place, int steps) async {
      await tester.drag(
        find.byKey(Key('digit$place')),
        Offset(0, -48.0 * steps),
        touchSlopY: 0,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
    }

    FilledButton done() => tester.widget<FilledButton>(
      find.ancestor(of: find.text('完成'), matching: find.byType(FilledButton)),
    );

    // Every number from 200 up is fine.
    await spin(0, 1);
    expect(done().onPressed, isNotNull);
    await spin(0, -2);
    expect(done().onPressed, isNotNull); // 070
    // 050 is too slow: it can be passed through, not confirmed.
    await spin(1, -2);
    expect(done().onPressed, isNull);
    await spin(1, 2);
    await spin(0, 1);
    expect(done().onPressed, isNotNull);

    await spin(1, 1);
    await spin(2, -1); // 0 goes round to 9
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(controller.config.bpm, 189);

    // The buttons outside move by 5.
    await tester.tap(
      find.descendant(of: row, matching: find.byIcon(Icons.remove)),
    );
    await tester.pump();
    expect(controller.config.bpm, 184);
  });
}
