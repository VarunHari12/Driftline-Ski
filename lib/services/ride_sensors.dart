// Opt-in, local motion estimates. No raw sensor stream stored.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'wrist.dart';

import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tracking_service.dart';
import 'ride_power.dart';

class FlightMeter {
  int? start, last, end;
  int cool = 0;
  int? landed;
  int? sample(int ms, double g, bool moving) {
    if (last == null || ms - last! > 90 || ms <= last! || !moving) {
      start = end = null;
    }
    last = ms;
    if (!moving || ms < cool) return null;
    if (end != null) {
      final duration = end! - start!;
      if (ms - end! > 230) {
        start = end = null;
      } else if (g > 1.65) {
        landed = end;
        start = end = null;
        cool = ms + 1000;
        return duration;
      }
      return null;
    }
    if (g < .42) {
      start ??= ms;
      return null;
    }
    if (start != null) {
      final dt = ms - start!;
      if (dt >= 240 && dt < 2200) {
        if (g > 1.65) {
          start = null;
          landed = ms;
          cool = ms + 1000;
          return dt;
        }
        end = ms;
      } else {
        start = null;
      }
    }
    return null;
  }
}

class RideSensors {
  static RideSensors? instance;
  final TrackingService tracking;
  final SharedPreferences prefs;
  StreamSubscription<AccelerometerEvent>? stream;
  bool get enabled => prefs.getBool('drift.motion') ?? false;
  bool unavailable = false;
  RideSensors(this.tracking, this.prefs);
  static Future<void> bind(TrackingService service) async {
    final s = RideSensors(service, await SharedPreferences.getInstance());
    instance = s;
    if (Platform.isIOS) {
      s.wrist = WristLink(service, s.prefs);
      unawaited(s.wrist!.bind());
    }
    service.addListener(s.update);
    RidePower.shared.addListener(s.gate);
    service.backgroundMotionFix = () {
      s.wrist?.publish();
      if (s.enabled) s.gate();
    };
    s.update();
  }

  Future<void> enable(bool v) async {
    await prefs.setBool('drift.motion', v);
    update();
  }

  List<int> jumps(int day) => [
    for (final v in prefs.getStringList('air.$day') ?? <String>[])
      if (int.tryParse(v) != null) int.parse(v),
  ];
  List<String> stamps(int day) =>
      prefs.getStringList('drift.airTimes.$day') ?? const [];
  Future<void> clear(int day) async {
    await prefs.remove('air.$day');
    await prefs.remove('drift.airTimes.$day');
  }

  WristLink? wrist;
  void update() {
    final rec = tracking.isRecording;
    wrist?.publish();
    if (rec) unawaited(RidePower.shared.refresh());
    gate();
  }

  int _period = 0;
  static int? samplePeriod({
    required bool enabled,
    required bool recording,
    required bool saving,
    required double speed,
    required int ageMs,
    required double accuracy,
  }) {
    if (!recording ||
        !enabled ||
        !speed.isFinite ||
        speed < (saving ? 3.0 : 1.5) ||
        ageMs.abs() > (saving ? 4500 : 8000) ||
        !accuracy.isFinite ||
        accuracy <= 0 ||
        accuracy >= 25) {
      return null;
    }
    return saving ? 40 : 20;
  }

  void gate() {
    final now = DateTime.now(), rec = tracking.isRecording;
    final fix = tracking.lastFix;
    // No 50 Hz listener while stopped. Keep a generous margin below the
    // 4 m/s jump threshold so it can settle before an eligible event.
    final saving = RidePower.shared.saving;
    final period = fix == null
        ? null
        : samplePeriod(
            enabled: enabled,
            recording: rec,
            saving: saving,
            speed: fix.speed,
            ageMs: now.millisecondsSinceEpoch - fix.t,
            accuracy: fix.accuracy,
          );
    if (period == null || _period != period) {
      stream?.cancel();
      stream = null;
    }
    if (period == null || stream != null || unavailable) return;
    _period = period;
    final meter = FlightMeter();
    try {
      stream =
          accelerometerEventStream(
            samplingPeriod: Duration(milliseconds: period),
          ).listen(
            (e) {
              final p = tracking.lastFix;
              if (!tracking.isRecording || p == null || !enabled) return;
              final ms = e.timestamp.millisecondsSinceEpoch;
              if ((ms - p.t).abs() > (saving ? 4500 : 8000)) {
                gate();
                return;
              }
              final duration = meter.sample(
                ms,
                sqrt(e.x * e.x + e.y * e.y + e.z * e.z) / 9.80665,
                (ms - p.t).abs() < 4000 &&
                    p.speed >= 4 &&
                    p.accuracy > 0 &&
                    p.accuracy < 25,
              );
              if (duration != null) {
                final day = tracking.today;
                // No coordinates or raw sensor samples. Associate with GPS by time on replay only.
                unawaited(
                  prefs.setStringList('drift.airTimes.$day', [
                    ...stamps(day),
                    '${meter.landed}:$duration',
                  ]),
                );
                unawaited(
                  prefs.setStringList('air.$day', [
                    ...jumps(day).map((v) => '$v'),
                    '$duration',
                  ]),
                );
              }
            },
            onError: (Object e) {
              unavailable = true;
            },
            cancelOnError: true,
          );
    } catch (_) {
      unavailable = true;
    }
  }
}
