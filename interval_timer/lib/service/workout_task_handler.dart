import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../workout/workout_plan.dart';
import 'cue_player.dart';
import 'metronome_player.dart';
import 'protocol.dart';
import 'tones.dart';

@pragma('vm:entry-point')
void startWorkoutCallback() {
  FlutterForegroundTask.setTaskHandler(WorkoutTaskHandler());
}

/// Runs the workout inside the foreground service's own isolate, so timing
/// and beeps keep going with the screen locked or the app closed.
class WorkoutTaskHandler extends TaskHandler {
  static const _tickInterval = Duration(milliseconds: 50);

  /// Cues more than this late (e.g. after the process was frozen) are
  /// skipped rather than played out of time.
  static const _maxCueLateMs = 1500;

  /// Lets the finish sound play out before the service stops.
  static const _stopAfterFinish = Duration(seconds: 3);

  final CuePlayer _cues = CuePlayer();

  /// One preloaded player per tempo used in the workout, so switching tempo
  /// between steps needs no loading at the boundary.
  final Map<int, MetronomePlayer> _metronomes = {};
  final WorkoutClock _clock = WorkoutClock();
  late WorkoutPlan _plan;
  late Map<String, Object?> _programJson;
  List<MetronomeWindow> _metronomeWindows = const [];
  int? _activeWindow;
  Timer? _ticker;
  int _nextCue = 0;
  bool _finished = false;
  String? _lastSentKey;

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
    _plan = WorkoutPlan(program);
    _programJson = program.toJson();

    try {
      await _cues.init();
    } catch (e) {
      debugPrint('WorkoutTaskHandler: audio init failed: $e');
    }

    for (final bpm in _plan.bpms) {
      try {
        final player = MetronomePlayer(fileTag: 'run_$bpm');
        await player.load(bpm);
        await player.setVolumePercent(program.metronomeVolume);
        _metronomes[bpm] = player;
      } catch (e) {
        debugPrint('WorkoutTaskHandler: metronome $bpm init failed: $e');
      }
    }
    _metronomeWindows = _plan.metronomeWindows(
      leadInMs: cueDurationMs(CueType.work),
    );

    final savedClock = state['clock'];
    if (savedClock == null) {
      // Fresh start: begin timing only now that audio is ready.
      _clock.start();
      await _saveState();
    } else {
      // Restarted by the system: continue from the saved timestamps.
      _clock.restore(savedClock);
    }
    _nextCue = _firstCueAfter(_clock.elapsedMs, includeNow: savedClock == null);

    _ticker = Timer.periodic(_tickInterval, (_) => _tick());
    _tick();
  }

  int _firstCueAfter(int elapsedMs, {required bool includeNow}) {
    final cues = _plan.cues;
    for (var i = 0; i < cues.length; i++) {
      final at = cues[i].atMs;
      if (includeNow ? at >= elapsedMs : at > elapsedMs) return i;
    }
    return cues.length;
  }

  void _tick() {
    if (_finished) return;
    final elapsed = _clock.elapsedMs;

    if (_clock.isRunning) {
      final cues = _plan.cues;
      while (_nextCue < cues.length && cues[_nextCue].atMs <= elapsed) {
        final cue = cues[_nextCue++];
        if (elapsed - cue.atMs <= _maxCueLateMs) {
          unawaited(_cues.play(cue.type));
        }
      }
    }
    _updateMetronome(elapsed);

    final snapshot = _plan.snapshotAt(elapsed, paused: !_clock.isRunning);
    _publish(snapshot);

    if (snapshot.status == RunStatus.finished) {
      _finished = true;
      _ticker?.cancel();
      Timer(_stopAfterFinish, () async {
        await FlutterForegroundTask.removeData(key: workoutStateKey);
        await FlutterForegroundTask.stopService();
      });
    }
  }

  /// Plays the metronome inside a step window at that step's tempo and stops
  /// it otherwise (steps without a tempo, lead-in, pause). Starting
  /// mid-window seeks into the loop so beats stay on the grid anchored at the
  /// window start.
  void _updateMetronome(int elapsed) {
    if (_metronomeWindows.isEmpty) return;
    int? active;
    if (_clock.isRunning) {
      for (var i = 0; i < _metronomeWindows.length; i++) {
        final w = _metronomeWindows[i];
        if (elapsed >= w.startMs && elapsed < w.endMs) {
          active = i;
          break;
        }
      }
    }
    if (active == _activeWindow) return;

    final previous = _activeWindow;
    if (previous != null) {
      unawaited(_metronomes[_metronomeWindows[previous].bpm]?.stop());
    }
    _activeWindow = active;
    if (active != null) {
      final w = _metronomeWindows[active];
      unawaited(_metronomes[w.bpm]?.start(phaseMs: elapsed - w.startMs));
    }
  }

  Future<void> _stopMetronomes() async {
    _activeWindow = null;
    for (final m in _metronomes.values) {
      await m.stop();
    }
  }

  void _publish(WorkoutSnapshot s, {bool force = false}) {
    // Only push when something visible changed: the shown second or status.
    final key =
        '${s.status.name}:${s.segmentRemainingSec}:${s.phase.name}:${s.label}';
    if (!force && key == _lastSentKey) return;
    _lastSentKey = key;

    FlutterForegroundTask.sendDataToMain({
      'type': TaskMessage.snapshot,
      'snapshot': s.toJson(),
    });
    FlutterForegroundTask.updateService(
      notificationTitle: notificationTitle(s),
      notificationText: notificationText(s),
      notificationButtons: notificationButtons(s),
    );
  }

  Future<void> _pause() async {
    if (_finished || !_clock.isRunning) return;
    _clock.pause();
    await _cues.releaseFocus();
    await _saveState();
    _tick();
  }

  Future<void> _resume() async {
    if (_finished || _clock.isRunning) return;
    _clock.start();
    // Don't replay cues that were due while paused at the same instant.
    _nextCue = _firstCueAfter(_clock.elapsedMs, includeNow: false);
    await _saveState();
    _tick();
  }

  Future<void> _stop() async {
    _finished = true;
    _ticker?.cancel();
    await _stopMetronomes();
    await FlutterForegroundTask.removeData(key: workoutStateKey);
    FlutterForegroundTask.sendDataToMain({'type': TaskMessage.stopped});
    await FlutterForegroundTask.stopService();
  }

  @override
  void onReceiveData(Object data) {
    if (data is! Map) return;
    switch (data['cmd']) {
      case TaskCommand.pause:
        _pause();
      case TaskCommand.resume:
        _resume();
      case TaskCommand.stop:
        _stop();
      case TaskCommand.sync:
        _publish(
          _plan.snapshotAt(_clock.elapsedMs, paused: !_clock.isRunning),
          force: true,
        );
    }
  }

  @override
  void onNotificationButtonPressed(String id) {
    switch (id) {
      case NotificationButtonId.pause:
        _pause();
      case NotificationButtonId.resume:
        _resume();
      case NotificationButtonId.stop:
        _stop();
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _ticker?.cancel();
    for (final m in _metronomes.values) {
      await m.dispose();
    }
    _metronomes.clear();
    await _cues.dispose();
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

  Future<void> _saveState() => FlutterForegroundTask.saveData(
    key: workoutStateKey,
    value: jsonEncode({'program': _programJson, 'clock': _clock.toJson()}),
  );
}
