import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/cloud_backup.dart';
import 'package:interval_timer/service/drive_store.dart';
import 'package:interval_timer/service/workout_controller.dart';
import 'package:interval_timer/ui/backup_screen.dart';
import 'package:interval_timer/ui/palette.dart';
import 'package:interval_timer/workout/backup.dart';
import 'package:interval_timer/workout/run_record.dart';
import 'package:interval_timer/workout/workout_plan.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeAccount implements CloudAccount {
  String email = 'runner@example.com';
  Object? signInError;

  /// Tokens handed out in order; null means "needs the user".
  List<String?> tokens = ['t1', 't2', 't3', 't4', 't5', 't6'];
  final cleared = <String>[];
  bool signedOut = false;

  @override
  Future<void> init() async {}

  @override
  Future<String> signIn() async {
    if (signInError != null) throw signInError!;
    return email;
  }

  @override
  Future<String?> accessToken(String email, {bool interactive = false}) async =>
      tokens.isEmpty ? null : tokens.removeAt(0);

  @override
  Future<void> clearToken(String token) async => cleared.add(token);

  @override
  Future<void> signOut() async => signedOut = true;
}

class FakeStore implements CloudStore {
  Uint8List? data;
  int writes = 0;
  bool failRead = false;

  /// Tokens the "server" refuses.
  final refused = <String>{};
  final usedTokens = <String>[];

  CloudStore forToken(String token) => _TokenStore(this, token);

  @override
  Future<Uint8List?> read() async {
    if (failRead) throw const CloudStoreError('offline');
    return data;
  }

  @override
  Future<void> write(Uint8List bytes) async {
    writes++;
    data = bytes;
  }

  AppBackup get backup => AppBackup.decode(
    data!,
    maxWorkouts: WorkoutController.maxWorkouts,
    maxHistory: WorkoutController.maxHistory,
  )!;
}

class _TokenStore implements CloudStore {
  _TokenStore(this.store, this.token);

  final FakeStore store;
  final String token;

  void _check() {
    store.usedTokens.add(token);
    if (store.refused.contains(token)) throw const CloudAuthExpired();
  }

  @override
  Future<Uint8List?> read() async {
    _check();
    return store.read();
  }

  @override
  Future<void> write(Uint8List bytes) async {
    _check();
    return store.write(bytes);
  }
}

RunRecord run(int at) => RunRecord(
  id: '$at',
  startedAtMs: at,
  name: 'run',
  finished: true,
  durationMs: 60000,
);

const tick = Duration(milliseconds: 20);
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 80));

