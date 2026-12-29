// No rendezvous service. The invitation carries the group capability and
// local addresses. Every phone sends only its OWN fix directly to peers.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'api.dart';
import 'models.dart';

const localGroup = 'nearby:v1';
typedef _Json = Map<String, dynamic>;
String _pack(List<int> b) => base64Url.encode(b).replaceAll('=', '');
List<int> _bytes(String s) => base64Url.decode(base64Url.normalize(s));
String _random(int n) {
  final r = Random.secure();
  return _pack(List.generate(n, (_) => r.nextInt(256)));
}

String _label(String s, int n) => String.fromCharCodes(
  s.replaceAll(RegExp(r'[\x00-\x1f\u202A-\u202E]'), ' ').trim().runes.take(n),
);
bool privateAddress(String s) {
  final ip = InternetAddress.tryParse(s);
  if (ip == null || ip.type != InternetAddressType.IPv4 || ip.address != s) {
    return false;
  }
  final b = ip.rawAddress;
  return b.last != 255 &&
      (b[0] == 10 ||
          b[0] == 172 && b[1] >= 16 && b[1] <= 31 ||
          b[0] == 192 && b[1] == 168);
}

class Pass {
  final String token, addresses, code;
  Pass(this.token, this.addresses, this.code);
  static Pass? parse(String s) {
    try {
      final m = RegExp(r'DL1\.([\w-]{43})\.([\w-]{8})\.([\d,.-]+)\.END')
          .firstMatch(s);
      if (m == null || _bytes(m[1]!).length != 32) return null;
      final a = m[3]!;
      if (a != '-' &&
          (a.split(',').length > 4 || !a.split(',').every(privateAddress))) {
        return null;
      }
      return Pass(m[1]!, a, m[2]!);
    } catch (_) {
      return null;
    }
  }
}

class Nearby implements FriendsApiV2 {
  Nearby({this.port = 47361, this.loopbackId, int Function()? clock})
    : _clock = clock ?? _wall;
  static int _wall() => DateTime.now().millisecondsSinceEpoch;
  final int Function() _clock;
  int get now => _clock();
  final int port;
  // For integration tests only. Production never sends to loopback.
  final int? loopbackId;
  bool get loopback => loopbackId != null;
  String _source(Datagram d) => loopback
      ? d.address.address.replaceFirst('127.0.0.', '192.168.55.')
      : d.address.address;
  InternetAddress _target(String ip) =>
      InternetAddress(loopback ? '127.0.0.${ip.split('.').last}' : ip);
  final _box = Chacha20.poly1305Aead();
  GroupCredentials? _c;
  RawDatagramSocket? _socket;
  Directory? directory;
  bool _binding = false;
  int _epoch = 0, _lastStamp = 0, _checked = 0;
  List<String> addresses = [];
  String? get invite {
    final c = _c;
    if (c == null) return null;
    return 'DL1.${c.groupToken}.${c.code}.${addresses.isEmpty ? '-' : addresses.take(4).join(',')}.END';
  }

  String get connection {
    if (_socket == null) return 'Local connection unavailable';
    if (addresses.isEmpty) return 'Join Wi-Fi or a hotspot';
    final n = _heard.values.where((t) => now - t < 20000).length;
    return n > 0 ? '$n in contact · Wi-Fi' : 'Waiting for nearby phones';
  }

  final _heard = <String, int>{};
  final _peers = <String, int>{};
  final _remote = <String, _Json>{};
  final _seq = <String, int>{};
  _Json _meet = {}, _title = {}, _self = {};
  int _rev = 0;
  void _reset() {
    _epoch++;
    _socket?.close();
    _socket = null;
    _c = null;
    _remote.clear();
    _seq.clear();
    _heard.clear();
    _peers.clear();
    _meet = {};
    _title = {};
    _self = {};
    addresses = [];
    _checked = 0;
    _rev++;
  }

  void dispose() => _reset();
  int _stamp() => _lastStamp = max(now, _lastStamp + 1);
  bool _allowed(String ip) => privateAddress(ip);
  void _add(String ip, int p) {
    if (!_allowed(ip) ||
        (!loopback && p != port) ||
        _peers.length >= 32 && !_peers.containsKey(ip)) {
      return;
    }
    _peers[ip] = p;
  }

