import 'package:flutter_test/flutter_test.dart';
import 'package:skitracker/core/map_way.dart';
import 'package:skitracker/services/drift_relief.dart';
import 'package:skitracker/services/mountain.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('OSM context never enters the ski graph; geometry decodes', () async {
    final list = await regions();
    int outlines = 0, water = 0, road = 0;
    for (final r in list) {
      final items = await landLayer(r);
      final kinds = <String>{};
      for (final e in items) {
        kinds.add(e[0]);
        final path = e[2] as List;
        expect(path.length >= 4 && path.length.isEven, true);
        if (e[0] == 'edge') {
          int x = 0, z = 0;
          for (int i = 0; i < path.length; i += 2) {
            x += path[i] as int;
            z += path[i + 1] as int;
          }
          expect([x, z], [path[0], path[1]]);
        }
      }
      if (kinds.contains('edge')) outlines++;
      if (kinds.contains('road') || kinds.contains('lane')) road++;
      if (kinds.contains('river') ||
          kinds.contains('creek') ||
          kinds.contains('water')) {
        water++;
      }
    }
    expect(outlines, 546);
    expect(road, greaterThan(685));
    expect(water, greaterThan(500));
  });
  test('every building and tower layer is readable and on its map', () async {
    final list = await regions();
    int layers = 0, buildings = 0, towers = 0;
    for (final r in list) {
      final data = await builtLayer(r);
      if (data.isEmpty) continue;
      layers++;
      final limit = r.width + 4; // Half-meter units from the map center.
      for (final b in data['b'] as List? ?? const []) {
        expect(b, hasLength(8));
        expect('LHPFSTGRO'.contains(b[0]), true);
        expect(b[2], inInclusiveRange(0, 4));
        if (b[2] > 0) expect((b[1] as String).trim(), isNotEmpty);
        final p = b[7] as List;
        expect(p.length, greaterThanOrEqualTo(6));
        num x = 0, z = 0;
        for (int i = 0; i < p.length; i += 2) {
          x += p[i];
          z += p[i + 1];
          expect(x.abs() <= limit && z.abs() <= limit, true, reason: r.name);
        }
        buildings++;
      }
      for (final l in (data['l'] as Map? ?? const {}).values) {
        final t = l['t'] as List? ?? const [];
        expect(t.length.isEven, true);
        if (l['s'] != null) expect(l['s'], inInclusiveRange(1, 200));
        towers += t.length ~/ 2;
      }
    }
    expect(layers, greaterThan(680));
    expect(buildings, greaterThan(20000));
    expect(towers, greaterThan(20000));
  });

  test('Baker shows its lodges, patrol and mapped chairlift towers', () async {
    final r = (await regions()).first;
    final data = await builtLayer(r);
    final names = {for (final b in data['b'] as List) b[1]: b};
    for (final lodge in [
      'Raven Hut Lodge',
      'White Salmon Day Lodge',
      'Heather Meadows Day Lodge',
    ]) {
      expect(names[lodge][0], 'L', reason: lodge);
      expect(names[lodge][2], greaterThanOrEqualTo(3));
    }
    expect(names['Ski Patrol'][0], 'P');
    final land = await atlasPack(r);
    addTearDown(land.release);
    final chairs = land.ways.whereType<Lift>().where(
      (w) => w.type == LiftType.chairLift,
    );
    expect(chairs, hasLength(8));
    for (final w in chairs) {
      final hw = data['l']['${w.id}'];
      expect(hw['s'], 4, reason: w.name);
      expect(hw['t'], isNotEmpty, reason: w.name);
    }
  });

  test('the 3D map receives buildings, lift type and hardware', () async {
    final r = (await regions()).firstWhere(
      (r) => r.name == 'Whistler Blackcomb',
    );
    final land = await nationalBase(r);
    addTearDown(land.release);
    final data = await mountainData(land);
    final names = {for (final b in data['built']['b'] as List) b[1]};
    expect(names, containsAll(['Roundhouse Lodge', 'Glacier Creek Lodge']));
    final lifts = (data['items'] as List).where((w) => w['kind'] == 'lift');
    final p2p = lifts.firstWhere((w) => w['name'] == 'Peak 2 Peak Gondola');
    expect(p2p['cable'], 'cabin');
    expect(p2p['type'], isIn(['gondola', 'cable_car']));
    expect(lifts.where((w) => w['type'] == 'magic_carpet'), isNotEmpty);
    expect(data['built']['l']['${p2p['id']}'], isNotNull);
  });
}
