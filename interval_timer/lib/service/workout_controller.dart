import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../workout/workout_plan.dart';
import 'metronome_player.dart';
import 'protocol.dart';
import 'workout_task_handler.dart';

enum AppMode { setup, running, done }

/// UI-isolate side of the workout: edits the config, starts and controls the
/// foreground service, and mirrors the snapshots it sends back.
class WorkoutController extends ChangeNotifier {
  static const _configKey = 'config';
  static const _askedBatteryKey = 'asked_battery_optimization';
  static const _serviceId = 4210;

  SharedPreferences? _prefs;
  WorkoutConfig _config = WorkoutConfig.defaults;
  AppMode _mode = AppMode.setup;
  WorkoutSnapshot? _snapshot;
  bool _starting = false;

  MetronomePlayer? _preview;
  bool _previewing = false;
  Timer? _previewReload;

  WorkoutConfig get config => _config;
  AppMode get mode => _mode;
  WorkoutSnapshot? get snapshot => _snapshot;
  bool get starting => _starting;
  bool get previewing => _previewing;

  Future<void> init() async {
    _initService();
    FlutterForegroundTask.addTaskDataCallback(_onTaskData);

    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs!.getString(_configKey);
    if (raw != null) {
      try {
        _config = WorkoutConfig.fromJson(jsonDecode(raw));
      } catch (_) {}
    }
    await syncWithService();
    notifyListeners();
  }

  void _initService() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'workout',
        channelName: '訓練進行中',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
        onlyAlertOnce: true,
        visibility: NotificationVisibility.VISIBILITY_PUBLIC,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        // Timing is driven by a Dart timer inside the handler.
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
        allowAutoRestart: true,
        autoRunOnBoot: false,
        autoRunOnMyPackageReplaced: false,
        stopWithTask: false,
      ),
    );
  }

  /// Re-attaches to a workout that kept running while the UI was gone.
  Future<void> syncWithService() async {
    final running = await FlutterForegroundTask.isRunningService;
    if (running) {
      if (_mode == AppMode.setup) _mode = AppMode.running;
      FlutterForegroundTask.sendDataToTask({'cmd': TaskCommand.sync});
    } else if (_mode == AppMode.running) {
      _mode = _snapshot?.status == RunStatus.finished
          ? AppMode.done
          : AppMode.setup;
    }
    notifyListeners();
  }

  void updateConfig(WorkoutConfig value) {
    final next = value.clamped();
    if (next == _config) return;
    final previous = _config;
    _config = next;
    _prefs?.setString(_configKey, jsonEncode(next.toJson()));

    if (_previewing) {
      if (!next.metronomeOn) {
        unawaited(stopPreview());
      } else {
        if (next.metronomeVolume != previous.metronomeVolume) {
          unawaited(_preview?.setVolumePercent(next.metronomeVolume));
        }
        if (next.bpm != previous.bpm) {
          // Debounced: holding +/- changes the BPM many times a second.
          _previewReload?.cancel();
          _previewReload = Timer(const Duration(milliseconds: 250), () {
            if (_previewing) unawaited(_preview?.load(_config.bpm));
          });
        }
      }
    }
    notifyListeners();
  }

  /// Plays the metronome on the settings screen at the current BPM and
  /// volume. Like the workout metronome, it never ducks music.
  Future<void> togglePreview() async {
    if (_previewing) return stopPreview();
    _previewing = true;
    notifyListeners();
    final preview = _preview ??= MetronomePlayer(fileTag: 'preview');
    try {
      await preview.load(_config.bpm);
      await preview.setVolumePercent(_config.metronomeVolume);
      if (_previewing) await preview.start();
    } catch (e) {
      debugPrint('WorkoutController: preview failed: $e');
      _previewing = false;
      notifyListeners();
    }
  }

  Future<void> stopPreview() async {
    _previewReload?.cancel();
    if (!_previewing) return;
    _previewing = false;
    notifyListeners();
    await _preview?.stop();
  }

  Future<void> start() async {
    if (_starting || _mode == AppMode.running) return;
    _starting = true;
    notifyListeners();
    await stopPreview();
    try {
      await _requestPermissions();
      await FlutterForegroundTask.saveData(
        key: workoutStateKey,
        value: jsonEncode({'config': _config.toJson(), 'clock': null}),
      );
      final plan = WorkoutPlan(_config);
      _snapshot = plan.snapshotAt(0);
      final result = await FlutterForegroundTask.startService(
        serviceId: _serviceId,
        notificationTitle: notificationTitle(_snapshot!),
        notificationText: notificationText(_snapshot!),
        notificationButtons: notificationButtons(_snapshot!),
        callback: startWorkoutCallback,
      );
      if (result is ServiceRequestSuccess) {
        _mode = AppMode.running;
      } else {
        debugPrint('WorkoutController: start failed: $result');
        _snapshot = null;
      }
    } finally {
      _starting = false;
      notifyListeners();
    }
  }

  void pause() =>
      FlutterForegroundTask.sendDataToTask({'cmd': TaskCommand.pause});

  void resume() =>
      FlutterForegroundTask.sendDataToTask({'cmd': TaskCommand.resume});

  Future<void> stop() async {
    FlutterForegroundTask.sendDataToTask({'cmd': TaskCommand.stop});
    // Fallback in case the handler is unresponsive.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.removeData(key: workoutStateKey);
      await FlutterForegroundTask.stopService();
    }
    _mode = AppMode.setup;
    _snapshot = null;
    notifyListeners();
  }

  void backToSetup() {
    _mode = AppMode.setup;
    _snapshot = null;
    notifyListeners();
  }

  Future<void> _requestPermissions() async {
    // Without it the workout still runs; only the notification is hidden.
    final notification =
        await FlutterForegroundTask.checkNotificationPermission();
    if (notification != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    // Ask once: aggressive battery savers (e.g. on Xiaomi) kill background
    // services unless the app is exempt.
    if (_prefs?.getBool(_askedBatteryKey) != true &&
        !await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await _prefs?.setBool(_askedBatteryKey, true);
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
  }

  void _onTaskData(Object data) {
    if (data is! Map) return;
    switch (data['type']) {
      case TaskMessage.snapshot:
        final s = WorkoutSnapshot.fromJson(data['snapshot']);
        if (s == null) return;
        _snapshot = s;
        if (s.status == RunStatus.finished) {
          _mode = AppMode.done;
        } else if (_mode != AppMode.running) {
          _mode = AppMode.running;
        }
        notifyListeners();
      case TaskMessage.stopped:
        _mode = AppMode.setup;
        _snapshot = null;
        notifyListeners();
    }
  }

  @override
  void dispose() {
    _previewReload?.cancel();
    unawaited(_preview?.dispose());
    FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
    super.dispose();
  }
}
