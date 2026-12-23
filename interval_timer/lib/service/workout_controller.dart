import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../workout/backup.dart';
import '../workout/blocks.dart';
import '../workout/run_record.dart';
import '../workout/workout_engine.dart';
import '../workout/workout_plan.dart';
import 'metronome_player.dart';
import 'protocol.dart';
import 'workout_task_handler.dart';

enum AppMode { setup, running, done }

/// Why a workout didn't start.
enum StartProblem {
  locationDenied,
  locationBlocked,
  locationOff,

  /// Started, but without recording distance (no location access).
  noTracking,
}

/// UI-isolate side of the workout: edits the config, starts and controls the
/// foreground service, and mirrors the snapshots it sends back.
class WorkoutController extends ChangeNotifier {
  static const _configKey = 'config';
  static const _workoutsKey = 'workouts';
  static const _runningNameKey = 'running_name';
  static const _askedBatteryKey = 'asked_battery_optimization';
  static const _keepScreenOnKey = 'keep_screen_on';
  static const _historyKey = 'history';
  static const _trackingDefaultKey = 'tracking_default_on';
  static const _runningIdKey = 'running_id';
  static const _serviceId = 4210;

  /// Cap on saved workouts, to keep the stored list bounded.
  static const maxWorkouts = 50;

  /// Cap on kept runs; the oldest are dropped.
  static const maxHistory = 200;

  SharedPreferences? _prefs;
  WorkoutConfig _config = WorkoutConfig.defaults;
  List<CustomWorkout> _workouts = const [];
  AppMode _mode = AppMode.setup;
  WorkoutSnapshot? _snapshot;
  String _runningName = '';
  bool _starting = false;
  bool _keepScreenOn = false;
  List<RunRecord> _history = const [];

  /// Goes up whenever settings, workouts or history are saved, so a backup
  /// knows there is something new.
  int get dataVersion => _dataVersion;
  int _dataVersion = 0;

  /// The run started last, to find its record when it ends.
  String? _currentRunId;

  /// Home page last shown (basic interval or saved workouts), kept so
  /// returning from a run lands on the same page.
  int homePage = 0;

  MetronomePlayer? _preview;
  bool _previewing = false;
  bool _previewRest = false;
  int? _loadedPreviewBpm;
  Timer? _previewReload;

  WorkoutConfig get config => _config;
  List<CustomWorkout> get workouts => _workouts;
  String get runningName => _runningName;
  AppMode get mode => _mode;
  WorkoutSnapshot? get snapshot => _snapshot;
  bool get starting => _starting;
  bool get previewing => _previewing;

  /// Kept runs, newest first.
  List<RunRecord> get history => _history;

  /// The record of the run that just ended, once the service left it.
  RunRecord? get lastRecord {
    final id = _currentRunId;
    return id == null ? null : recordById(id);
  }

  RunRecord? recordById(String id) {
    for (final r in _history) {
      if (r.id == id) return r;
    }
    return null;
  }

  void deleteRecord(String id) {
    _history = _history.where((r) => r.id != id).toList();
    _saveHistory();
  }

  void renameRecord(String id, String name) {
    final i = _history.indexWhere((r) => r.id == id);
    if (i < 0 || _history[i].name == name) return;
    _history = [..._history]..[i] = _history[i].withName(name);
    _saveHistory();
  }

  /// Puts a deleted record back at [index] (undo).
  void restoreRecord(RunRecord record, int index) {
    if (recordById(record.id) != null) return;
    _history = [..._history]..insert(index.clamp(0, _history.length), record);
    _saveHistory();
  }

  void _saveHistory() {
    _dataVersion++;
    _prefs?.setString(
      _historyKey,
      jsonEncode([for (final r in _history) r.toJson()]),
    );
    notifyListeners();
  }

