// Power decisions never change the recorder's fix stream or alert cadence.
import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum RideMode { automatic, endurance, detail }

class RidePower extends ChangeNotifier {
  static final shared = RidePower();
  RideMode mode = RideMode.automatic;
  bool? mapOverride;
  int? percent;
  bool system = false, low = false, _reading = false;
  DateTime? _checked;
  bool get saving =>
      mode == RideMode.endurance ||
      mode == RideMode.automatic && (system || low);
  bool get mapSaving => mapOverride ?? saving;
  String get reason => mode == RideMode.endurance
      ? 'Endurance'
      : mode == RideMode.detail
      ? 'Full detail'
      : system
      ? 'Phone power saver'
      : low
      ? 'Low battery'
      : 'Automatic';
  String get summary =>
      '$reason · ${saving ? 'Saving power' : 'Normal quality'}${mapOverride != null && mapSaving != saving ? ' · Map override' : ''}';
  void restore(SharedPreferences p) {
    mode = RideMode.values.firstWhere(
      (m) => m.name == p.getString('drift.power'),
      orElse: () => RideMode.automatic,
    );
    mapOverride = p.getBool('drift.map.eco');
  }

  Future<void> choose(RideMode next) async {
    mode = next;
    mapOverride = null;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString('drift.power', next.name);
    await p.remove('drift.map.eco');
    if (next == RideMode.automatic) unawaited(refresh(force: true));
  }

  Future<void> mapChoice(bool v) async {
    mapOverride = v;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool('drift.map.eco', v);
  }

  void observe(int? value, bool? os) {
    final old = (percent, low, system);
    if (os != null) system = os;
    if (value != null && value >= 0 && value <= 100) {
      percent = value;
      low = value <= 20 || low && value < 25;
    }
    if (old != (percent, low, system)) notifyListeners();
  }

  // No battery polling timer. Check on open, resume and occasional existing
  // foreground events. Unsupported platforms leave manual selection intact.
  Future<void> refresh({bool force = false}) async {
    final now = DateTime.now();
    if (_reading ||
        !force &&
            (_checked != null &&
                    now.difference(_checked!).abs().inSeconds < 120 ||
                mode != RideMode.automatic)) {
      return;
    }
    _checked = now;
    _reading = true;
    int? value;
    bool? os;
    try {
      try {
        os = await Battery().isInBatterySaveMode.timeout(
          const Duration(seconds: 2),
        );
      } catch (_) {}
      try {
        value = await Battery().batteryLevel.timeout(
          const Duration(seconds: 2),
        );
      } catch (_) {}
      observe(value, os);
    } finally {
      _reading = false;
    }
  }
}
