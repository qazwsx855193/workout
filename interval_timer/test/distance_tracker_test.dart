import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/workout/distance_tracker.dart';
import 'package:interval_timer/workout/workout_plan.dart';

// About 1.11 m per 0.00001 degree of latitude.
const metresPerDegLat = 111195.0;

GpsFix fixAt(double northM, int timeMs, {double accuracy = 5}) => GpsFix(
  lat: 25.0 + northM / metresPerDegLat,
  lon: 121.5,
  accuracyM: accuracy,
  timeMs: timeMs,
);

void main() {
  test('haversine matches a known distance', () {
    expect(
      haversineM(25, 121.5, 25 + 100 / metresPerDegLat, 121.5),
      closeTo(100, 0.1),
    );
  });

  test('ready only after an accurate fix; inaccurate fixes are dropped', () {
    final t = DistanceTracker();
    expect(t.statusAt(0), GpsStatus.searching);
    t.addFix(fixAt(0, 0, accuracy: 40));
    expect(t.ready, isFalse);
    t.addFix(fixAt(0, 1000, accuracy: 22));
    expect(t.ready, isFalse);
    t.addFix(fixAt(0, 2000, accuracy: 15));
    expect(t.ready, isTrue);
    expect(t.statusAt(3000), GpsStatus.ok);
    expect(t.statusAt(8000), GpsStatus.lost);
  });

  test('steady running adds up within a few percent', () {
    final t = DistanceTracker();
    for (var s = 0; s <= 100; s++) {
      t.addFix(fixAt(s * 4.0, s * 1000));
    }
    expect(t.distanceAt(100000), closeTo(400, 400 * 0.05));
    expect(t.speedAt(100000), closeTo(4, 0.2));
    expect(t.paceSecPerKmAt(100000), closeTo(250, 15));
  });

  test('standing still with jitter adds nothing', () {
    final t = DistanceTracker();
    const jitter = [0.0, 2.5, -2.0, 3.0, -1.5, 1.0, -3.0, 2.0];
    for (var s = 0; s < 60; s++) {
      t.addFix(fixAt(jitter[s % jitter.length], s * 1000, accuracy: 8));
    }
    expect(t.distanceAt(60000), 0);
    expect(t.paceSecPerKmAt(60000), isNull);
  });

  test('a jump faster than a runner is ignored', () {
    final t = DistanceTracker();
    t.addFix(fixAt(0, 0));
    t.addFix(fixAt(5, 1000));
    t.addFix(fixAt(200, 2000)); // 195 m in a second
    t.addFix(fixAt(10, 2000 + 1000));
    expect(t.distanceAt(3000), lessThan(20));
  });

  test('extrapolates through a gap, never goes backwards', () {
    final t = DistanceTracker();
    for (var s = 0; s <= 20; s++) {
      t.addFix(fixAt(s * 4.0, s * 1000));
    }
    final atFix = t.distanceAt(20000);
    final later = t.distanceAt(25000);
    expect(later, greaterThan(atFix + 10));
    // Extrapolation stops after the cap.
    expect(
      t.distanceAt(200000) - atFix,
      lessThanOrEqualTo(4 * DistanceTracker.maxExtrapolateMs / 1000 + 1),
    );
    // A fix behind the estimate doesn't pull the reading back.
    final before = t.distanceAt(26000);
    t.addFix(fixAt(84, 26000));
    expect(t.distanceAt(26000), greaterThanOrEqualTo(before));
  });

  test('movement while paused is not counted', () {
    final t = DistanceTracker();
    for (var s = 0; s <= 10; s++) {
      t.addFix(fixAt(s * 4.0, s * 1000));
    }
    final paused = t.distanceAt(10000);
    t.pause();
    t.addFix(fixAt(300, 60000));
    expect(t.distanceAt(60000), paused);
    t.resume();
    t.addFix(fixAt(300, 61000));
    t.addFix(fixAt(310, 62000));
    expect(t.distanceAt(62000), closeTo(paused + 10, 1));
  });

  test('restore keeps the distance but needs a new fix', () {
    final t = DistanceTracker();
    for (var s = 0; s <= 10; s++) {
      t.addFix(fixAt(s * 4.0, s * 1000));
    }
    final r = DistanceTracker()..restore(t.toJson());
    expect(r.distanceAt(0), t.distanceAt(10000));
    expect(r.ready, isFalse);
  });

  test('stopping with fixes still coming brings speed to 0', () {
    final t = DistanceTracker();
    for (var s = 0; s <= 20; s++) {
      t.addFix(fixAt(s * 4.0, s * 1000));
    }
    for (var s = 21; s <= 35; s++) {
      t.addFix(fixAt(80, s * 1000));
    }
    expect(t.speedAt(35000), 0);
    final d = t.distanceAt(35000);
    expect(t.distanceAt(45000), d);
  });

  test('speed holds through a signal gap', () {
    final t = DistanceTracker();
    for (var s = 0; s <= 20; s++) {
      t.addFix(fixAt(s * 4.0, s * 1000));
    }
    expect(t.speedAt(35000), closeTo(4, 0.2));
    expect(t.distanceAt(35000), closeTo(80 + 60, 3));
    expect(t.speedAt(20000 + DistanceTracker.maxExtrapolateMs + 1000), 0);
  });

  test('a lasting jump re-anchors without adding the jump', () {
    final t = DistanceTracker();
    for (var s = 0; s <= 10; s++) {
      t.addFix(fixAt(s * 4.0, s * 1000));
    }
    final before = t.distanceAt(10000);
    // The position is now 500 m away and stays consistent there.
    for (var s = 11; s <= 25; s++) {
      t.addFix(fixAt(540 + (s - 11) * 4.0, s * 1000));
    }
    final after = t.distanceAt(25000);
    expect(after - before, lessThan(60));
    expect(after - before, greaterThan(30));
  });

  group('restart', () {
    DistanceTracker running() {
      final t = DistanceTracker();
      for (var s = 0; s <= 10; s++) {
        t.addFix(fixAt(s * 4.0, s * 1000));
      }
      return t;
    }

    test('measures on from the saved fix across the gap', () {
      final saved = running().toJson(); // 40 m at 10 s
      // Down for 10 s while still running at 4 m/s.
      final r = DistanceTracker()..restore(saved);
      expect(r.distanceAt(20000), closeTo(40, 0.5));
      r.addFix(fixAt(80, 20000));
      expect(r.distanceAt(20000), closeTo(80, 0.5));
      r.addFix(fixAt(88, 22000));
      expect(r.distanceAt(22000), closeTo(88, 0.5));
    });

    test('a saved estimate is not counted twice and never goes back', () {
      final t = running();
      final shown = t.distanceAt(13000); // estimated past the last fix
      expect(shown, greaterThan(41));
      final r = DistanceTracker()..restore(t.toJson());
      expect(r.distanceAt(13000), shown);
      r.addFix(fixAt(52, 13000));
      expect(r.distanceAt(13000), closeTo(52, 0.5));
      expect(r.distanceAt(13000), greaterThanOrEqualTo(shown));
    });

    test('old saved data without a fix keeps the distance only', () {
      final r = DistanceTracker()..restore({'total': 50});
      expect(r.distanceAt(0), 50);
      r.addFix(fixAt(500, 1000)); // far away: becomes the new start
      expect(r.distanceAt(1000), 50);
      r.addFix(fixAt(508, 2000));
      expect(r.distanceAt(2000), closeTo(58, 0.5));
    });

    test(
      'paused tracker saves no fix, so movement while down is not added',
      () {
        final t = running()..pause();
        final json = t.toJson();
        expect(json.containsKey('anchor'), isFalse);
        final r = DistanceTracker()..restore(json);
        r.addFix(fixAt(200, 60000));
        expect(r.distanceAt(60000), closeTo(40, 0.5));
      },
    );

    test('bad saved data is ignored', () {
      for (final bad in [
        {'total': -1},
        {'total': double.nan},
        {'total': 'x'},
      ]) {
        expect((DistanceTracker()..restore(bad)).distanceAt(0), 0);
      }
      final r = DistanceTracker()
        ..restore({
          'total': 10,
          'reported': double.infinity,
          'anchor': [999, 121.5, 5, 0],
        });
      expect(r.distanceAt(0), 10);
      r.addFix(fixAt(500, 1000));
      expect(r.distanceAt(1000), 10);
    });

    test('a clock that goes back starts again instead of stalling', () {
      final r = DistanceTracker()..restore(running().toJson());
      r.addFix(fixAt(44, 5000)); // earlier than the saved fix
      r.addFix(fixAt(52, 7000));
      expect(r.distanceAt(7000), closeTo(48, 0.5));
    });
  });
}