  /// Moves runs the service left behind into the history.
  Future<void> _importRecords() async {
    final Map<String, Object> all;
    try {
      all = await FlutterForegroundTask.getAllData();
    } catch (e) {
      debugPrint('WorkoutController: reading records failed: $e');
      return;
    }
    final keys = [
      for (final k in all.keys)
        if (k.startsWith(runRecordKeyPrefix)) k,
    ];
    if (keys.isEmpty) return;
    var added = false;
    for (final k in keys) {
      final raw = all[k];
      RunRecord? record;
      try {
        record = raw is String ? RunRecord.fromJson(jsonDecode(raw)) : null;
      } catch (_) {}
      if (record != null && recordById(record.id) == null) {
        _history = [record, ..._history];
        added = true;
      }
    }
    if (added) {
      _history.sort((a, b) => b.startedAtMs.compareTo(a.startedAtMs));
      if (_history.length > maxHistory) {
        _history = _history.sublist(0, maxHistory);
      }
      _saveHistory();
    }
    for (final k in keys) {
      await FlutterForegroundTask.removeData(key: k);
    }
  }

  /// Whether the run screen keeps the display on. Off by default.
  bool get keepScreenOn => _keepScreenOn;

  void setKeepScreenOn(bool value) {
    if (value == _keepScreenOn) return;
    _keepScreenOn = value;
    _prefs?.setBool(_keepScreenOnKey, value);
    notifyListeners();
  }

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
    final rawWorkouts = _prefs!.getString(_workoutsKey);
    if (rawWorkouts != null) {
      try {
        final list = jsonDecode(rawWorkouts);
        if (list is List) {
          _workouts = [
            for (final w in list.take(maxWorkouts)) ?CustomWorkout.fromJson(w),
          ];
        }
      } catch (_) {}
    }
    _turnOnTrackingOnce(hasConfig: raw != null);
    _runningName = _prefs!.getString(_runningNameKey) ?? '';
    _keepScreenOn = _prefs!.getBool(_keepScreenOnKey) ?? false;
    _currentRunId = _prefs!.getString(_runningIdKey);
    final rawHistory = _prefs!.getString(_historyKey);
    if (rawHistory != null) {
      try {
        final list = jsonDecode(rawHistory);
        if (list is List) {
          _history = [
            for (final r in list.take(maxHistory)) ?RunRecord.fromJson(r),
          ];
        }
      } catch (_) {}
    }
    await _importRecords();
    await syncWithService();
    notifyListeners();
  }

  /// Recording distance used to be off by default, and that was saved with
  /// the settings and every workout. Turns it on for all of them, once, so
  /// switching it off afterwards sticks.
  void _turnOnTrackingOnce({required bool hasConfig}) {
    if (_prefs!.getBool(_trackingDefaultKey) ?? false) return;
    if (hasConfig && !_config.trackDistance) {
      updateConfig(_config.copyWith(trackDistance: true));
    }
    if (_workouts.any((w) => !w.trackDistance)) {
      _workouts = [for (final w in _workouts) w.copyWith(trackDistance: true)];
      _saveWorkouts();
    }
    _prefs!.setBool(_trackingDefaultKey, true);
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
    await _importRecords();
    final running = await FlutterForegroundTask.isRunningService;
    if (running) {
      if (_mode == AppMode.setup) _mode = AppMode.running;
      FlutterForegroundTask.sendDataToTask({'cmd': TaskCommand.sync});
    } else if (_mode == AppMode.running) {
      // It ended while the app was away: show its result if it was kept.
      _mode = _snapshot?.status == RunStatus.finished || lastRecord != null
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
    _dataVersion++;

    // The preview follows whichever metronome (run or rest) was touched last.
    if (next.restBpm != previous.restBpm ||
        (next.restMetronomeOn && !previous.restMetronomeOn)) {
      _previewRest = true;
    } else if (next.bpm != previous.bpm ||
        (next.metronomeOn && !previous.metronomeOn)) {
      _previewRest = false;
    }

    if (_previewing) {
      if (!next.metronomeOn && !next.restMetronomeOn) {
        unawaited(stopPreview());
      } else {
        if (next.metronomeVolume != previous.metronomeVolume) {
          unawaited(_preview?.setVolumePercent(next.metronomeVolume));
        }
        if (_previewBpm(next) != _loadedPreviewBpm) {
          // Debounced: holding +/- changes the BPM many times a second.
          _previewReload?.cancel();
          _previewReload = Timer(const Duration(milliseconds: 250), () {
            if (_previewing) unawaited(_loadPreview(_previewBpm(_config)));
          });
        }
      }
    }
    notifyListeners();
  }

  bool get canAddWorkout => _workouts.length < maxWorkouts;

  /// Creates a starter workout with a unique default name and saves it.
  CustomWorkout addWorkout() {
    final names = {for (final w in _workouts) w.name};
    var n = _workouts.length + 1;
    while (names.contains('課表 $n')) {
      n++;
    }
    return _append(CustomWorkout.starter(name: '課表 $n'));
  }

  /// A free name for the basic interval as a workout, after its run time
  /// and sets, e.g. "1:30 × 8".
  String get suggestedConfigName =>
      _uniqueName('${formatDuration(_config.workSec)} × ${_config.sets}');

  /// [base], or "base (2)", "base (3)"... if a workout already has it.
  String freeWorkoutName(String base) => _uniqueName(base);

  /// Names already used by saved workouts, except [exceptId]'s.
  Set<String> workoutNames({String? exceptId}) => {
    for (final w in _workouts)
      if (w.id != exceptId) w.name,
  };

  /// Saves the home screen's basic interval as a new workout called [name],
  /// or [suggestedConfigName].
  CustomWorkout saveConfigAsWorkout({String? name}) {
    final c = _config;
    final chosen = name == null ? suggestedConfigName : _uniqueName(name);
    return _append(
      CustomWorkout(
        id: newBlockId(),
        name: chosen,
        prepSec: c.prepSec,
        blocks: [for (final b in basicIntervalBlocks(c)) cloneBlock(b)],
        trackDistance: c.trackDistance,
      ),
    );
  }

  /// Keeps an edited template as a new workout called [name], or after the
  /// template.
  CustomWorkout saveDraftAsWorkout(CustomWorkout draft, {String? name}) =>
      _append(
        CustomWorkout(
          id: newBlockId(),
          name: _uniqueName(name ?? draft.name),
          prepSec: draft.prepSec,
          blocks: [for (final b in draft.blocks) cloneBlock(b)],
          distanceCue: draft.distanceCue,
          trackDistance: draft.trackDistance,
        ),
      );

  /// [base], or "base (2)", "base (3)"... if already taken.
  String _uniqueName(String base) {
    final names = {for (final w in _workouts) w.name};
    var name = base;
    for (var n = 2; names.contains(name); n++) {
      name = '$base ($n)';
    }
    return name;
  }

  CustomWorkout _append(CustomWorkout workout) {
    _workouts = [..._workouts, workout];
    _saveWorkouts();
    return workout;
  }

  void updateWorkout(CustomWorkout workout) {
    final i = _workouts.indexWhere((w) => w.id == workout.id);
    if (i < 0) return;
    _workouts = [..._workouts]..[i] = workout;
    _saveWorkouts();
  }

  void deleteWorkout(String id) {
    _workouts = _workouts.where((w) => w.id != id).toList();
    _saveWorkouts();
  }

  /// Moves a workout within the list, with [ReorderableListView] semantics:
  /// [newIndex] counts positions before the workout is removed.
  void moveWorkout(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _workouts.length) return;
    final target = newIndex > oldIndex ? newIndex - 1 : newIndex;
    if (target == oldIndex) return;
    final list = [..._workouts];
    final moved = list.removeAt(oldIndex);
    list.insert(target.clamp(0, list.length), moved);
    _workouts = list;
    _saveWorkouts();
  }

  /// Puts a deleted workout back at [index] (undo).
  void restoreWorkout(CustomWorkout workout, int index) {
    if (!canAddWorkout || workoutById(workout.id) != null) return;
    _workouts = [..._workouts]
      ..insert(index.clamp(0, _workouts.length), workout);
    _saveWorkouts();
  }

  CustomWorkout? workoutById(String id) {
    for (final w in _workouts) {
      if (w.id == id) return w;
    }
    return null;
  }

  void _saveWorkouts() {
    _dataVersion++;
    _prefs?.setString(
      _workoutsKey,
      jsonEncode([for (final w in _workouts) w.toJson()]),
    );
    notifyListeners();
  }

  /// Everything to keep when changing phones.
  AppBackup exportBackup() => AppBackup(
    exportedAtMs: DateTime.now().millisecondsSinceEpoch,
    config: _config,
    workouts: _workouts,
    history: _history,
  );

  /// Reads a backup file, or null if it isn't one.
  AppBackup? readBackup(List<int> bytes) =>
      AppBackup.decode(bytes, maxWorkouts: maxWorkouts, maxHistory: maxHistory);

  /// Adds a backup's workouts and runs to the ones here (nothing is
  /// deleted) and takes its basic interval settings.
  BackupMerge importBackup(AppBackup backup) {
    final merge = mergeBackup(
      workouts: _workouts,
      history: _history,
      incoming: backup,
      maxWorkouts: maxWorkouts,
      maxHistory: maxHistory,
    );
    _workouts = merge.workouts;
    _history = merge.history;
    _prefs?.setString(
      _workoutsKey,
      jsonEncode([for (final w in _workouts) w.toJson()]),
    );
    _saveHistory();
    updateConfig(backup.config);
    return merge;
  }

  /// Plays the metronome on the settings screen at the current BPM and
  /// volume. Like the workout metronome, it never ducks music.
  Future<void> togglePreview() async {
    if (_previewing) return stopPreview();
    _previewing = true;
    notifyListeners();
    final preview = _preview ??= MetronomePlayer(fileTag: 'preview');
    try {
      await _loadPreview(_previewBpm(_config));
      await preview.setVolumePercent(_config.metronomeVolume);
      if (_previewing) await preview.start();
    } catch (e) {
      debugPrint('WorkoutController: preview failed: $e');
      _previewing = false;
      notifyListeners();
    }
  }

  int _previewBpm(WorkoutConfig c) =>
      (_previewRest && c.restMetronomeOn) || !c.metronomeOn ? c.restBpm : c.bpm;

  Future<void> _loadPreview(int bpm) async {
    _loadedPreviewBpm = bpm;
    await _preview?.load(bpm);
  }

  Future<void> stopPreview() async {
    _previewReload?.cancel();
    if (!_previewing) return;
    _previewing = false;
    notifyListeners();
    await _preview?.stop();
  }

  /// Starts the home screen's basic interval.
  Future<StartProblem?> start() => _startProgram(basicIntervalProgram(_config));

  /// Starts a saved custom workout. Returns why it couldn't start, if so.
  Future<StartProblem?> startWorkout(CustomWorkout workout) async {
    if (!workout.canRun) return null;
    return _startProgram(
      workout.toProgram(metronomeVolume: _config.metronomeVolume),
    );
  }

  Future<StartProblem?> _startProgram(WorkoutProgram program) async {
    if (_starting || _mode == AppMode.running) return null;
    _starting = true;
    notifyListeners();
    await stopPreview();
    try {
      StartProblem? note;
      if (program.hasDistance) {
        // Distance steps can't run without GPS.
        final problem = await _checkLocation();
        if (problem != null) return problem;
      } else if (program.trackDistance && await _checkLocation() != null) {
        // Only a nice-to-have here: run without it rather than not at all.
        program = program.withoutTracking();
        note = StartProblem.noTracking;
      }
      await _requestPermissions();
      final runId = DateTime.now().millisecondsSinceEpoch;
      await FlutterForegroundTask.saveData(
        key: workoutStateKey,
        value: jsonEncode({
          'program': program.toJson(),
          'clock': null,
          'runId': runId,
        }),
      );
      _runningName = program.name;
      _currentRunId = '$runId';
      await _prefs?.setString(_runningNameKey, program.name);
      await _prefs?.setString(_runningIdKey, '$runId');
      _snapshot = WorkoutEngine(program).snapshot(0);
      final result = await FlutterForegroundTask.startService(
        serviceId: _serviceId,
        // Location only when needed: it requires the permission.
        serviceTypes: [
          ForegroundServiceTypes.mediaPlayback,
          if (program.usesGps) ForegroundServiceTypes.location,
        ],
        notificationTitle: notificationTitle(_snapshot!),
        notificationText: notificationText(_snapshot!),
        notificationButtons: notificationButtons(_snapshot!),
        callback: startWorkoutCallback,
      );
      if (result is ServiceRequestSuccess) {
        _mode = AppMode.running;
        return note;
      }
      debugPrint('WorkoutController: start failed: $result');
      _snapshot = null;
      return null;
    } finally {
      _starting = false;
      notifyListeners();
    }
  }

  Future<StartProblem?> _checkLocation() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        return StartProblem.locationBlocked;
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.unableToDetermine) {
        return StartProblem.locationDenied;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        return StartProblem.locationOff;
      }
      return null;
    } catch (e) {
      debugPrint('WorkoutController: location check failed: $e');
      return StartProblem.locationDenied;
    }
  }

  /// Opens the settings page that fixes [problem].
  Future<void> openSettingsFor(StartProblem problem) async {
    switch (problem) {
      case StartProblem.locationOff:
        await Geolocator.openLocationSettings();
      case StartProblem.locationDenied ||
          StartProblem.locationBlocked ||
          StartProblem.noTracking:
        await Geolocator.openAppSettings();
    }
  }

  /// Adds [record] to the history as the run that just ended.
  @visibleForTesting
  void debugAddRecord(RunRecord record, {bool asLast = false}) {
    _history = [record, ..._history];
    if (asLast) _currentRunId = record.id;
    notifyListeners();
  }

  @visibleForTesting
  set debugSnapshot(WorkoutSnapshot? value) {
    _snapshot = value;
    notifyListeners();
  }

  void pause() =>
      FlutterForegroundTask.sendDataToTask({'cmd': TaskCommand.pause});

  /// The running workout as it can be edited, or null when it can't be.
  Future<LiveWorkout?> readLiveWorkout() async {
    if (_mode != AppMode.running) return null;
    final raw = await FlutterForegroundTask.getData<String>(
      key: workoutStateKey,
    );
    if (raw == null) return null;
    try {
      return LiveWorkout.fromState(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  /// Replaces what is left of the running workout with [blocks]; the run
  /// keeps going.
  void editRunning(List<Block> blocks) => FlutterForegroundTask.sendDataToTask({
    'cmd': TaskCommand.edit,
    'blocks': [for (final b in blocks) b.toJson()],
  });

  /// Starts the distance step without waiting for a GPS fix.
  void skipGps() =>
      FlutterForegroundTask.sendDataToTask({'cmd': TaskCommand.skipGps});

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
    await _afterStop();
  }

  /// Shows the result of a stopped run if it was kept, else goes home.
  Future<void> _afterStop() async {
    if (_mode != AppMode.running) return;
    await _importRecords();
    if (_mode != AppMode.running) return;
    if (lastRecord != null) {
      _mode = AppMode.done;
    } else {
      _mode = AppMode.setup;
      _snapshot = null;
    }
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
      case TaskMessage.record:
        unawaited(_importRecords());
      case TaskMessage.stopped:
        unawaited(_afterStop());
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