  Future<void> _network() async {
    if (_binding || _c == null) return;
    final epoch = _epoch;
    _binding = true;
    try {
      if (now - _checked > 15000 || addresses.isEmpty) {
        final interfaces = loopback
            ? <NetworkInterface>[]
            : await NetworkInterface.list(type: InternetAddressType.IPv4);
        if (epoch != _epoch) return;
        addresses = loopback
            ? ['192.168.55.$loopbackId']
            : [
                for (final i in interfaces)
                  if (!RegExp('^(pdp_ip|rmnet|ccmni|tun|utun|ipsec|v4-rmnet)')
                      .hasMatch(i.name))
                    for (final a in i.addresses)
                      if (privateAddress(a.address)) a.address,
              ];
        _checked = now;
      }
      if (_socket != null) return;
      final socket = await RawDatagramSocket.bind(
        loopback
            ? InternetAddress('127.0.0.$loopbackId')
            : InternetAddress.anyIPv4,
        port,
        reuseAddress: false,
        ttl: 1,
      );
      if (epoch != _epoch) {
        socket.close();
        return;
      }
      _socket = socket;
      socket.writeEventsEnabled = false;
      socket.listen(
        (e) {
          if (e != RawSocketEvent.read || epoch != _epoch) return;
          final d = socket.receive();
          if (d != null &&
              _allowed(_source(d)) &&
              d.data.length <= 4096 &&
              (loopback || d.port == port)) {
            unawaited(_receive(d.data, d));
          }
        },
        onError: (_) {
          if (_socket == socket) {
            _socket = null;
            socket.close();
          }
        },
        onDone: () {
          if (_socket == socket) {
            _socket = null;
          }
        },
      );
    } catch (_) {
      /* Recheck after permission or Wi-Fi changes. */
    } finally {
      _binding = false;
    }
  }

  static bool valid(GroupCredentials? c) =>
      c != null &&
      c.serverUrl == localGroup &&
      Pass.parse('DL1.${c.groupToken}.${c.code}.-.END') != null &&
      RegExp(r'^[\w-]{16}$').hasMatch(c.memberId);
  Future<void> open(GroupCredentials c, String name) async {
    if (!valid(c)) throw const FormatException('Not a local group');
    _reset();
    _c = c;
    _title = {'v': 0, 'by': '', 'name': c.groupName};
    _self = {'id': c.memberId, 'name': _label(name, 32)};
    for (final ip in c.memberSecret.split(',')) {
      _add(ip, port);
    }
    await _restore();
    await _network();
  }

  @override
  Future<GroupCredentials> createGroup({
    required String serverUrl,
    required String name,
    String? groupName,
  }) async {
    final c = GroupCredentials(
      serverUrl: localGroup,
      code: _random(6),
      groupName: _label(groupName ?? 'Ski group', 40),
      groupToken: _random(32),
      memberId: _random(12),
      memberSecret: '-',
    );
    await open(c, name);
    _title.addAll({'v': _stamp(), 'by': c.memberId});
    await _save();
    return c;
  }

  @override
  Future<GroupCredentials> joinGroup({
    required String serverUrl,
    required String code,
    required String name,
  }) async {
    final p = Pass.parse(code);
    if (p == null) {
      throw const ApiException(
        null,
        'local',
        'Paste a complete DL1 invitation.',
      );
    }
    final c = GroupCredentials(
      serverUrl: localGroup,
      code: p.code,
      groupName: 'Nearby group',
      groupToken: p.token,
      memberId: _random(12),
      memberSecret: p.addresses,
    );
    await open(c, name);
    await pulse();
    return c;
  }

  Future<void> reconnect(String text) async {
    final p = Pass.parse(text);
    if (p == null || p.token != _c?.groupToken || p.code != _c?.code) {
      throw const FormatException('Use this group’s invitation.');
    }
    for (final ip in p.addresses.split(',')) {
      _add(ip, port);
    }
    _checked = 0;
    await pulse();
    await _save();
  }

  Future<List<int>> _seal(_Json data) async => (await _box.encrypt(
    utf8.encode(jsonEncode(data)),
    secretKey: SecretKey(_bytes(_c!.groupToken)),
  )).concatenation();
  Future<_Json> _read(List<int> b) async => jsonDecode(
    utf8.decode(
      await _box.decrypt(
        SecretBox.fromConcatenation(b, nonceLength: 12, macLength: 16),
        secretKey: SecretKey(_bytes(_c!.groupToken)),
      ),
    ),
  ) as _Json;
  File? get _file => directory == null || _c == null
      ? null
      : File('${directory!.path}/circle-${_c!.memberId}.dat');
  Future<void> _writes = Future.value();
  Future<void> _save() {
    final f = _file, epoch = _epoch;
    if (f == null) return Future.value();
    return _writes = _writes
        .then((_) async {
          if (epoch != _epoch) return;
          final bytes = await _seal({
            'cache': 1,
            'm': _meet,
            'n': _title,
            's': _self['status'],
            'peers': _peers,
            'remote': _remote,
            'seq': _seq,
          });
          if (epoch != _epoch) return;
          final tmp = File('${f.path}.tmp');
          await tmp.writeAsBytes(bytes);
          await tmp.rename(f.path);
        })
        .catchError((Object _) {});
  }

