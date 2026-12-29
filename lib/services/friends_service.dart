import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/friends/nearby.dart';
import '../core/friends/friend_sync.dart';
import '../core/friends/invite.dart';
import '../core/friends/models.dart';
import '../core/friends/position_queue.dart';
import '../data/settings.dart';
import 'tracking_service.dart';

/// Single direct sender for both platforms. No position backlog. Recording
/// can outlive the UI on Android; sharing intentionally cannot.
class FriendsService extends ChangeNotifier {
  final AppSettings settings;
  final TrackingService tracking;
  final Nearby api = Nearby();
  bool get local => engine.api is Nearby;
  int _allowedAfter = 0;
  bool _wasRecording = false;
  late final FriendSyncEngine engine;
  Timer? _timer;
  StreamSubscription<void>? _changeSub;
  int _visibleCount = 0;
  bool _ticking = false;

  FriendsService(this.settings, this.tracking);

  /// [dir] holds this engine's (always empty) queue file.
  Future<void> init(Directory dir) async {
    api.directory = dir;
    for (final old in ['friend_view_queue.json', 'friend_queue.json']) {
      try {
        await File(p.join(dir.path, old)).delete();
      } catch (_) {}
    }
    // Opt in again on launch. Never turn a legacy HTTP group into a peer.
    await settings.setSharingEnabled(false);
    if (!Nearby.valid(settings.group)) await settings.setGroup(null);
    if (settings.group case final c?) await api.open(c, settings.displayName);
    engine = FriendSyncEngine(
      api: api,
      queue: PositionQueue(File(p.join(dir.path, 'nearby-empty.json'))),
    );
    engine.sharingEnabled = false;
    await engine.init(settings.group);
    await engine.queue.clear();
    if (engine.inGroup) await engine.syncNow();
    watchEngine();
    tracking.addListener(_onTrackingChanged);
    _syncTimer();
  }

  /// Follow [engine]: the screens rebuild on its changes, and a new group
  /// name from a peer is stored with the membership.
  void watchEngine() {
    engine.onCredentialsChanged = (c) => unawaited(_rememberGroupName(c));
    _changeSub?.cancel();
    _changeSub = engine.changes.listen((_) => notifyListeners());
  }

  /// Store [c] only while it is still the membership on file (not one left
  /// or switched from meanwhile).
  Future<void> _rememberGroupName(GroupCredentials c) async {
    final saved = settings.group;
    if (saved == null ||
        saved.code != c.code ||
        saved.memberId != c.memberId ||
        saved.serverUrl != c.serverUrl) {
      return;
    }
    if (saved.groupName == c.groupName) return;
    await settings.setGroup(c);
  }

  bool get inGroup => engine.inGroup;
  GroupCredentials? get group => engine.credentials;

  int get pendingCount => local ? 0 : tracking.sharePending;
  void _onTrackingChanged() {
    if (_wasRecording == tracking.isRecording) return;
    _wasRecording = tracking.isRecording;
    if (!_wasRecording && local) {
      api.clearFix();
      if (settings.sharingEnabled) unawaited(setSharing(false));
    }
  }

