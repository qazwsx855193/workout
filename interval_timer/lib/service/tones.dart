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

/// Sound design for each cue: soft pure sine tones in the mid range (an
/// earlier 1-1.3 kHz version with harmonics was too shrill). Work and rest
/// starts use different pitches so they can be told apart by ear alone.
const Map<CueType, List<ToneBurst>> cueTones = {
  CueType.tick: [ToneBurst(660, 140)], // E5
  CueType.work: [ToneBurst(880, 650)], // A5, higher: go
  CueType.rest: [ToneBurst(523, 650)], // C5, lower: ease off
  CueType.finish: [
    ToneBurst(660, 260, gapAfterMs: 90),
    ToneBurst(784, 260, gapAfterMs: 90),
    ToneBurst(880, 650),
  ],
};

int cueDurationMs(CueType type) =>
    cueTones[type]!.fold(0, (sum, b) => sum + b.durationMs + b.gapAfterMs);

/// Renders tone bursts as a 16-bit mono PCM WAV file.
Uint8List renderWav(List<ToneBurst> bursts, {int sampleRate = 44100}) {
  const amplitude = 0.65;
  const attackMs = 12; // fade in so bursts don't click
  const releaseMs = 60; // longer fade out for a softer ending
  const decayPerSec = 1.2; // gentle bell-like decay on long tones
  final samples = <int>[];

  for (final burst in bursts) {
    final n = sampleRate * burst.durationMs ~/ 1000;
    final attack = sampleRate * attackMs ~/ 1000;
    final release = math.min(sampleRate * releaseMs ~/ 1000, n ~/ 2);
    for (var i = 0; i < n; i++) {
      final t = i / sampleRate;
      var v = math.sin(2 * math.pi * burst.frequencyHz * t);
      var env = math.exp(-decayPerSec * t);
      if (i < attack) env *= i / attack;
      if (i > n - release) env *= (n - i) / release;
      v *= env * amplitude;
      samples.add((v * 32767).round().clamp(-32768, 32767));
    }
    samples.addAll(List.filled(sampleRate * burst.gapAfterMs ~/ 1000, 0));
  }
  return encodeWav(samples, sampleRate);
}

/// Target length of the metronome loop; several beats so the loop restart
/// happens rarely.
const _metronomeLoopTargetMs = 4000;

/// Number of samples in one metronome beat at [bpm].
int metronomeBeatSamples(int bpm, {int sampleRate = 44100}) =>
    (sampleRate * 60 / bpm).round();

/// Renders a seamless loop of whole beats at [bpm]: a soft, quickly
/// decaying wood-block "tok" at the start of each beat, then silence.
({Uint8List wav, Duration duration}) renderMetronomeLoop(
  int bpm, {
  int sampleRate = 44100,
}) {
  const frequencyHz = 800.0;
  const clickMs = 50;
  const decayTauMs = 12.0;
  const attackSamples = 44; // ~1 ms, avoids a hard click
  const amplitude = 0.8;

  final beatSamples = metronomeBeatSamples(bpm, sampleRate: sampleRate);
  final beats = math.max(1, (_metronomeLoopTargetMs * bpm / 60000).ceil());
  final clickSamples = math.min(sampleRate * clickMs ~/ 1000, beatSamples);

  final click = List<int>.generate(clickSamples, (i) {
    final t = i / sampleRate;
    var env = math.exp(-t * 1000 / decayTauMs);
    if (i < attackSamples) env *= i / attackSamples;
    final v = math.sin(2 * math.pi * frequencyHz * t) * env * amplitude;
    return (v * 32767).round().clamp(-32768, 32767);
  });

  final samples = List<int>.filled(beats * beatSamples, 0);
  for (var b = 0; b < beats; b++) {
    samples.setRange(b * beatSamples, b * beatSamples + clickSamples, click);
  }
  return (
    wav: encodeWav(samples, sampleRate),
    duration: Duration(microseconds: samples.length * 1000000 ~/ sampleRate),
  );
}

/// Encodes 16-bit mono PCM samples as a WAV file.
Uint8List encodeWav(List<int> samples, int sampleRate) {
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
