import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../workout/workout_plan.dart';
import 'tones.dart';

/// Plays cue beeps over whatever music is running.
///
/// Requests transient "may duck" audio focus so music players lower their
/// volume instead of pausing, and keeps focus across a whole 3-2-1-go
/// sequence so the music doesn't pump up and down between beeps.
class CuePlayer {
  /// How long focus is held after the last beep ends. Longer than the 1 s gap
  /// between countdown beeps, so a sequence stays ducked as one block.
  static const _holdFocusMs = 1200;

  final Map<CueType, AudioPlayer> _players = {};
  AudioSession? _session;
  bool _focusActive = false;
  Timer? _releaseTimer;

  Future<void> init() async {
    final session = await AudioSession.instance;
    await session.configure(
      const AudioSessionConfiguration(
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.sonification,
          usage: AndroidAudioUsage.assistanceNavigationGuidance,
        ),
        androidAudioFocusGainType:
            AndroidAudioFocusGainType.gainTransientMayDuck,
        androidWillPauseWhenDucked: false,
      ),
    );
    _session = session;

    final dir = await getApplicationSupportDirectory();
    for (final type in CueType.values) {
      final file = File('${dir.path}/cue_${type.name}.wav');
      await file.writeAsBytes(renderWav(cueTones[type]!), flush: true);
      final player = AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
      );
      await player.setFilePath(file.path);
      _players[type] = player;
    }
  }

  Future<void> play(CueType type) async {
    final player = _players[type];
    final session = _session;
    if (player == null || session == null) return;

    _releaseTimer?.cancel();
    if (!_focusActive) {
      try {
        _focusActive = await session.setActive(true);
      } catch (e) {
        debugPrint('CuePlayer: focus request failed: $e');
      }
    }
    _releaseTimer = Timer(
      Duration(milliseconds: cueDurationMs(type) + _holdFocusMs),
      releaseFocus,
    );

    try {
      await player.seek(Duration.zero);
      unawaited(player.play());
    } catch (e) {
      debugPrint('CuePlayer: play ${type.name} failed: $e');
    }
  }

  Future<void> releaseFocus() async {
    _releaseTimer?.cancel();
    _releaseTimer = null;
    if (!_focusActive) return;
    _focusActive = false;
    try {
      await _session?.setActive(false);
    } catch (e) {
      debugPrint('CuePlayer: focus release failed: $e');
    }
  }

  Future<void> dispose() async {
    await releaseFocus();
    for (final player in _players.values) {
      await player.dispose();
    }
    _players.clear();
  }
}
