// Local appearance only. Nothing from this profile goes into GPS or group uploads.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const pigments = <int>[
  0xf83814,
  0x193451,
  0xf9feff,
  0x21f0e4,
  0x007bd6,
  0xffaf1e,
  0x121726,
  0x8471ff,
  0xfa4e92,
  0xcaff36,
  0x136b63,
  0xc6a67e,
  0x9b2542,
  0xd1ddf8,
  0x784025,
  0x565c71,
];
const pigmentNames = [
  'Flare',
  'Navy',
  'Snow',
  'Glacier',
  'Cobalt',
  'Honey',
  'Ink',
  'Iris',
  'Dragonfruit',
  'Lime',
  'Pine',
  'Sand',
  'Merlot',
  'Mist',
  'Chestnut',
  'Slate',
];
const gearLabels = [
  'Jacket',
  'Pants',
  'Helmet',
  'Skis',
  'Goggles',
  'Trim',
  'Gloves',
  'Boots',
  'Pack',
  'Hair',
];
const outfits = <String, List<int>>{
  'Patrol red': [0, 1, 2, 3, 4, 2, 6, 2, 1, 14],
  'Aurora': [7, 6, 13, 9, 8, 9, 7, 13, 3, 6],
  'Yuzu': [9, 10, 6, 0, 5, 6, 10, 2, 1, 14],
  'Alpenglow': [8, 12, 5, 8, 7, 5, 6, 5, 4, 5],
  'Midnight': [6, 6, 6, 3, 3, 15, 6, 6, 15, 6],
  'Cloud nine': [2, 13, 4, 7, 0, 4, 4, 2, 7, 11],
  'Evergreen': [10, 11, 11, 5, 5, 11, 6, 10, 14, 14],
};

class SkiKit {
  List<int> colors = List.of(outfits.values.first);
  int identity = 0, cut = 0, hair = 0, pattern = 0;
  double size = 1, stature = 1, build = 1, length = 1;
  // Independent of body height. Preserve old scale adjustments as fine trim.
  int scalePreset = 1;
  double get markerFactor => [.25, .48, .82][scalePreset] * size;
  bool pack = true, poles = true, cam = false, scarf = false;
  // Older saved looks have none of these keys and stay on skis in boots.
  bool board = false, goofy = false, sandals = false;
  double boardLength = 1;
  String get sport => board ? 'Snowboard' : 'Skis';
  String gear(int i) => i == 3 && board ? 'Board' : gearLabels[i];
  int rgb(int i) => pigments[colors[i]];
  double get shoulder => [1.0, .9, 1.1, .98][cut];
  double get waist => [1.0, .82, 1.04, 1.14][cut];
  double get hip => [1.0, 1.11, .96, 1.08][cut];
  SkiKit();
  Map<String, dynamic> json() => {
    'colors': colors,
    'identity': identity,
    'cut': cut,
    'hair': hair,
    'pattern': pattern,
    'size': size,
    'scalePreset': scalePreset,
    'stature': stature,
    'build': build,
    'length': length,
    'pack': pack,
    'poles': poles,
    'cam': cam,
    'scarf': scarf,
    'ride': board ? 'board' : 'ski',
    'goofy': goofy,
    'boardLength': boardLength,
    'sandals': sandals,
  };
  SkiKit copy() => SkiKit.read(json());
  factory SkiKit.read(dynamic raw) {
    final k = SkiKit();
    if (raw is! Map) return k;
    final c = raw['colors'];
    if (c is List &&
        c.length == gearLabels.length &&
        c.every((v) => v is int && v >= 0 && v < pigments.length)) {
      k.colors = List<int>.from(c);
    }
    int idx(String key) => raw[key] is int ? (raw[key] as int).clamp(0, 3) : 0;
    double value(String key, double lo, double hi) =>
        raw[key] is num && (raw[key] as num).isFinite
        ? (raw[key] as num).toDouble().clamp(lo, hi)
        : 1;
    k.identity = idx('identity');
    k.cut = idx('cut');
    k.hair = idx('hair');
    k.pattern = idx('pattern');
    k.scalePreset = raw['scalePreset'] is int
        ? (raw['scalePreset'] as int).clamp(0, 2)
        : 1;
    k.size = value('size', .55, 1.55);
    k.stature = value('stature', .85, 1.15);
    k.build = value('build', .8, 1.25);
    k.length = value('length', .8, 1.15);
    k.pack = raw['pack'] != false;
    k.poles = raw['poles'] != false;
    k.cam = raw['cam'] == true;
    k.scarf = raw['scarf'] == true;
    k.board = raw['ride'] == 'board';
    k.goofy = raw['goofy'] == true;
    k.boardLength = value('boardLength', .85, 1.15);
    k.sandals = raw['sandals'] == true;
    return k;
  }
}

class Locker {
  static final worn = ValueNotifier<SkiKit>(SkiKit());
  static const key = 'drift.kit1';
  static List<SkiKit?> slots = List.filled(3, null);
  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final r = jsonDecode(p.getString(key) ?? '{}');
      worn.value = SkiKit.read(r['worn']);
      final items = r['slots'];
      slots = List.generate(
        3,
        (i) => items is List && i < items.length && items[i] != null
            ? SkiKit.read(items[i])
            : null,
      );
    } catch (_) {
      worn.value = SkiKit();
      slots = List.filled(3, null);
    }
  }

  /// Change only what is ridden, keeping the outfit, body and saved looks.
  static Future<bool> ride({bool? board, bool? goofy}) => save(
    worn.value.copy()
      ..board = board ?? worn.value.board
      ..goofy = goofy ?? worn.value.goofy,
    slots,
  );

  static Future<bool> save(SkiKit kit, List<SkiKit?> presets) async {
    try {
      final p = await SharedPreferences.getInstance();
      final ok = await p.setString(
        key,
        jsonEncode({
          'worn': kit.json(),
          'slots': presets.map((k) => k?.json()).toList(),
        }),
      );
      if (ok) {
        slots = presets.map((k) => k?.copy()).toList();
        worn.value = kit.copy();
      }
      return ok;
    } catch (_) {
      return false;
    }
  }
}
