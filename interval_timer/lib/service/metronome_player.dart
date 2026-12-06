import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import 'tones.dart';

/// Loops a rendered beat track for the metronome.
///
/// The player never requests audio focus (playback focus is only taken by
/// [CuePlayer] for beeps), so the metronome mixes with music without ducking
/// or pausing it. Its volume scales only its own output, not the device
/// volume.
class MetronomePlayer {
  /// [fileTag] keeps each player's rendered file separate (the settings
  /// preview and the workout service run in different isolates).
  MetronomePlayer({required this.fileTag});

  final String fileTag;
  AudioPlayer? _player;
  int? _loadedBpm;
  Duration _loopDuration = Duration.zero;
  bool _playing = false;

  bool get playing => _playing;

  Future<void> load(int bpm) async {
    if (_loadedBpm == bpm && _player != null) return;
    final rendered = renderMetronomeLoop(bpm);
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/metronome_$fileTag.wav');

    final player = _player ??= AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
    );
    final wasPlaying = _playing;
    // Stop reading the old file before overwriting it.
    if (wasPlaying) await player.pause();
    await file.writeAsBytes(rendered.wav, flush: true);
    await player.setFilePath(file.path);
    await player.setLoopMode(LoopMode.one);
    _loopDuration = rendered.duration;
    _loadedBpm = bpm;
    if (wasPlaying) unawaited(player.play());
  }

  /// [percent] is 0-100. Squared so the slider feels even to the ear.
  Future<void> setVolumePercent(int percent) async {
    final p = percent.clamp(0, 100) / 100;
    await _player?.setVolume(math.pow(p, 2).toDouble());
  }

  /// Starts playing [phaseMs] into the beat grid, so playback lines up with
  /// beats that began earlier (e.g. when resuming mid-phase).
  Future<void> start({int phaseMs = 0}) async {
    final player = _player;
    if (player == null) return;
    _playing = true;
    final loopMs = _loopDuration.inMilliseconds;
    final offset = loopMs > 0 ? phaseMs % loopMs : 0;
    try {
      await player.seek(Duration(milliseconds: offset));
      if (!player.playing) unawaited(player.play());
    } catch (e) {
      debugPrint('MetronomePlayer: start failed: $e');
    }
  }

  Future<void> stop() async {
    if (!_playing) return;
    _playing = false;
    try {
      await _player?.pause();
    } catch (e) {
      debugPrint('MetronomePlayer: stop failed: $e');
    }
  }

  Future<void> dispose() async {
    _playing = false;
    await _player?.dispose();
    _player = null;
    _loadedBpm = null;
  }
}