  Future<void> _restore() async {
    final f = _file;
    if (f == null) return;
    try {
      final d = await _read(await f.readAsBytes());
      if (d['cache'] != 1 || _file?.path != f.path) return;
      _meet = d['m'];
      _title = d['n'];
      _self['status'] = d['s'];
      (d['peers'] as Map).forEach((k, v) => _add(k, v));
      _remote.addAll((d['remote'] as Map).cast<String, _Json>());
      _seq.addAll((d['seq'] as Map).cast<String, int>());
    } catch (_) {}
  }

  // Last-write-wins registers, including clears. A deterministic tie break
  // lets peers converge after being separated. Clocks must be reasonably close.
  _Json _merge(_Json held, _Json value) {
    if (value.isEmpty) return held;
    final int t = value['v'];
    if (t > now + 30000) return held;
    final int old = held['v'] ?? -1;
    if (t < old ||
        t == old &&
            value['by'].toString().compareTo(held['by'].toString()) <= 0) {
      return held;
    }
    final pin = MeetPoint.fromJson(value);
    if (pin != null &&
        (pin.lat.abs() > 90 ||
            pin.lon.abs() > 180 ||
            (pin.time ?? 0).abs() > 8640000000000000)) {
      return held;
    }
    if (value['name'] != null && value['name'] is! String) return held;
    _lastStamp = max(_lastStamp, t);
    return value;
  }

