// Local display settings only. No coupling to GPS, equipment or saved runs.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'kit.dart';

enum ReplayShape {
  rider('Rider'),
  badge('Badge'),
  dot('Dot'),
  arrow('Arrow'),
  chevron('Chevron'),
  triangle('Triangle'),
  ring('Ring'),
  diamond('Diamond'),
  pin('Pin'),
  target('Target'),
  bolt('Bolt'),
  hidden('Hidden');

  const ReplayShape(this.title);
  final String title;
  bool get model => this == rider || this == badge;
  bool get directional => this == arrow || this == chevron || this == triangle;
}

enum TailStyle { off, fade, dots }

class ReplayStyle {
  ReplayShape shape;
  int pigment, edge, seconds;
  double scale;
  bool halo, bySpeed, course;
  TailStyle tail;
  ReplayStyle({
    this.shape = ReplayShape.rider,
    this.pigment = 3,
    this.edge = 1,
    this.seconds = 6,
    this.scale = 1,
    this.halo = false,
    this.bySpeed = false,
    this.course = true,
    this.tail = TailStyle.off,
  });
  Map<String, Object> toJson() => {
    'shape': shape.name,
    'pigment': pigment,
    'edge': edge,
    'seconds': seconds,
    'scale': scale,
    'halo': halo,
    'bySpeed': bySpeed,
    'course': course,
    'tail': tail.name,
  };
  ReplayStyle copy() => ReplayStyle.read(toJson());
  factory ReplayStyle.read(Object? value) {
    if (value is! Map) return ReplayStyle();
    int number(String k, int max, int fallback) =>
        value[k] is int && value[k] >= 0 && value[k] <= max
        ? value[k]
        : fallback;
    final size = value['scale'];
    return ReplayStyle(
      shape: ReplayShape.values.firstWhere(
        (e) => e.name == value['shape'],
        orElse: () => ReplayShape.rider,
      ),
      pigment: number('pigment', pigments.length - 1, 3),
      edge: number('edge', 2, 1),
      seconds: number('seconds', 15, 6).clamp(1, 15),
      scale: size is num && size.isFinite ? size.toDouble().clamp(.5, 2) : 1,
      halo: value['halo'] == true,
      bySpeed: value['bySpeed'] == true,
      course: value['course'] != false,
      tail: TailStyle.values.firstWhere(
        (e) => e.name == value['tail'],
        orElse: () => TailStyle.off,
      ),
    );
  }
}

class ReplayStyles {
  static const key = 'drift.replay.style.1';
  static final current = ValueNotifier(ReplayStyle());
  static Future<void> load() async {
    try {
      current.value = ReplayStyle.read(
        jsonDecode(
          (await SharedPreferences.getInstance()).getString(key) ?? '{}',
        ),
      );
    } catch (_) {
      current.value = ReplayStyle();
    }
  }

  static Future<bool> save(ReplayStyle style) async {
    final next = style.copy();
    try {
      final ok = await (await SharedPreferences.getInstance()).setString(
        key,
        jsonEncode(next),
      );
      if (ok) current.value = next;
      return ok;
    } catch (_) {
      return false;
    }
  }
}
