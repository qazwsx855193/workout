import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/ui/palette.dart';
import 'package:interval_timer/ui/setup_screen.dart';

void main() {
  testWidgets('total updates when sets change', (tester) async {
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

    // Defaults: 0:10 prep + 8 x 1:30 run + 7 x 1:00 rest = 19:10.
    expect(find.byKey(const Key('total')), findsOneWidget);
    expect(find.text('19:10'), findsOneWidget);

    // The last "+" button belongs to the sets row: 9 sets adds 1:30 + 1:00.
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pump();
    expect(controller.config.sets, 9);
    expect(find.text('21:40'), findsOneWidget);
  });

  testWidgets('time picker steps in 5 seconds', (tester) async {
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

    await tester.tap(find.text('1:30')); // run duration
    await tester.pumpAndSettle();
    final picker = tester.widget<CupertinoTimerPicker>(
      find.byType(CupertinoTimerPicker),
    );
    expect(picker.secondInterval, 5);
    expect(picker.initialTimerDuration, const Duration(seconds: 90));
  });

  testWidgets('metronome switch reveals BPM and volume', (tester) async {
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

    expect(find.text('BPM'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('metronomeSwitch')));
    await tester.tap(find.byKey(const Key('metronomeSwitch')));
    await tester.pumpAndSettle();
    expect(controller.config.metronomeOn, isTrue);
    expect(find.text('BPM'), findsOneWidget);
    expect(find.text('170'), findsOneWidget);

    // BPM "+" is now the last add button.
    await tester.ensureVisible(find.byIcon(Icons.add).last);
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pump();
    expect(controller.config.bpm, 171);

    // Dragging the slider to its far left mutes the metronome.
    final slider = find.byKey(const Key('metronomeVolume'));
    await tester.ensureVisible(slider);
    await tester.drag(slider, const Offset(-1000, 0));
    await tester.pump();
    expect(controller.config.metronomeVolume, 0);
  });
}
