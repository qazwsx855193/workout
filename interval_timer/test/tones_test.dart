import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/service/tones.dart';
import 'package:interval_timer/workout/workout_plan.dart';

int _dataSamples(Uint8List wav) =>
    ByteData.sublistView(wav).getUint32(40, Endian.little) ~/ 2;

void main() {
  test('cue wav has a valid header and expected length', () {
    final wav = renderWav(cueTones[CueType.work]!);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    expect(_dataSamples(wav), 44100 * cueDurationMs(CueType.work) ~/ 1000);
  });

  for (final bpm in [60, 170, 173, 240]) {
    test('metronome loop at $bpm bpm is whole beats of about 4 s', () {
      final loop = renderMetronomeLoop(bpm);
      final beat = metronomeBeatSamples(bpm);
      final samples = _dataSamples(loop.wav);
      expect(samples % beat, 0, reason: 'loop must restart on a beat');
      expect(samples / 44100, inInclusiveRange(4.0, 5.0));
      expect(loop.duration.inMicroseconds, samples * 1000000 ~/ 44100);
    });
  }

  test('metronome click is at each beat start and silent between', () {
    final loop = renderMetronomeLoop(120);
    final data = ByteData.sublistView(loop.wav, 44);
    final beat = metronomeBeatSamples(120);
    int peak(int from, int to) {
      var m = 0;
      for (var i = from; i < to; i++) {
        final v = data.getInt16(i * 2, Endian.little).abs();
        if (v > m) m = v;
      }
      return m;
    }

    expect(peak(0, 2205), greaterThan(10000)); // first 50 ms: click
    expect(peak(2205, beat), 0); // rest of the beat: silence
    expect(peak(beat, beat + 2205), greaterThan(10000)); // next click
  });
}