void main() {
  late WorkoutController controller;
  late FakeAccount account;
  late FakeStore store;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    controller = WorkoutController();
    account = FakeAccount();
    store = FakeStore();
  });

  Future<CloudBackup> make() async {
    final cloud = CloudBackup(
      controller: controller,
      account: account,
      storeFor: store.forToken,
      debounce: tick,
    );
    await cloud.init();
    return cloud;
  }

  AppBackup cloudWith({List<RunRecord> history = const []}) {
    final other = WorkoutController()..saveConfigAsWorkout();
    for (final r in history) {
      other.debugAddRecord(r);
    }
    return other.exportBackup();
  }

  test('signing in with an empty cloud links and backs up', () async {
    controller.saveConfigAsWorkout();
    final cloud = await make();
    expect(await cloud.signIn(), isNull);
    expect(cloud.signedIn, isTrue);
    expect(cloud.email, 'runner@example.com');
    expect(cloud.status, CloudStatus.idle);
    expect(cloud.lastBackupMs, isNotNull);
    expect(store.backup.workouts, hasLength(1));
  });

  test('a backup in the cloud is merged before anything is uploaded', () async {
    store.data = cloudWith(history: [run(1)]).encode();
    final before = store.data;
    final cloud = await make();

    final existing = await cloud.signIn();
    expect(existing, isNotNull);
    expect(cloud.signedIn, isFalse);

    // Edits while deciding must not overwrite the cloud copy.
    controller.saveConfigAsWorkout();
    await settle();
    expect(store.data, same(before));

    final merge = await cloud.linkWithRestore(existing!);
    expect(merge.workoutsAdded, 1);
    expect(merge.runsAdded, 1);
    expect(cloud.signedIn, isTrue);
    await settle();
    expect(store.backup.workouts, hasLength(2));
    expect(store.backup.history.single.id, '1');
  });

  test('declining the cloud backup leaves the account unlinked', () async {
    store.data = cloudWith().encode();
    final cloud = await make();
    await cloud.signIn();
    await cloud.cancelSignIn();
    expect(cloud.signedIn, isFalse);
    expect(account.signedOut, isTrue);
    controller.saveConfigAsWorkout();
    await settle();
    expect(store.writes, 0);
  });

  test('nothing is linked when the cloud cannot be read', () async {
    store.failRead = true;
    final cloud = await make();
    await expectLater(cloud.signIn(), throwsA(isA<CloudStoreError>()));
    expect(cloud.signedIn, isFalse);
  });

  test('changes are backed up once, shortly after', () async {
    final cloud = await make();
    await cloud.signIn();
    final writes = store.writes;
    controller.saveConfigAsWorkout();
    controller.saveConfigAsWorkout();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(store.writes, writes); // still waiting
    await settle();
    expect(store.writes, writes + 1);
    expect(store.backup.workouts, hasLength(2));
  });

  test(
    'the upload keeps cloud runs but takes this phone\'s workouts',
    () async {
      final cloud = await make();
      await cloud.signIn();
      final w = controller.saveConfigAsWorkout();
      await settle();
      // Another phone left a run in the cloud.
      final withRun = AppBackup(
        exportedAtMs: 0,
        config: WorkoutConfig.defaults,
        workouts: store.backup.workouts,
        history: [run(7)],
      );
      store.data = withRun.encode();

      controller.deleteWorkout(w.id);
      controller.debugAddRecord(run(9));
      await cloud.backUp();
      expect(store.backup.workouts, isEmpty);
      expect(store.backup.history.map((r) => r.id), ['9', '7']);
    },
  );

  test('a refused token is replaced once', () async {
    final cloud = await make();
    await cloud.signIn();
    store.refused.add(account.tokens.first!);
    expect(await cloud.backUp(), isTrue);
    expect(account.cleared, hasLength(1));
  });

  test('access that needs the user shows as needing sign-in', () async {
    final cloud = await make();
    await cloud.signIn();
    account.tokens = [null];
    expect(await cloud.backUp(), isFalse);
    expect(cloud.status, CloudStatus.needsSignIn);
  });

  test('a change left over from last time is backed up on start', () async {
    SharedPreferences.setMockInitialValues({
      'cloud_email': 'runner@example.com',
      'cloud_dirty': true,
    });
    final cloud = await make();
    expect(cloud.signedIn, isTrue);
    await settle();
    expect(store.writes, 1);
  });

  test('signing out forgets the account but keeps the cloud copy', () async {
    final cloud = await make();
    await cloud.signIn();
    final data = store.data;
    await cloud.signOut();
    expect(cloud.signedIn, isFalse);
    expect(cloud.lastBackupMs, isNull);
    expect(store.data, same(data));
    controller.saveConfigAsWorkout();
    await settle();
    expect(store.data, same(data));
  });

  group('backup screen', () {
    Future<CloudBackup> pump(WidgetTester tester) async {
      final cloud = await tester.runAsync(make);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: BackupScreen(controller: controller, cloud: cloud),
        ),
      );
      return cloud!;
    }

    testWidgets('sign in, then merge the cloud backup after asking', (
      tester,
    ) async {
      store.data = cloudWith(history: [run(1)]).encode();
      final cloud = await pump(tester);
      expect(find.text('用 Google 帳號備份'), findsOneWidget);

      await tester.tap(find.byKey(const Key('cloudSignIn')));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(find.text('雲端有備份，加進這支手機？'), findsOneWidget);

      await tester.tap(find.byKey(const Key('confirmImport')));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(cloud.signedIn, isTrue);
      expect(find.text('已匯入 1 份課表、1 筆紀錄'), findsOneWidget);
      expect(find.text('runner@example.com'), findsOneWidget);
    });

    testWidgets('cancelling the merge keeps it signed out', (tester) async {
      store.data = cloudWith().encode();
      final cloud = await pump(tester);
      await tester.tap(find.byKey(const Key('cloudSignIn')));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.runAsync(settle);
      await tester.pumpAndSettle();
      expect(cloud.signedIn, isFalse);
      expect(find.text('用 Google 帳號備份'), findsOneWidget);
    });
  });
}
