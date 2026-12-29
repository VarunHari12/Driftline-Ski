// Read named rows, never infer operation from a headline, link or totals.
import 'dart:convert';

import 'drift.dart';
import 'operations.dart';
import 'ops_directory.dart';

String _clean(String raw) => raw
    .replaceAll(RegExp('<[^>]+>'), ' ')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&rsquo;', "'")
    .replaceAllMapped(
      RegExp(r'&#(x[\da-fA-F]+|\d+);'),
      (m) => String.fromCharCode(int.parse(m[1]!.replaceFirst('x', '0x'))),
    )
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
Board parseReport(
  Region r,
  String url,
  String raw,
  DateTime now,
  List<OpRow> inventory,
) {
  final k = r.cacheKey;
  final result = <OpRow>[];
  void put(String kind, String? name, String? status, [String note = '']) {
    if (name == null || status == null) return;
    name = _clean(name);
    if (name.isEmpty ||
        RegExp(
          r'\b(tubing|uphill|parking|nordic)\b',
          caseSensitive: false,
        ).hasMatch(name)) {
      return;
    }
    result.add(OpRow(kind, name, opState(_clean(status)), note));
  }

  String? read(String s, String pattern) =>
      RegExp(pattern, dotAll: true).firstMatch(s)?[1];
  final html = raw.replaceAll(
    RegExp(
      r'<!--.*?-->|<script\b.*?</script>|<style\b.*?</style>|<svg\b.*?</svg>',
      caseSensitive: false,
      dotAll: true,
    ),
    '',
  );
  switch (reportFormats[k]) {
    case 'sierra':
      for (final m in RegExp(
        r'<li class="wp-block-post [^>]*type-sierra_(lift|trail|park_feature|gate)\s[^>]*>(.*?)</li>',
        dotAll: true,
      ).allMatches(html)) {
        final s = m[2]!,
            kind = const {
              'lift': 'Lift',
              'trail': 'Run',
              'park_feature': 'Park',
              'gate': 'Gate',
            }[m[1]]!;
        final n = read(s, r'<h[24][^>]*wp-block-post-title[^>]*>(.*?)</h[24]>');
        if (n == null) continue;
        if (kind == 'Gate' && !RegExp(r'^Gate [1-5]$').hasMatch(n)) continue;
        put(
          kind,
          kind == 'Gate' ? 'Huckleberry $n' : n,
          read(s, r'<p class="sierra-status-badge[^>]*>([^<]*)</p>'),
          kind == 'Gate' ? 'Huckleberry Canyon • backcountry' : '',
        );
      }
      if (result.where((r) => r.kind == 'Gate').length != 5) {
        throw const FormatException();
      }
    case 'mcp':
      for (final m in RegExp(
        r'<li class="(m-lift-status-|m-filter-target m-filter-value-)([\w-]+)[^>]*>(.*?)</li>',
        dotAll: true,
      ).allMatches(html)) {
        final s = m[3]!, isLift = m[1] == 'm-lift-status-';
        final label = read(
          s,
          r'<div class="[^"]*m-status m-(?:margin-bottom m-)?status-[^>]*>([^<]*)</div>',
        );
        if (label != null && opState(label) == opState(m[2])) {
          put(
            isLift
                ? 'Lift'
                : k == '9a41cd811a' && s.contains(' Gate – Access via ')
                ? 'Gate'
                : 'Run',
            read(
              s,
              isLift
                  ? r'<h3[^>]*m-lift-header[^>]*>(.*?)</h3>'
                  : r'<h4[^>]*>(.*?)</h4>',
            ),
            label,
          );
        }
      }
    case 'drupal':
    case 'alpine':
      for (final s in html.split('data-history-node-id=').skip(1)) {
        final n = read(
          s,
          r'class="cell title">\s*<div[^>]*>[^<]*</div>\s*([^<>]+?)\s*</div>',
        );
        final type = read(s, r'class="(Trail|trail|Lift) d-flex');
        if (type == null) continue;
        put(
          type == 'Lift' ? 'Lift' : 'Run',
          n,
          read(s, r'class="cell (?:icon-cell )?status[^>]*?title="([^"]+)"') ??
              read(
                s,
                r'class="cell icon-cell status">\s*<div[^>]*title="([^"]+)"',
              ),
        );
      }
      for (final m in RegExp(
        r'component-row lift-title">\s*<div[^>]*>\s*<div[^>]*title="([^"]+)"[^>]*></div></div>([^<]+)</div>',
      ).allMatches(html)) {
        put('Lift', m[2], m[1]);
      }
    case 'card':
      for (final s in html.split('class="item ').skip(1)) {
        if (s.startsWith('lift-card lift-row')) {
          put(
            'Lift',
            read(s, r'class="lift-name">(.*?)</div>'),
            read(s, r'data-lift-status="([^"]+)"'),
          );
        }
        if (s.startsWith('trail-card trail-row') &&
            s.contains('data-forecasted="0"') &&
            !s.startsWith('trail-card trail-row" data-type="uphill')) {
          put(
            s.contains('data-type="terrain_park_trail"') ? 'Park' : 'Run',
            read(s, r'class="trail-name">([^<]+)'),
            read(s, r'data-trail-status="([^"]+)"'),
          );
        }
      }
    case 'pgri':
      for (final sec in html.split('pgri-clist pgri-clist--').skip(1)) {
        if (!sec.startsWith('lifts ') && !sec.startsWith('trails ')) continue;
        for (final s in sec.split('class="pgri-clist__row"').skip(1)) {
          final n = read(
            s,
            r'pgri-clist__name">\s*(?:<span[^>]*></span>)?\s*([^<]+)',
          );
          put(
            sec.startsWith('lifts ') ? 'Lift' : 'Run',
            n,
            read(s, r'pgri-clist__pill--[^>]*>([^<]+)'),
          );
        }
      }
    case 'table':
      // Opted-in sources only, one exact mapped name AND one explicit status cell.
      final names = <String, List<OpRow>>{};
      for (final row in inventory) {
        if (['Run', 'Lift', 'Park', 'Glade'].contains(row.kind)) {
          (names[opsNorm(row.name)] ??= []).add(row);
        }
      }
      for (final m in RegExp(
        r'<tr\b[^>]*>(.*?)</tr>',
        dotAll: true,
        caseSensitive: false,
      ).allMatches(html)) {
        final found = <OpRow>[], states = <String>[];
        for (final td in RegExp(
          r'<td\b[^>]*>(.*?)</td>',
          dotAll: true,
          caseSensitive: false,
        ).allMatches(m[1]!)) {
          final s = td[1]!, v = opsNorm(_clean(s));
          if (names.containsKey(v)) {
            found.addAll(names[v]!);
            continue;
          }
          final word = v.isEmpty ? read(s, r'<img[^>]+alt="(Open|Closed)"') : v;
          final status = switch (word) {
            'ouverte' || 'ouvert' || '🟢 ouvert-open' => 'open',
            'fermée' || 'fermé' || '🔴 fermé-closed' => 'closed',
            _ => word,
          };
          if (opState(status) != 'Unknown') states.add(status!);
        }
        if (found.length == 1 && states.length == 1) {
          final row = found.single;
          put(row.kind == 'Glade' ? 'Run' : row.kind, row.name, states.single);
        }
      }
    default:
      throw const FormatException();
  }
  final out = uniqueRows(k, result);
  if (out.where((v) => v.state != 'Unknown').length < 2) {
    throw const FormatException();
  }
  return Board(k, r.name, url, now, out);
}

// Day totals are a separate product. No assignment to any named feature.
class DayCounts {
  final DateTime date, updated;
  final String totals;
  DayCounts(this.date, this.updated, this.totals);
  factory DayCounts.parse(Region r, String raw, DateTime now) {
    final j = jsonDecode(raw);
    final d = j['data'];
    if (j['success'] != true ||
        d['resort']['slug'] != countsDirectory[r.cacheKey]) {
      throw const FormatException();
    }
    final c = d['conditions'], o = c['operations'];
    final at = DateTime.parse(c['lastUpdated']),
        date = DateTime.parse(c['reportDate']);
    if (!recent(at, now, const Duration(days: 7)) ||
        date.isAfter(now.add(const Duration(hours: 12))) ||
        now.difference(date).inDays >= 7) {
      throw const FormatException();
    }
    final values = <String>[];
    for (final t in ['Lifts', 'Trails']) {
      final n = o['open$t'], m = o['total$t'];
      if (n is int && n >= 0 && (m == null || m is int && m >= n && m > 0)) {
        values.add('$n${m == null ? "" : "/$m"} ${t.toLowerCase()}');
      }
    }
    if (values.isEmpty) throw const FormatException();
    return DayCounts(date, at, values.join(' • '));
  }
}
