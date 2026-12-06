import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/ui/backup_screen.dart';
import 'package:interval_timer/ui/palette.dart';
import 'package:interval_timer/workout/backup.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/run_record.dart';
import 'package:interval_timer/workout/workout_plan.dart';

RunRecord run(int at, {String? id}) => RunRecord(
  id: id ?? '$at',
  startedAtMs: at,
  name: 'run $at',
  finished: true,
  durationMs: 60000,
  distanceM: 200,
  splits: const [
    RunSplit(
      phase: Phase.work,
      targetM: 200,
      durationMs: 60000,
      distanceM: 200,
    ),
  ],
);

CustomWorkout workout(String id, {String name = 'w'}) => CustomWorkout(
  id: id,
  name: name,
  prepSec: 10,
  blocks: CustomWorkout.starter(name: name).blocks,
);

AppBackup backupOf({
  WorkoutConfig config = WorkoutConfig.defaults,
  List<CustomWorkout> workouts = const [],
  List<RunRecord> history = const [],
}) => AppBackup(
  exportedAtMs: 1,
  config: config,
  workouts: workouts,
  history: history,
);

AppBackup? decode(List<int> bytes) =>
    AppBackup.decode(bytes, maxWorkouts: 50, maxHistory: 200);

void main() {
  group('file format', () {
    test('round-trips everything', () {
      final b = backupOf(
        config: WorkoutConfig.defaults.copyWith(sets: 5, trackDistance: true),
        workouts: [workout('a', name: '400 × 8')],
        history: [run(2), run(1)],
      );
      final r = decode(b.encode())!;
      expect(r.config, b.config);
      expect(r.workouts.single.toJson(), b.workouts.single.toJson());
      expect(
        [for (final h in r.history) h.toJson()],
        [for (final h in b.history) h.toJson()],
      );
    });

    test('refuses what is not a backup of this version', () {
      List<int> bytes(Object json) => utf8.encode(jsonEncode(json));
      final good = backupOf().toJson();
      expect(decode(bytes(good)), isNotNull);
      expect(decode(bytes({...good, 'format': 'other'})), isNull);
      expect(
        decode(bytes({...good, 'version': AppBackup.version + 1})),
        isNull,
      );
      expect(decode(bytes({...good, 'version': 'x'})), isNull);
      expect(decode(bytes([1, 2])), isNull);
      expect(decode(utf8.encode('not json')), isNull);
      expect(decode([0xff, 0xfe, 0x00]), isNull);
      expect(decode(utf8.encode('[' * 100000)), isNull);
      expect(decode(List.filled(AppBackup.maxBytes + 1, 0x20)), isNull);
    });

    test('skips broken entries and keeps the rest', () {
      final json =
          backupOf(workouts: [workout('a')], history: [run(1)]).toJson()
            ..['workouts'] = [
              'junk',
              {'id': 1},
              ...(backupOf(workouts: [workout('a')]).toJson()['workouts']!
                  as List),
            ]
            ..['history'] = [
              {'id': ''},
              run(1).toJson(),
            ]
            ..['config'] = 'junk';
      final r = decode(utf8.encode(jsonEncode(json)))!;
      expect(r.workouts.map((w) => w.id), ['a']);
      expect(r.history.map((h) => h.id), ['1']);
      expect(r.config, WorkoutConfig.defaults);
    });
  });

  group('merge', () {
    BackupMerge merge(
      List<CustomWorkout> workouts,
      List<RunRecord> history,
      AppBackup incoming, {
      int maxWorkouts = 50,
      int maxHistory = 200,
    }) => mergeBackup(
      workouts: workouts,
      history: history,
      incoming: incoming,
      maxWorkouts: maxWorkouts,
      maxHistory: maxHistory,
    );

    test('updates matching workouts, adds new ones, deletes nothing', () {
      final m = merge(
        [workout('a', name: 'old'), workout('b')],
        const [],
        backupOf(
          workouts: [
            workout('a', name: 'new'),
            workout('c'),
          ],
        ),
      );
      expect(m.workouts.map((w) => '${w.id}:${w.name}'), [
        'a:new',
        'b:w',
        'c:w',
      ]);
      expect((m.workoutsAdded, m.workoutsUpdated), (1, 1));
    });

    test('an identical workout is not counted as updated', () {
      final a = workout('a');
      final m = merge([a], const [], backupOf(workouts: [a]));
      expect((m.workoutsAdded, m.workoutsUpdated), (0, 0));
    });

    test('a full list skips new workouts', () {
      final m = merge(
        [workout('a')],
        const [],
        backupOf(workouts: [workout('b'), workout('c')]),
        maxWorkouts: 2,
      );
      expect(m.workouts.map((w) => w.id), ['a', 'b']);
      expect(m.workoutsSkipped, 1);
    });

    test('runs are joined by id, newest first, within the cap', () {
      final m = merge(
        [],
        [run(5), run(3)],
        backupOf(
          history: [
            run(4),
            run(3, id: '3'),
            run(1),
          ],
        ),
        maxHistory: 3,
      );
      expect(m.history.map((r) => r.id), ['5', '4', '3']);
      expect(m.runsAdded, 1); // run 1 fell off the end
    });
  });

  test('controller exports and imports into an empty phone', () {
    final old = WorkoutController()
      ..updateConfig(WorkoutConfig.defaults.copyWith(sets: 3));
    old.saveConfigAsWorkout();
    old.debugAddRecord(run(1));
    final bytes = old.exportBackup().encode();

    final fresh = WorkoutController();
    final backup = fresh.readBackup(bytes)!;
    final m = fresh.importBackup(backup);
    expect(fresh.config.sets, 3);
    expect(fresh.workouts.single.toJson(), old.workouts.single.toJson());
    expect(fresh.history.single.id, '1');
    expect(importSummary(m), '已匯入 1 份課表、1 筆紀錄');

    // Importing the same file again changes nothing.
    expect(importSummary(fresh.importBackup(backup)), '沒有新的課表或紀錄');
  });

  test('import summary mentions skipped workouts', () {
    expect(
      importSummary(
        const BackupMerge(
          workouts: [],
          history: [],
          workoutsAdded: 2,
          workoutsUpdated: 0,
          workoutsSkipped: 3,
          runsAdded: 0,
        ),
      ),
      '已匯入 2 份課表，課表已滿，略過 3 份',
    );
  });

  group('backup screen', () {
    Future<void> pump(
      WidgetTester tester,
      WorkoutController controller,
      _FakeFiles files,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: BackupScreen(controller: controller, files: files),
        ),
      );
    }

    testWidgets('export saves a dated file', (tester) async {
      final controller = WorkoutController()..saveConfigAsWorkout();
      final files = _FakeFiles();
      await pump(tester, controller, files);
      await tester.tap(find.byKey(const Key('exportBackup')));
      await tester.pumpAndSettle();
      expect(
        files.savedName,
        matches(RegExp(r'^interval-timer-\d{4}-\d\d-\d\d\.json$')),
      );
      expect(decode(files.saved!)!.workouts, hasLength(1));
      expect(find.text('已匯出'), findsOneWidget);
    });

    testWidgets('import asks first, then merges', (tester) async {
      final source = WorkoutController()..saveConfigAsWorkout();
      source.debugAddRecord(run(1));
      final files = _FakeFiles()..toPick = source.exportBackup().encode();
      final controller = WorkoutController();
      await pump(tester, controller, files);

      await tester.tap(find.byKey(const Key('importBackup')));
      await tester.pumpAndSettle();
      expect(find.text('匯入這個備份？'), findsOneWidget);
      expect(controller.workouts, isEmpty);

      await tester.tap(find.byKey(const Key('confirmImport')));
      await tester.pumpAndSettle();
      expect(controller.workouts, hasLength(1));
      expect(controller.history, hasLength(1));
      expect(find.text('已匯入 1 份課表、1 筆紀錄'), findsOneWidget);
    });

    testWidgets('a file that is not a backup is refused', (tester) async {
      final files = _FakeFiles()
        ..toPick = Uint8List.fromList(utf8.encode('{}'));
      final controller = WorkoutController();
      await pump(tester, controller, files);
      await tester.tap(find.byKey(const Key('importBackup')));
      await tester.pumpAndSettle();
      expect(find.text('匯入這個備份？'), findsNothing);
      expect(find.text('不是這個 App 的備份檔'), findsOneWidget);
    });
  });
}

class _FakeFiles implements BackupFiles {
  String? savedName;
  Uint8List? saved;
  Uint8List? toPick;

  @override
  Future<bool> save(String fileName, Uint8List bytes) async {
    savedName = fileName;
    saved = bytes;
    return true;
  }

  @override
  Future<Uint8List?> pick() async => toPick;
}
