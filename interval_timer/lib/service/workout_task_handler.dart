import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';

import '../workout/blocks.dart';
import '../workout/distance_tracker.dart';
import '../workout/run_record.dart';
import '../workout/workout_engine.dart';
import '../workout/workout_plan.dart';
import 'cue_player.dart';
import 'metronome_player.dart';
import 'protocol.dart';
import 'tones.dart';

@pragma('vm:entry-point')
void startWorkoutCallback() {
  FlutterForegroundTask.setTaskHandler(WorkoutTaskHandler());
}

/// Runs the workout inside the foreground service's own isolate, so timing,
/// beeps and GPS keep going with the screen locked or the app closed.
class WorkoutTaskHandler extends TaskHandler {
  static const _tickInterval = Duration(milliseconds: 50);

  /// Cues more than this late (e.g. after the process was frozen) are
  /// skipped rather than played out of time.
  static const _maxCueLateMs = 1500;

  /// Lets the finish sound play out before the service stops.
  static const _stopAfterFinish = Duration(seconds: 3);

  /// Progress is saved at least this often while running, so a restart
  /// loses little distance.
  static const _saveEveryMs = 5000;

  /// The notification is refreshed at most this often unless the step or
  /// status changes.
  static const _notificationEveryMs = 1000;

  static const _gpsRetry = Duration(seconds: 5);

  final CuePlayer _cues = CuePlayer();

  /// One preloaded player per tempo used in the workout, so switching tempo
  /// between steps needs no loading at the boundary.
  final Map<int, MetronomePlayer> _metronomes = {};
  final WorkoutClock _clock = WorkoutClock();
  late WorkoutEngine _engine;
  late Map<String, Object?> _programJson;
  late String _programName;

  /// Identifies this run in the history; its start time.
  late int _runId;
  bool _recorded = false;

  /// Set only for workouts that use GPS.
  DistanceTracker? _tracker;
  StreamSubscription<Position>? _gps;
  Timer? _gpsRetryTimer;

  /// Paused by the runner, as opposed to held while waiting for GPS.
  bool _userPaused = false;

  MetronomeTarget? _activeMetronome;
  Timer? _ticker;
  bool _finished = false;
  bool _stopping = false;
  int _lastSavedMs = 0;
  int _lastIndex = 0;
  String? _lastSentKey;
  String? _lastNotificationKey;
  int _lastNotificationMs = 0;

  int get _nowMs => DateTime.now().millisecondsSinceEpoch;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    final state = await _readState();
    if (state == null) {
      await FlutterForegroundTask.stopService();
      return;
    }
    final program = WorkoutProgram.fromJson(state['program']);
    if (program == null) {
      await FlutterForegroundTask.removeData(key: workoutStateKey);
      await FlutterForegroundTask.stopService();
      return;
    }
    _programJson = program.toJson();
    _programName = program.name;
    final runId = state['runId'];
    _runId = runId is int ? runId : _nowMs;
    _engine = WorkoutEngine(program, leadInMs: cueDurationMs(CueType.work));
    if (program.usesGps) {
      _tracker = DistanceTracker()..restore(state['tracker']);
      _listenGps();
    }

    try {
      await _cues.init();
    } catch (e) {
      debugPrint('WorkoutTaskHandler: audio init failed: $e');
    }

    await _loadMetronomes(_engine.bpms, program.metronomeVolume);

    final savedClock = state['clock'];
    if (savedClock == null) {
      // Fresh start: begin timing only now that audio is ready.
      _clock.start();
      await _saveState();
    } else {
      // Restarted by the system: continue from the saved progress. Cues
      // missed meanwhile are skipped as late.
      _clock.restore(savedClock);
      _userPaused = state['userPaused'] == true;
      if (!_engine.restore(state['engine'])) {
        _engine.advance(
          _clock.elapsedMs,
          _tracker?.distanceAt(_nowMs) ?? 0,
          emit: false,
        );
      }
      if (_userPaused) _tracker?.pause();
    }
    _lastIndex = _engine.index;

