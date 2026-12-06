import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/ui/palette.dart';
import 'package:interval_timer/ui/setup_screen.dart';

void main() {
  testWidgets('total updates when sets change', (tester) async {
    final controller = WorkoutController();
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: ListenableBuilder(
        listenable: controller,
        builder: (_, _) => SetupScreen(controller: controller),
      ),
    ));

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
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: ListenableBuilder(
        listenable: controller,
        builder: (_, _) => SetupScreen(controller: controller),
      ),
    ));

    await tester.tap(find.text('1:30')); // run duration
    await tester.pumpAndSettle();
    final picker =
        tester.widget<CupertinoTimerPicker>(find.byType(CupertinoTimerPicker));
    expect(picker.secondInterval, 5);
    expect(picker.initialTimerDuration, const Duration(seconds: 90));
  });
}