  Future<bool> _receive(List<int> data, Datagram? d) async {
    final epoch = _epoch;
    try {
      final j = await _read(data);
      if (epoch != _epoch || j['group'] != _c?.code) return false;
      final _Json m = j['member'];
      final String id = m['id'];
      final int t = j['t'];
      if (id == _c!.memberId ||
          !RegExp(r'^[\w-]{16}$').hasMatch(id) ||
          t <= (_seq[id] ?? 0) ||
          t > now + 30000 ||
          now - t > (d == null ? 900000 : 30000) ||
          (_seq.length >= 64 && !_seq.containsKey(id))) {
        return false;
      }
      final member = GroupMember.fromJson(m)!;
      final p = member.position;
      if (p != null &&
          (p.t > t + 2000 ||
              p.t < t - 30000 ||
              p.lat.abs() > 90 ||
              p.lon.abs() > 180)) {
        return false;
      }
      final direct = d != null;
      final reply =
          direct && (!_heard.containsKey(id) || now - _heard[id]! > 15000);
      final n = _merge(_title, j['n']), meet = _merge(_meet, j['m']);
      if (n['name'] is! String) return false;
      _title = n;
      _meet = meet;
      _seq[id] = t;
      if (j['bye'] == true) {
        _heard.remove(id);
        _remote.remove(id);
        if (d != null) {
          _peers.remove(_source(d));
        }
      } else {
        if (d != null) {
          _add(_source(d), d.port);
          _heard[id] = now;
        }
        for (final ip in (j['peers'] as List).whereType<String>().take(12)) {
          if (!addresses.contains(ip)) {
            _add(ip, port);
          }
        }
        _remote[id] = {...m, 'lastSeen': p?.t, 'trail': null};
      }
      unawaited(_save());
      if (reply && j['bye'] != true) unawaited(pulse());
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<int>> _packet({bool bye = false}) {
    final t = _stamp();
    final p = SharedPosition.fromJson(_self['position']);
    if (p != null && (t - p.t > 25000 || p.t > t + 2000)) clearFix();
    return _seal({
      'group': _c!.code,
      't': t,
      'member': bye ? {'id': _c!.memberId} : _self,
      'n': _title,
      'm': _meet,
      'bye': bye,
      'peers': _peers.keys.take(12).toList(),
    });
  }

  // User-initiated handoff by QR / local file sharing needs no LAN.
  Future<String> handoff() async => 'DLC1.${_pack(await _packet())}.END';
  Future<bool> importHandoff(String text) async {
    final m = RegExp(r'DLC1\.([\w-]{40,5500})\.END').firstMatch(text);
    if (m == null) return false;
    try {
      return await _receive(_bytes(m[1]!), null);
    } catch (_) {
      return false;
    }
  }

  Future<void> pulse({bool bye = false}) async {
    final epoch = _epoch;
    await _network();
    if (epoch != _epoch ||
        _c == null ||
        _socket == null ||
        addresses.isEmpty ||
        _peers.isEmpty) {
      return;
    }
    final packet = _packet(bye: bye);
    final rev = _rev;
    final bytes = await packet;
    if (epoch != _epoch || rev != _rev) return;
    for (final e in _peers.entries) {
      if (addresses.contains(e.key)) continue;
      try {
        _socket?.send(bytes, _target(e.key), e.value);
      } catch (_) {}
    }
  }

  void clearFix() {
    _rev++;
    for (final k in ['position', 'state', 'stats', 'lastSeen']) {
      _self.remove(k);
    }
  }

  void updateFix(SharedPosition p, SharedDayStats? stats) {
    if (_c == null ||
        p.t > now + 2000 ||
        now - p.t > 20000 ||
        !p.lat.isFinite ||
        !p.lon.isFinite ||
        p.lat.abs() > 90 ||
        p.lon.abs() > 180) {
      return;
    }
    _self.addAll({
      'position': p.toJson(),
      'lastSeen': p.t,
      'stats': stats?.toJson(),
      'state': activityToWire(p.activity),
    });
  }

  MembersSnapshot get snapshot {
    final members = <GroupMember>[];
    for (final m in [_self, ..._remote.values]) {
      final g = GroupMember.fromJson(m)!;
      if (g.id != _c!.memberId && now - (_seq[g.id] ?? 0) > 86400000) continue;
      final p = g.position;
      if (p != null && now - p.t > 14400000) {
        members.add(GroupMember(id: g.id, name: g.name));
        continue;
      }
      members.add(
        p == null
            ? g
            : g.withTrail([
                TrailPoint(
                  t: p.t,
                  lat: p.lat,
                  lon: p.lon,
                  activity: p.activity,
                ),
              ]),
      );
    }
    return MembersSnapshot(
      serverTime: now,
      members: members,
      groupName: _title['name'],
      meetup: MeetPoint.fromJson(_meet),
      features: const {
        'trail',
        'stats',
        'meetup',
        'status',
        'invite',
        'groupname',
      },
    );
  }

  Future<MembersSnapshot> _change() async {
    await _save();
    await pulse();
    return snapshot;
  }

  @override
  Future<MembersSnapshot> getMembers(
    GroupCredentials c, {
    bool trail = false,
    int? trailSince,
  }) async => snapshot;
  @override
  Future<MembersSnapshot> postPositions(
    GroupCredentials c,
    List<SharedPosition> positions, {
    SharedDayStats? stats,
  }) async => snapshot; // No disk queue or replay of old fixes.
  @override
  Future<MembersSnapshot> putStats(
    GroupCredentials c,
    SharedDayStats stats,
  ) async => snapshot;
  @override
  Future<void> rename(GroupCredentials c, String name) async {
    _self['name'] = _label(name, 32);
    await _change();
  }

  @override
  Future<MembersSnapshot> renameGroup(GroupCredentials c, String name) {
    _title = {'by': c.memberId, 'v': _stamp(), 'name': _label(name, 40)};
    return _change();
  }

  @override
  Future<MembersSnapshot> setMeetup(
    GroupCredentials c, {
    required double lat,
    required double lon,
    String? label,
    int? time,
  }) {
    final t = _stamp();
    _meet = {
      'by': c.memberId,
      'byName': _self['name'],
      'at': t,
      'v': t,
      'lat': lat,
      'lon': lon,
      'time': time,
      'label': _label(label ?? '', 80),
      'expiresAt': max(t + 43200000, (time ?? 0) + 3600000),
    };
    return _change();
  }

  @override
  Future<MembersSnapshot> clearMeetup(GroupCredentials c) {
    _meet = {'by': c.memberId, 'v': _stamp()};
    return _change();
  }

  @override
  Future<MembersSnapshot> setStatus(
    GroupCredentials c,
    String text, {
    int? ttlMinutes,
  }) {
    _self['status'] = {
      'text': _label(text, 80),
      'at': now,
      'expiresAt': now + 60000 * (ttlMinutes ?? 30).clamp(1, 240),
    };
    return _change();
  }

  @override
  Future<MembersSnapshot> clearStatus(GroupCredentials c) {
    _self.remove('status');
    return _change();
  }

  @override
  Future<void> leave(GroupCredentials c) async {
    clearFix();
    final f = _file;
    try {
      await pulse(bye: true);
    } finally {
      _reset();
      await _writes;
      try {
        await f?.delete();
      } catch (_) {}
    }
  }
}
