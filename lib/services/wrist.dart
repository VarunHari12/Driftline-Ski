import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/track_analysis.dart';
import 'tracking_service.dart';

/// Coordinates never leave the phone through this bridge. Use SI for the
/// new watch, keep the original ft/mph fields for an older paired build.
Map<String, Object> wristSummary({
  required DayStats stats,
  required bool active,
  required int now,
  required int session,
  required String activity,
  required double speed,
  int? fix,
  double? altitude,
  double? accuracy,
}) {
  final gps =
      active &&
      fix != null &&
      now - fix >= -2000 &&
      now - fix <= 8000 &&
      speed.isFinite &&
      accuracy != null &&
      accuracy.isFinite &&
      accuracy > 0 &&
      accuracy <= 50;
  return {
    'time': now,
    'active': active,
    'session': session,
    'runs': stats.runCount,
    'lifts': stats.liftCount,
    'vertical': (stats.verticalDescentM * 3.28084).round(),
    'meters': stats.verticalDescentM.round(),
    'distance': stats.skiDistanceM.round(),
    'skiSeconds': stats.skiMs ~/ 1000,
    'liftSeconds': stats.liftMs ~/ 1000,
    'peak': stats.topSpeed,
    'activity': gps ? activity : 'unknown',
    if (gps) ...{
      'fix': fix,
      'speed': (speed * 2.23694).round(),
      'mps': speed,
      'accuracy': accuracy.round(),
      if (altitude != null && altitude.isFinite) 'alt': altitude.round(),
    },
  };
}

class WristLink {
  static const channel = MethodChannel('driftline/watch');
  static final moment = ValueNotifier(0);
  final TrackingService tracking;
  final SharedPreferences prefs;
  bool paired = false, busy = false;
  int? lastSession;
  int sent = 0;
  WristLink(this.tracking, this.prefs);
  static Future<String> status() async {
    try {
      return await channel.invokeMethod<String>('status') ??
          'Open Driftline on your iPhone.';
    } catch (_) {
      return 'Apple Watch connection unavailable.';
    }
  }

  Future<void> bind() async {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'paired') {
        paired = call.arguments == true;
        publish(force: true);
        return null;
      }
      if (call.method == 'request' && call.arguments is Map) {
        paired = true;
        return request(call.arguments as Map);
      }
      throw MissingPluginException();
    });
    try {
      paired = await channel.invokeMethod<bool>('ready') ?? false;
      publish(force: true);
    } catch (_) {
      paired = false;
    }
  }

  Map<String, Object> summary() {
    tracking.updateWristStats();
    final f = tracking.lastFix;
    return wristSummary(
      stats: tracking.todayAnalysis.stats,
      active: tracking.isRecording,
      now: DateTime.now().millisecondsSinceEpoch,
      session: tracking.wristSession,
      activity: tracking.activity.name,
      speed: tracking.currentSpeed,
      fix: f?.t,
      altitude: tracking.altitude,
      accuracy: f?.accuracy,
    );
  }

  void publish({bool force = false}) {
    if (!paired) return;
    final session = tracking.wristSession,
        now = DateTime.now().millisecondsSinceEpoch;
    if (!force &&
        lastSession == session &&
        (!tracking.isRecording || now - sent < 25000)) {
      return;
    }
    lastSession = session;
    sent = now;
    try {
      unawaited(
        channel
            .invokeMethod<void>('summary', summary())
            .catchError((Object _) {}),
      );
    } catch (_) {
      /* no effect on the GPS stream */
    }
  }

  static bool canAct(Map args, int now, int session) {
    final time = args['at'];
    return time is int &&
        now - time >= -2000 &&
        now - time <= 10000 &&
        args['session'] == session &&
        (session == 0
            ? args['cmd'] == 'start'
            : args['cmd'] == 'stop' || args['cmd'] == 'mark');
  }

  Future<Map<String, Object>> request(Map args) async {
    if (args['cmd'] == 'refresh') return summary();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (busy || !canAct(args, now, tracking.wristSession)) {
      return {...summary(), 'notice': 'Refresh and try again'};
    }
    busy = true;
    try {
      String note;
      if (args['cmd'] == 'mark') {
        final p = tracking.lastFix;
        if (p == null ||
            now - p.t > 8000 ||
            now - p.t < -2000 ||
            !p.accuracy.isFinite ||
            p.accuracy <= 0 ||
            p.accuracy > 30) {
          note = 'Waiting for precise GPS';
        } else {
          final entry = jsonEncode({
            'lat': p.lat,
            'lon': p.lon,
            't': p.t,
            'day': tracking.today,
            'tag': 'Watch mark',
            'note': 'Saved from Apple Watch',
          });
          final old = prefs.getStringList('drift.moments') ?? [];
          final ok =
              old.contains(entry) ||
              await prefs.setStringList('drift.moments', [...old, entry]);
          if (ok) moment.value++;
          note = ok ? 'Moment saved' : 'Could not save';
        }
      } else if (args['cmd'] == 'stop') {
        await tracking.stop();
        note = tracking.isRecording ? 'Check iPhone' : 'Recording stopped';
      } else {
        final started = await tracking.startFromWrist();
        note = started
            ? 'Recording started'
            : 'Open iPhone and check GPS access';
      }
      return {...summary(), 'notice': note};
    } finally {
      busy = false;
    }
  }
}