    _ticker = Timer.periodic(_tickInterval, (_) => _tick());
    _tick();
  }

  /// Prepares a player for each tempo in [bpms] that has none yet.
  Future<void> _loadMetronomes(Set<int> bpms, int volume) async {
    for (final bpm in bpms) {
      if (_metronomes.containsKey(bpm)) continue;
      try {
        final player = MetronomePlayer(fileTag: 'run_$bpm');
        await player.load(bpm);
        await player.setVolumePercent(volume);
        _metronomes[bpm] = player;
      } catch (e) {
        debugPrint('WorkoutTaskHandler: metronome $bpm init failed: $e');
      }
    }
  }

  // --- GPS ----------------------------------------------------------------

  void _listenGps() {
    _gpsRetryTimer?.cancel();
    // The raw GNSS provider: the fused one needs an Activity to check
    // location settings, which this background isolate doesn't have.
    final settings = AndroidSettings(
      forceLocationManager: true,
      accuracy: LocationAccuracy.best,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 1),
    );
    try {
      _gps = Geolocator.getPositionStream(locationSettings: settings).listen(
        (p) => _tracker?.addFix(
          GpsFix(
            lat: p.latitude,
            lon: p.longitude,
            accuracyM: p.accuracy,
            timeMs: _nowMs,
          ),
        ),
        onError: (Object e) {
          debugPrint('WorkoutTaskHandler: GPS error: $e');
          _retryGps();
        },
        onDone: _retryGps,
        cancelOnError: true,
      );
    } catch (e) {
      debugPrint('WorkoutTaskHandler: GPS start failed: $e');
      _retryGps();
    }
  }

  void _retryGps() {
    _gps?.cancel();
    _gps = null;
    if (_finished) return;
    _gpsRetryTimer?.cancel();
    _gpsRetryTimer = Timer(_gpsRetry, _listenGps);
  }

  Future<void> _stopGps() async {
    _gpsRetryTimer?.cancel();
    await _gps?.cancel();
    _gps = null;
  }

  // --- Ticking ------------------------------------------------------------

  void _tick() {
    if (_finished) return;
    final now = _nowMs;
    final tracker = _tracker;
    var changed = false;

    // Release the hold as soon as GPS is good enough.
    if (tracker != null && _engine.gateMs != null && tracker.ready) {
      _engine.releaseGate();
      if (!_userPaused) _clock.start();
      changed = true;
    }
    var elapsed = _clock.elapsedMs;
    if (_clock.isRunning && _engine.isHeldAt(elapsed)) {
      _clock.pauseAt(_engine.gateMs!);
      elapsed = _clock.elapsedMs;
      changed = true;
    }

    final distance = tracker?.distanceAt(now) ?? 0;
    final speed = tracker?.speedAt(now) ?? 0;

    if (_clock.isRunning) {
      final cues = _engine.advance(elapsed, distance, speedMps: speed);
      for (final cue in cues) {
        if (elapsed - cue.atMs <= _maxCueLateMs) {
          unawaited(_cues.play(cue.type));
        }
      }
    }
    if (_engine.index != _lastIndex) {
      _lastIndex = _engine.index;
      changed = true;
    }
    _updateMetronome(elapsed);

    final snapshot = _snapshot(elapsed, distance, speed, now);
    _publish(snapshot);

    if (changed || (_clock.isRunning && now - _lastSavedMs >= _saveEveryMs)) {
      unawaited(_saveState());
    }

    if (snapshot.status == RunStatus.finished) {
      _finished = true;
      _ticker?.cancel();
      unawaited(
        _saveRecord(
          finished: true,
          elapsedMs: snapshot.elapsedMs,
        ).whenComplete(_stopGps),
      );
      Timer(_stopAfterFinish, () async {
        await FlutterForegroundTask.removeData(key: workoutStateKey);
        await FlutterForegroundTask.stopService();
      });
    }
  }

  WorkoutSnapshot _snapshot(
    int elapsed,
    double distance,
    double speed,
    int now,
  ) => _engine.snapshot(
    elapsed,
    distanceM: distance,
    speedMps: speed,
    paused: _userPaused,
    gps: _tracker?.statusAt(now) ?? GpsStatus.off,
  );

  WorkoutSnapshot _currentSnapshot() {
    final now = _nowMs;
    return _snapshot(
      _clock.elapsedMs,
      _tracker?.distanceAt(now) ?? 0,
      _tracker?.speedAt(now) ?? 0,
      now,
    );
  }

  /// Plays the metronome inside a step with a tempo and stops it otherwise
  /// (no tempo, lead-in, pause, GPS hold). Starting mid-step seeks into the
  /// loop so beats stay on the step's grid.
  void _updateMetronome(int elapsed) {
    if (_metronomes.isEmpty) return;
    final target = _clock.isRunning ? _engine.metronomeAt(elapsed) : null;
    final active = _activeMetronome;
    if (target?.key == active?.key && target?.bpm == active?.bpm) return;

    if (active != null) unawaited(_metronomes[active.bpm]?.stop());
    _activeMetronome = target;
    if (target != null) {
      unawaited(_metronomes[target.bpm]?.start(phaseMs: target.phaseMs));
    }
  }

  Future<void> _stopMetronomes() async {
    _activeMetronome = null;
    for (final m in _metronomes.values) {
      await m.stop();
    }
  }

  void _publish(WorkoutSnapshot s, {bool force = false}) {
    // Only push when something visible changed.
    final key = [
      s.status.name,
      s.phase.name,
      s.label,
      s.segmentRemainingSec,
      s.segmentRemainingM,
      s.elapsedMs ~/ 1000,
      s.distanceM,
      s.paceSecPerKm,
      s.gps.name,
    ].join(':');
    if (!force && key == _lastSentKey) return;
    _lastSentKey = key;

    FlutterForegroundTask.sendDataToMain({
      'type': TaskMessage.snapshot,
      'snapshot': s.toJson(),
    });

    // Android throttles frequent notification updates; metres change often.
    final now = _nowMs;
    final notificationKey = '${s.status.name}:${s.phase.name}:${s.label}';
    if (force ||
        notificationKey != _lastNotificationKey ||
        now - _lastNotificationMs >= _notificationEveryMs) {
      _lastNotificationKey = notificationKey;
      _lastNotificationMs = now;
      FlutterForegroundTask.updateService(
        notificationTitle: notificationTitle(s),
        notificationText: notificationText(s),
        notificationButtons: notificationButtons(s),
      );
    }
  }

  // --- Commands -----------------------------------------------------------

  Future<void> _pause() async {
    if (_finished || _userPaused) return;
    _userPaused = true;
    _clock.pause();
    _tracker?.pause();
    await _stopMetronomes();
    await _cues.releaseFocus();
    await _saveState();
    _tick();
  }

  Future<void> _resume() async {
    if (_finished || !_userPaused) return;
    _userPaused = false;
    _tracker?.resume();
    // The next tick holds again if GPS is still not ready at the gate.
    _clock.start();
    await _saveState();
    _tick();
  }

  Future<void> _skipStep() async {
    if (_finished || _userPaused) return;
    final now = _nowMs;
    final elapsed = _clock.elapsedMs;
    final cues = _engine.skipStep(elapsed, _tracker?.distanceAt(now) ?? 0);
    for (final cue in cues) {
      if (elapsed - cue.atMs <= _maxCueLateMs) unawaited(_cues.play(cue.type));
    }
    // It may have been holding for GPS; the next tick holds again if needed.
    _clock.start();
    await _saveState();
    _tick();
  }

  Future<void> _skipGps() async {
    if (_finished || _engine.gateMs == null) return;
    _engine.releaseGate();
    if (!_userPaused) _clock.start();
    await _saveState();
    _tick();
  }

  Future<void> _stop() async {
    if (_stopping) return;
    _stopping = true;
    _finished = true;
    _ticker?.cancel();
    await _saveRecord(finished: false, elapsedMs: _clock.elapsedMs);
    await _stopGps();
    await _stopMetronomes();
    await FlutterForegroundTask.removeData(key: workoutStateKey);
    FlutterForegroundTask.sendDataToMain({'type': TaskMessage.stopped});
    await FlutterForegroundTask.stopService();
  }

  /// Replaces what is left of the workout with [rawBlocks]: steps already
  /// run stay, the step in progress keeps going (as edited) and the rest
  /// follows the new blocks. Timing carries on throughout.
  Future<void> _edit(Object? rawBlocks) async {
    if (_finished || rawBlocks is! List) return;
    final blocks = [for (final b in rawBlocks) ?Block.fromJson(b)];
    if (!isWithinStepLimit(blocks)) return;
    // GPS can't be added mid-run: the service wasn't started for it.
    if (_tracker == null && flattenBlocks(blocks).any((s) => s.isDistance)) {
      return;
    }
    // New tempos are loaded before the switch, so they play on time.
    await _loadMetronomes({
      for (final s in flattenBlocks(blocks)) ?s.bpm,
    }, _engine.program.metronomeVolume);
    if (_finished) return;

    final now = _nowMs;
    final elapsed = _clock.elapsedMs;
    final distance = _tracker?.distanceAt(now) ?? 0;
    if (_clock.isRunning) {
      for (final cue in _engine.advance(elapsed, distance)) {
        unawaited(_cues.play(cue.type));
      }
    }
    if (_engine.finished) return;
    final program = _engine.program;
    final steps = spliceSteps(
      program.steps,
      program.stepIndexOf(_engine.index),
      blocks,
    );
    if (steps == null) return;
    final next = program.withSteps(steps, blocks);
    final engine = WorkoutEngine(next, leadInMs: _engine.leadInMs);
    if (!engine.restore(_engine.toJson())) return;
    _engine = engine;
    _programJson = next.toJson();
    // A step shortened to less than it has already run ends now.
    for (final cue in engine.endIfOver(elapsed, distance)) {
      unawaited(_cues.play(cue.type));
    }
    _lastIndex = engine.index;
    await _saveState();
    _tick();
    _publish(_currentSnapshot(), force: true);
  }

  void _handle(String? command) {
    switch (command) {
      case TaskCommand.pause:
        _pause();
      case TaskCommand.resume:
        _resume();
      case TaskCommand.skipGps:
        _skipGps();
      case TaskCommand.skipStep:
        _skipStep();
      case TaskCommand.stop:
        _stop();
      case TaskCommand.sync:
        _publish(_currentSnapshot(), force: true);
    }
  }

  @override
  void onReceiveData(Object data) {
    if (data is! Map) return;
    final cmd = data['cmd'];
    if (cmd == TaskCommand.edit) {
      _edit(data['blocks']);
    } else if (cmd is String) {
      _handle(cmd);
    }
  }

  @override
  void onNotificationButtonPressed(String id) => _handle(switch (id) {
    NotificationButtonId.pause => TaskCommand.pause,
    NotificationButtonId.resume => TaskCommand.resume,
    NotificationButtonId.skipGps => TaskCommand.skipGps,
    NotificationButtonId.skipStep => TaskCommand.skipStep,
    NotificationButtonId.stop => TaskCommand.stop,
    _ => null,
  });

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _ticker?.cancel();
    await _stopGps();
    for (final m in _metronomes.values) {
      await m.dispose();
    }
    _metronomes.clear();
    await _cues.dispose();
  }

  // --- Persistence --------------------------------------------------------

  /// Leaves the result for the app to add to its history. Written here
  /// because the app may not be open when the run ends. Very short stopped
  /// runs (accidental starts) are not kept.
  Future<void> _saveRecord({
    required bool finished,
    required int elapsedMs,
  }) async {
    if (_recorded) return;
    if (!finished && elapsedMs < minRecordMs) return;
    _recorded = true;
    final distance = _tracker?.distanceAt(_nowMs);
    final record = RunRecord(
      id: '$_runId',
      startedAtMs: _runId,
      name: _programName,
      finished: finished,
      durationMs: elapsedMs,
      distanceM: distance?.round(),
      splits: _engine.splits(elapsedMs: elapsedMs, distanceM: distance),
    );
    try {
      await FlutterForegroundTask.saveData(
        key: '$runRecordKeyPrefix$_runId',
        value: jsonEncode(record.toJson()),
      );
      FlutterForegroundTask.sendDataToMain({'type': TaskMessage.record});
    } catch (e) {
      debugPrint('WorkoutTaskHandler: saving the record failed: $e');
    }
  }

  Future<Map<String, Object?>?> _readState() async {
    final raw = await FlutterForegroundTask.getData<String>(
      key: workoutStateKey,
    );
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, Object?> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveState() {
    _lastSavedMs = _nowMs;
    if (_stopping) return Future.value();
    return FlutterForegroundTask.saveData(
      key: workoutStateKey,
      value: jsonEncode({
        'program': _programJson,
        'clock': _clock.toJson(),
        'engine': _engine.toJson(),
        'tracker': _tracker?.toJson(),
        'userPaused': _userPaused,
        'runId': _runId,
      }),
    );
  }
}
