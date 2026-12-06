import 'dart:math' as math;
import 'dart:typed_data';

import '../workout/workout_plan.dart';

/// One tone burst inside a cue sound.
class ToneBurst {
  const ToneBurst(this.frequencyHz, this.durationMs, {this.gapAfterMs = 0});

  final double frequencyHz;
  final int durationMs;
  final int gapAfterMs;
}

/// Sound design for each cue. Work and rest starts use different pitches so
/// they can be told apart by ear alone.
const Map<CueType, List<ToneBurst>> cueTones = {
  CueType.tick: [ToneBurst(1000, 130)],
  CueType.work: [ToneBurst(1320, 650)],
  CueType.rest: [ToneBurst(660, 650)],
  CueType.finish: [
    ToneBurst(1320, 300, gapAfterMs: 120),
    ToneBurst(1320, 300, gapAfterMs: 120),
    ToneBurst(1320, 600),
  ],
};

int cueDurationMs(CueType type) => cueTones[type]!
    .fold(0, (sum, b) => sum + b.durationMs + b.gapAfterMs);

/// Renders tone bursts as a 16-bit mono PCM WAV file.
Uint8List renderWav(List<ToneBurst> bursts, {int sampleRate = 44100}) {
  const amplitude = 0.7;
  const rampMs = 8; // fade in/out so bursts don't click
  final samples = <int>[];

  for (final burst in bursts) {
    final n = sampleRate * burst.durationMs ~/ 1000;
    final ramp = sampleRate * rampMs ~/ 1000;
    for (var i = 0; i < n; i++) {
      final t = i / sampleRate;
      final w = 2 * math.pi * burst.frequencyHz * t;
      // A little third harmonic makes the beep cut through street noise.
      var v = math.sin(w) * 0.85 + math.sin(3 * w) * 0.15;
      var env = 1.0;
      if (i < ramp) env = i / ramp;
      if (i > n - ramp) env = (n - i) / ramp;
      v *= env * amplitude;
      samples.add((v * 32767).round().clamp(-32768, 32767));
    }
    samples.addAll(List.filled(sampleRate * burst.gapAfterMs ~/ 1000, 0));
  }

  final dataLength = samples.length * 2;
  final bytes = ByteData(44 + dataLength);
  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  bytes.setUint32(4, 36 + dataLength, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little); // fmt chunk size
  bytes.setUint16(20, 1, Endian.little); // PCM
  bytes.setUint16(22, 1, Endian.little); // mono
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  bytes.setUint16(32, 2, Endian.little); // block align
  bytes.setUint16(34, 16, Endian.little); // bits per sample
  ascii(36, 'data');
  bytes.setUint32(40, dataLength, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    bytes.setInt16(44 + i * 2, samples[i], Endian.little);
  }
  return bytes.buffer.asUint8List();
}
