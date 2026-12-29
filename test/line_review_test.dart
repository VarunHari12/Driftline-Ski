import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:skitracker/core/drift.dart';
import 'package:skitracker/core/map_way.dart';
import 'package:skitracker/services/mountain.dart';
import 'package:skitracker/services/mountain_route.dart';
import 'package:skitracker/services/drift_relief.dart';
import 'package:skitracker/services/access_inventory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Chair 1: an area is not a trail alignment or an entrance', () async {
    final a = await bakerPack();
    addTearDown(a.release);
    final r = a.region!;
    final d = await mountainData(a);
    final items = d['items'] as List;
    dynamic get(String n) => items.singleWhere((w) => w['name'] == n);
    final g = get('Gunsight'), p = get('Pan Face');
    for (final w in [g, p, get('Rumble Gully'), get('Upper Honkers')]) {
      expect(w['noGuide'], true);
      expect(w['approx'], true);
      expect(w['p'], hasLength(1));
      expect(w['id'], isNull);
      expect(d['refs'], isNot(contains(w['name'])));
      expect(d['pitch']['names'], isNot(contains(w['name'])));
    }
    expect(g['kind'], 'local');
    expect(g['grade'], isNull);
    expect(g['alias'], contains('Gun Sight'));
    expect(p['grade'], 'advanced');
    expect(p['kind'], 'run');
    expect(p['p'][0][0], lessThan(-1000));
    expect(get('The Chute')['grade'], 'expert');
    expect(get('Austin')['grade'], 'advanced');
    expect(get('The Canyon')['grade'], 'advanced');
    expect(get('North Face')['p'].last, get('Lower North Face')['p'].first);
    expect(get('Lower North Face')['grade'], 'intermediate');
    expect(get('8 to 5')['id'], 1150066230);
    expect(get('Lower Honkers')['id'], 147076231);
    expect(
      items.where(
        (w) => w['name'] == 'Blueberry Cat Track' && w['grade'] == 'advanced',
      ),
      hasLength(2),
    );
    expect(
      r.searchableNames,
      containsAll([
        'Gunsight',
        'Gun Sight',
        'Dolfays',
        'Pan Face',
        'Rumble Gulley',
      ]),
    );
    expect(a.ways.any((w) => w.id == 147076236 || w.name == 'Pan Face'), false);
    expect(
      (d['pitch']['lines'] as List).any((t) => t.containsKey('pan face')),
      false,
    );
    expect(
      mountainRequest(a, 0, 0, 10, 10, false).ways.any(
        (w) =>
            w.id == 147076236 ||
            w.name == 'Gunsight' ||
            w.name == 'C-3 Lift Line',
      ),
      false,
    );
    final board = await inventory(r);
    for (final n in ['Gunsight', 'Pan Face', 'Rumble Gully']) {
      final x = board.singleWhere((w) => w.name == n);
      expect(x.state, 'Unreported');
      expect(x.kind, isNot('Run'));
    }
  });
  test(
    'Community evidence never adds a graded trail or routable way',
    () async {
      int all = 0, packs = 0;
      final keys = <int>{};
      final maps = await regions();
      for (final r in maps) {
        final stub = Relief(r.lat, r.lon, r.width, 2, Float32List(4), [])
          ..region = r;
        final extra = (await mountainFeatures(stub))
            .where((w) => w['kind'] == 'terrain');
        if (extra.isEmpty) continue;
        packs++;
        for (final w in extra) {
          all++;
          expect(keys.add(w['way']), true);
          expect(w['grade'], isNull);
          expect(w['id'], isNull);
          expect(w['noGuide'], true);
          expect(w['note'], contains('OpenStreetMap'));
          expect(r.references, contains(w['name']));
          expect(r.local, contains(w['name']));
          expect((w['p'] as List).length, greaterThan(1));
        }
      }
      for (final r in maps) {
        final a = r.national ? await nationalBase(r) : await atlasPack(r);
        expect(a.ways.any((w) => keys.contains(w.id)), false, reason: r.name);
        a.release();
      }
      expect([packs, all], [94, 360]);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
  test('Resort-scoped corrections and search-only names', () async {
    for (final r in await regions()) {
      if (![
        'wa1',
        '997d7146cf',
        '79f39d52cb',
        '25da60b79e',
        'bed0e58d7f',
        '4e0a90c34d',
      ].contains(r.cacheKey)) {
        continue;
      }
      final a = await atlasPack(r);
      addTearDown(a.release);
      Piste trail(String s) =>
          a.ways.whereType<Piste>().firstWhere((w) => w.name == s);
      switch (r.cacheKey) {
        case 'wa1':
          for (final n in [
            'Screaming Babies',
            'Rabbit Ears',
            'The Doors',
            'Memorial Forest',
          ]) {
            final w = trail(n);
            expect(w.unofficial, true);
            expect(w.routable, false);
            expect(w.difficulty, isNull);
          }
          expect(r.communityRef('Fardoggle'), true);
        case '997d7146cf':
          expect(trail('Gunsight').difficulty, Difficulty.advanced);
          expect(r.local, contains('Baldy Chutes'));
          expect(r.searchableNames, contains('High Boy'));
        case '79f39d52cb':
          expect(a.ways.any((w) => w.id == 105904877), false);
          expect(r.local, contains('Husume'));
          final home = a.ways.whereType<Piste>().where(
            (w) => w.name == 'Blackcomb Home Run',
          );
          expect(home, hasLength(8));
          expect(
            home.every(
              (w) => w.contextOnly && !w.routable && w.difficulty == null,
            ),
            true,
          );
          final menu = await mountainData(a);
          expect(
            (menu['items'] as List).where(
              (w) =>
                  w['name'] == 'Blackcomb Home Run' &&
                  w['kind'] == 'terrain' &&
                  w['noGuide'] == true,
            ),
            hasLength(8),
          );
          expect(
            r.trailName(trail('Saudan Couloir')),
            contains('Couloir Extreme'),
          );
          expect(r.references, contains('Body Bag Bowl'));
          expect(r.local, isNot(contains('Body Bag Bowl')));
        case '25da60b79e':
          expect(trail('40 Mile Gully').id, 1347193549);
        case 'bed0e58d7f':
          expect(trail('Vertigo').routable, false);
        case '4e0a90c34d':
          expect(r.local, contains('Crazy Ivan 2'));
      }
    }
  });
  final path = Platform.environment['LINE_RENDER_DIR'];
  if (path != null) {
    test('export offline comparison fixtures', () async {
      for (final r in await regions()) {
        if (![
          'wa0',
          'wa1',
          '79f39d52cb',
          '997d7146cf',
          '4e0a90c34d',
          'b391d5a4b2',
        ].contains(r.cacheKey)) {
          continue;
        }
        final a = await atlasPack(r);
        final d = await mountainData(a);
        File('$path/${r.cacheKey}.json').writeAsStringSync(jsonEncode(d));
        a.release();
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
