import 'dart:convert';

import '../../services/kit.dart';
import 'pov_path.dart';

// A single descent only. No timestamps identifying a day, private labels,
// location log, pin or health data are needed in the offline GPU surface.
Map<String, dynamic> rideData(LinePath line, Map<String, dynamic> controls) {
  final half = line.span * .5;
  final kit = Locker.worn.value;
  String pigment(int i) =>
      '#${(kit.rgb(i) & 0xffffff).toRadixString(16).padLeft(6, '0')}';
  return {
    'fix': [
      for (int i = 0; i < line.times.length; i++)
        [
          line.times[i],
          line.points[i].dx - half,
          line.points[i].dy - half,
          line.speeds[i],
          line.elev[i],
          line.angles[i],
        ],
    ],
    'cuts': line.cuts.toList(),
    'air': [
      for (final e in line.events)
        if (e.air > 0 && !e.personal) [e.time, e.air],
    ],
    'deck': [
      pigment(3),
      pigment(5),
      kit.board ? kit.boardLength : kit.length,
      kit.board ? (kit.goofy ? -1 : 1) : 0,
    ],
    'state': controls,
  };
}

String rideMessage(LinePath line, Map<String, dynamic> controls) =>
    jsonEncode(rideData(line, controls));