  void _syncTimer() {
    if (!engine.inGroup) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 5), (_) => _tick());
  }

  void _sample() {
    final fix = tracking.lastFix;
    if (!settings.sharingEnabled ||
        !engine.sharingEnabled ||
        !tracking.isRecording ||
        fix == null ||
        fix.t < _allowedAfter ||
        fix.accuracy > 80) {
      api.clearFix();
      return;
    }
    final stats = tracking.todayAnalysis.stats;
    api.updateFix(
      SharedPosition(
        t: fix.t,
        lat: fix.lat,
        lon: fix.lon,
        accuracy: fix.accuracy,
        alt: fix.alt,
        speed: fix.speed,
        heading: fix.heading,
        activity: tracking.activity,
      ),
      stats.isEmpty
          ? null
          : SharedDayStats.fromDayStats(stats, day: tracking.today),
    );
  }

  Future<void> _tick() async {
    if (_ticking || !engine.inGroup) return;
    _ticking = true;
    try {
      if (local) {
        _sample();
        await api.pulse();
        await engine.syncNow();
      } else {
        await engine.tick();
      }
    } catch (_) {
    } finally {
      _ticking = false;
    }
  }

  Future<String> checkIn() async {
    _sample();
    return api.handoff();
  }

  Future<bool> readPass(String text) async {
    try {
      if (Pass.parse(text) != null) {
        await api.reconnect(text);
      } else if (!await api.importHandoff(text)) {
        return false;
      }
      await refresh();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Screens showing friends call this in initState/dispose.
  void setVisible(bool visible) {
    _visibleCount += visible ? 1 : -1;
    if (_visibleCount < 0) _visibleCount = 0;
    engine.visible = _visibleCount > 0;
    _syncTimer();
    if (visible) unawaited(_tick());
  }

  Future<void> refresh() async {
    try {
      if (local) {
        _sample();
        await api.pulse();
      }
      await engine.syncNow();
    } catch (_) {
      // Offline: the engine keeps its own error for the screen and tries again.
    }
  }

  Future<void> createGroup(String groupName) async {
    final c = await api.createGroup(
      serverUrl: localGroup,
      name: settings.displayName,
      groupName: groupName,
    );
    await _adopt(c);
  }

  /// Only accept the complete private invitation.
  Future<void> joinGroup(String codeOrInvite) async {
    final code = codeOrInvite;
    final c = await api.joinGroup(
      serverUrl: localGroup,
      code: code,
      name: settings.displayName,
    );
    await _adopt(c);
  }

  // ---- inviting ----

  /// QR text is a private capability, never a web URL.
  bool get canShareInviteLink => engine.supports(ServerFeature.invite);

  /// The invite link, or null when not in a group or the server has no invite
  /// page (then share the code).
  String? get inviteLink {
    final c = engine.credentials;
    if (local) return api.invite;
    return c != null && canShareInviteLink ? inviteUrl(c) : null;
  }

  /// Text for the share sheet: with the link when the server has the invite
  /// page, otherwise with just the code. Null when not in a group.
  String? get inviteText {
    final c = engine.credentials;
    if (local) return api.invite;
    return c == null ? null : inviteShareText(c, withLink: canShareInviteLink);
  }

  // ---- meet-up point and quick status ----
  //
  // Offer these only when `engine.supports(ServerFeature.meetup)` /
  // `engine.supports(ServerFeature.status)`. They throw an [ApiException]
  // (to show to the user) when the request fails; nothing is queued.

  /// Set the group's meeting point. [label]: a short place name; [time]: when.
  Future<void> setMeetup({
    required double lat,
    required double lon,
    String? label,
    DateTime? time,
  }) => engine.setMeetup(lat: lat, lon: lon, label: label, time: time);

  Future<void> clearMeetup() => engine.clearMeetup();

  /// Put up a quick status for the group; it disappears after [ttl] (30 min
  /// if not given).
  Future<void> setStatus(String text, {Duration? ttl}) =>
      engine.setStatus(text, ttl: ttl);

  Future<void> clearStatus() => engine.clearStatus();

  // ---- the group's name ----

  /// Rename the group for everyone. Throws an [ApiException] (to show to the
  /// user) when it fails; the name stays as it was.
  Future<void> renameGroup(String name) => engine.renameGroup(name);

  Future<void> _adopt(GroupCredentials c) async {
    await settings.setSharingEnabled(false);
    await engine.setSharingEnabled(false);
    await settings.setGroup(c);
    await engine.setCredentials(c);
    _syncTimer();
    await tracking.recorderSettingsChanged();
    await refresh();
  }

  /// Leave the group. The local membership is always forgotten, even when the
  /// other phones cannot be reached.
  Future<void> leaveGroup() async {
    final c = engine.credentials;
    if (c != null) {
      try {
        await api.leave(c);
      } catch (_) {
        // Offline: the group is left on this phone all the same.
      }
    }
    await settings.setSharingEnabled(false);
    await settings.setGroup(null);
    await engine.setCredentials(null);
    _syncTimer();
    await tracking.recorderSettingsChanged();
  }

  Future<void> setSharing(bool enabled) async {
    if (local) {
      if (enabled && !inGroup) return;
      _allowedAfter = DateTime.now().millisecondsSinceEpoch;
      api.clearFix();
      if (!enabled) engine.sharingEnabled = false;
    }
    await settings.setSharingEnabled(enabled);
    await engine.setSharingEnabled(enabled);
    if (local) await refresh();
    await tracking.recorderSettingsChanged();
  }

  Future<void> renameSelf(String name) async {
    await settings.setDisplayName(name);
    final c = engine.credentials;
    if (c != null && name.trim().isNotEmpty) {
      try {
        await api.rename(c, name.trim());
        await refresh();
      } catch (_) {
        // A later update will repeat the current name.
      }
    }
  }

  @override
  void dispose() {
    api.dispose();
    _timer?.cancel();
    _changeSub?.cancel();
    tracking.removeListener(_onTrackingChanged);
    super.dispose();
  }
}
