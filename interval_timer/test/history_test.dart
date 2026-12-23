import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/ui/palette.dart';
import 'package:interval_timer/ui/run_screen.dart';
import 'package:interval_timer/ui/setup_screen.dart';
import 'package:interval_timer/workout/run_record.dart';
import 'package:interval_timer/workout/workout_plan.dart';

RunSplit run(int ms, {int target = 400, int? metres, bool completed = true}) =>
    RunSplit(
      phase: Phase.work,
      targetM: target,
      durationMs: ms,
      distanceM: metres ?? target,
      completed: completed,
    );

const rest = RunSplit(
  phase: Phase.rest,
  targetSec: 60,
  durationMs: 60000,
  distanceM: 120,
);

RunRecord record({
  String id = '1',
  bool finished = true,
  int? distance = 1400,
  List<RunSplit>? splits,
}) => RunRecord(
  id: id,
  startedAtMs: DateTime(2026, 12, 6, 20, 1).millisecondsSinceEpoch,
  name: '400 × 3',
  finished: finished,
  durationMs: 7 * 60000,
  distanceM: distance,
  splits: splits ?? [run(98000), rest, run(101000), rest, run(96000)],
);

Future<void> useTallScreen(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<WorkoutController> pumpDone(WidgetTester tester, RunRecord r) async {
  await useTallScreen(tester);
  final controller = WorkoutController()..debugAddRecord(r, asLast: true);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: DoneScreen(controller: controller),
    ),
  );
  return controller;
}

void main() {
  testWidgets('done screen lists runs with the fastest and the average', (
    tester,
  ) async {
    await pumpDone(tester, record());
    expect(find.text('完成'), findsOneWidget);
    expect(find.text('2026/12/6 下午8:01'), findsOneWidget);
    expect(find.text('1.4 km'), findsOneWidget);
    expect(find.text('7:00'), findsOneWidget);
    expect(find.text('跑步 1'), findsOneWidget);
    expect(find.text('跑步 3'), findsOneWidget);
    // Distance steps show the time they took.
    expect(find.text('1:38'), findsOneWidget);
    expect(find.text('1:41'), findsOneWidget);
    // 96 s for 400 m is the fastest: 4'00".
    expect(find.byKey(const Key('fastest')), findsOneWidget);
    // (98 + 101 + 96) s over 1200 m.
    expect(
      tester.widget<Text>(find.byKey(const Key('averagePace'))).data,
      '4\'06"',
    );
    // Rests are tucked away.
    expect(find.text('其他段落（2）'), findsOneWidget);
    expect(find.text('休息'), findsNothing);
    await tester.tap(find.text('其他段落（2）'));
    await tester.pumpAndSettle();
    expect(find.text('休息'), findsNWidgets(2));
    expect(find.text('120 m'), findsNWidgets(2));
  });

  testWidgets('a stopped run says so and marks the unfinished step', (
    tester,
  ) async {
    await pumpDone(
      tester,
      record(
        finished: false,
        splits: [run(98000), rest, run(40000, metres: 160, completed: false)],
      ),
    );
    expect(find.text('已結束'), findsOneWidget);
    expect(find.text('400 m・未完成'), findsOneWidget);
    // Only one completed run: no fastest, no average.
    expect(find.byKey(const Key('fastest')), findsNothing);
    expect(find.byKey(const Key('averagePace')), findsNothing);
  });

  testWidgets('without GPS only the totals are shown', (tester) async {
    await pumpDone(tester, record(distance: null, splits: const []));
    expect(find.text('時間'), findsOneWidget);
    expect(find.text('距離'), findsNothing);
    expect(find.text('每段成績'), findsNothing);
  });

  testWidgets('history page lists runs, opens one and deletes with undo', (
    tester,
  ) async {
    await useTallScreen(tester);
    final controller = WorkoutController()
      ..debugAddRecord(record(id: 'a'))
      ..debugAddRecord(record(id: 'b', finished: false, distance: null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ListenableBuilder(
          listenable: controller,
          builder: (_, _) => SetupScreen(controller: controller),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('tabHistory')));
    await tester.pumpAndSettle();
    expect(find.text('400 × 3'), findsNWidgets(2));
    expect(find.text('12/6 週日 20:01・提前結束'), findsOneWidget);
    expect(find.text('1.4 km'), findsOneWidget);

    await tester.tap(find.text('1.4 km'));
    await tester.pumpAndSettle();
    expect(find.text('12/6 週日 20:01'), findsOneWidget); // app bar
    expect(find.text('跑步 1'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.drag(find.text('1.4 km'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('swipeDelete')));
    await tester.pumpAndSettle();
    expect(controller.history.map((r) => r.id), ['b']);
    expect(find.text('已刪除紀錄'), findsOneWidget);
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();
    expect(controller.history.map((r) => r.id).toSet(), {'a', 'b'});
  });

  testWidgets('empty history says what will appear', (tester) async {
    await useTallScreen(tester);
    final controller = WorkoutController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SetupScreen(controller: controller),
      ),
    );
    await tester.tap(find.byKey(const Key('tabHistory')));
    await tester.pumpAndSettle();
    expect(find.text('跑完的訓練會記在這裡'), findsOneWidget);
  });

  testWidgets('a long press renames a run', (tester) async {
    await useTallScreen(tester);
    final controller = WorkoutController()..debugAddRecord(record(id: 'a'));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ListenableBuilder(
          listenable: controller,
          builder: (_, _) => SetupScreen(controller: controller),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('tabHistory')));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('1.4 km'));
    await tester.pumpAndSettle();
    expect(find.text('紀錄名稱'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(controller.history.single.name, '400 × 3');

    final before = controller.dataVersion;
    await tester.longPress(find.text('1.4 km'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('workoutName')), ' 河堤 400 ');
    await tester.tap(find.byKey(const Key('saveName')));
    await tester.pumpAndSettle();
    expect(controller.history.single.name, '河堤 400');
    expect(controller.history.single.splits, hasLength(5));
    expect(find.text('河堤 400'), findsOneWidget);
    expect(controller.dataVersion, greaterThan(before));
  });

  testWidgets('a run can be renamed from its page', (tester) async {
    await useTallScreen(tester);
    final controller = WorkoutController()..debugAddRecord(record(id: 'a'));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ListenableBuilder(
          listenable: controller,
          builder: (_, _) => SetupScreen(controller: controller),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('tabHistory')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.4 km'));
    await tester.pumpAndSettle();
    expect(find.text('400 × 3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('recordHeading')));
    await tester.pumpAndSettle();
    expect(find.text('紀錄名稱'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('workoutName')), '河堤 400');
    await tester.tap(find.byKey(const Key('saveName')));
    await tester.pumpAndSettle();
    expect(controller.history.single.name, '河堤 400');
    // The page shows the new name right away.
    expect(find.text('河堤 400'), findsOneWidget);
    expect(find.text('2026/12/6 下午8:01'), findsOneWidget);
  });
}
