/// Turns raw GPS fixes into a running distance. Pure Dart, so it is unit
/// tested without a device.
library;

import 'dart:math' as math;

import 'workout_plan.dart';

/// One location reading.
class GpsFix {
  const GpsFix({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.timeMs,
  });

  final double lat;
  final double lon;

  /// Horizontal accuracy radius reported by the device.
  final double accuracyM;

  /// Wall-clock time the fix was received, in milliseconds since epoch.
  final int timeMs;
}

/// Great-circle distance in metres.
double haversineM(double lat1, double lon1, double lat2, double lon2) {
  const earthRadiusM = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.pow(math.sin(dLon / 2), 2);
  return 2 * earthRadiusM * math.asin(math.min(1, math.sqrt(a)));
}

/// Accumulates distance from GPS fixes:
/// - fixes less accurate than [maxAccuracyM] are dropped;
/// - movement shorter than the noise floor doesn't move the anchor, so
///   standing still adds nothing while slow walking still adds up;
/// - jumps implying more than [maxSpeedMps] are treated as outliers;
/// - between fixes, and through short signal gaps, distance is extrapolated
///   from recent speed, for at most [maxExtrapolateMs];
/// - the reported distance never decreases.
class DistanceTracker {
  static const maxAccuracyM = 25.0;
  static const readyAccuracyM = 20.0;
  static const minStepM = 4.0;
  static const maxSpeedMps = 12.0;
  static const lostAfterMs = 5000;
  static const maxExtrapolateMs = 30000;
  static const speedWindowMs = 10000;

  /// Below this the runner is treated as stopped: no pace, no prediction.
  static const minMovingSpeedMps = 0.5;

  /// After this many outliers in a row the position really moved (e.g. the
  /// first fix was off): start again from there without adding the jump.
  static const reanchorAfterOutliers = 3;

  double _total = 0;
  double _reported = 0;
  GpsFix? _anchor;
  int? _anchorTimeMs;
  int? _lastUsableMs;
  bool _ready = false;
  bool _paused = false;
  int _outliers = 0;

  /// (time, total) after each accepted step, for speed.
  final List<(int, double)> _history = [];

  /// True once a fix accurate enough to start a distance step has arrived.
  bool get ready => _ready;

  GpsStatus statusAt(int nowMs) {
    if (!_ready) return GpsStatus.searching;
    final last = _lastUsableMs;
    if (last == null || nowMs - last > lostAfterMs) return GpsStatus.lost;
    return GpsStatus.ok;
  }

  void addFix(GpsFix fix) {
    if (fix.accuracyM > maxAccuracyM || fix.accuracyM.isNaN) return;
    _lastUsableMs = fix.timeMs;
    if (fix.accuracyM <= readyAccuracyM) _ready = true;
    if (_paused) return;

    final anchor = _anchor;
    if (anchor == null) {
      _setAnchor(fix);
      return;
    }
    final dt = fix.timeMs - anchor.timeMs;
    if (dt < 0) {
      // The clock went back: start again from here.
      _history.clear();
      _setAnchor(fix);
      return;
    }
    if (dt == 0) return;
    final d = haversineM(anchor.lat, anchor.lon, fix.lat, fix.lon);
    if (d / (dt / 1000) > maxSpeedMps) {
      if (++_outliers >= reanchorAfterOutliers) {
        _outliers = 0;
        _history.clear();
        _setAnchor(fix);
      }
      return;
    }
    _outliers = 0;
    final noise = math.max(
      minStepM,
      math.min(fix.accuracyM, anchor.accuracyM) / 2,
    );
    if (d < noise) return;

    _total += d;
    _setAnchor(fix);
    _history.add((fix.timeMs, _total));
    _history.removeWhere((e) => fix.timeMs - e.$1 > speedWindowMs * 2);
  }

  void _setAnchor(GpsFix fix) {
    _anchor = fix;
    _anchorTimeMs = fix.timeMs;
    if (_history.isEmpty) _history.add((fix.timeMs, _total));
  }

  /// Recent speed in m/s. Fixes that show no movement slow it down towards
  /// 0 (the runner stopped); a signal gap holds it, for at most
  /// [maxExtrapolateMs] (still running, just not seen).
  double speedAt(int nowMs) {
    if (_paused || _history.isEmpty) return 0;
    final lastMove = _history.last.$1;
    final lastFix = _lastUsableMs ?? lastMove;
    final ref = math.min(nowMs, math.max(lastMove, lastFix));
    if (nowMs - ref > maxExtrapolateMs) return 0;
    (int, double)? oldest;
    for (final e in _history) {
      if (ref - e.$1 <= speedWindowMs) {
        oldest = e;
        break;
      }
    }
    if (oldest == null) return 0;
    final dt = ref - oldest.$1;
    if (dt < 2000) return 0;
    final speed = (_total - oldest.$2) / (dt / 1000);
    return speed < minMovingSpeedMps ? 0 : speed;
  }

  /// Seconds per kilometre, or null while stopped.
  int? paceSecPerKmAt(int nowMs) {
    final v = speedAt(nowMs);
    return v <= 0 ? null : (1000 / v).round();
  }

  /// Distance so far, including an estimate since the last accepted fix.
  double distanceAt(int nowMs) {
    if (!_paused) {
      final since = _anchorTimeMs;
      var estimate = _total;
      if (since != null && nowMs > since) {
        final gap = math.min(nowMs - since, maxExtrapolateMs);
        estimate += speedAt(nowMs) * gap / 1000;
      }
      if (estimate > _reported) _reported = estimate;
    }
    return _reported;
  }

  /// Stops counting; movement while paused is never added.
  void pause() {
    _paused = true;
    _anchor = null;
    _anchorTimeMs = null;
    _history.clear();
    // Fold any estimate into the confirmed total so it isn't lost.
    _total = math.max(_total, _reported);
  }

  void resume() => _paused = false;

  /// With an anchor, the confirmed total is saved next to it so a restored
  /// tracker can measure on from that point; the estimate is kept apart so
  /// it isn't counted twice. Without one, the estimate is folded in.
  Map<String, Object?> toJson() {
    final a = _anchor;
    if (a == null) return {'total': math.max(_total, _reported)};
    return {
      'total': _total,
      'reported': _reported,
      'anchor': [a.lat, a.lon, a.accuracyM, a.timeMs],
    };
  }

  /// Restores the distance after a service restart. GPS readiness is not
  /// restored: a new fix is needed. The first fix measures on from the
  /// saved anchor, so the time since the last save, and while the service
  /// was down, still counts (as a straight line).
  void restore(Object? json) {
    if (json is! Map) return;
    final t = json['total'];
    if (t is! num || t < 0 || !t.isFinite) return;
    _total = t.toDouble();
    final r = json['reported'];
    _reported = r is num && r.isFinite && r > _total ? r.toDouble() : _total;
    final a = json['anchor'];
    if (a is List && a.length == 4) {
      final [lat, lon, acc, time] = a;
      if (lat is num &&
          lon is num &&
          acc is num &&
          time is int &&
          lat.abs() <= 90 &&
          lon.abs() <= 180 &&
          acc >= 0 &&
          acc <= maxAccuracyM) {
        _setAnchor(
          GpsFix(
            lat: lat.toDouble(),
            lon: lon.toDouble(),
            accuracyM: acc.toDouble(),
            timeMs: time,
          ),
        );
      }
    }
  }
}
