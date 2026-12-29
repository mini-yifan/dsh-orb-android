// Background poller that turns inbound Orb Drop batches (`GET /.dsh-mesh/v1/drop/events`)
// into Android system notifications without replaying history on first connect.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'hosts_state.dart';
import 'mesh_state.dart';
import 'notify_state.dart';

class MeshDropInboxController {
  MeshDropInboxController({
    required this.fetchEvents,
    required this.showNotification,
    this.pollInterval = const Duration(seconds: 3),
    this.idleBackoffInterval = const Duration(seconds: 30),
    this.isEnglish = false,
  });

  final Future<MeshDropEventsPage> Function(int since) fetchEvents;
  final Future<bool> Function(NotifyPost post) showNotification;
  final Duration pollInterval;
  final Duration idleBackoffInterval;
  final bool isEnglish;

  Timer? _timer;
  int? _cursor;
  int _consecutiveFailures = 0;
  bool _polling = false;
  bool _disposed = false;

  int? get cursor => _cursor;

  void start() {
    if (_disposed || _timer != null) return;
    unawaited(_pollAndSchedule());
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _pollAndSchedule() async {
    await pollOnce();
    if (_disposed) return;
    // Back off to idleBackoffInterval after consecutive failures (unpaired,
    // offline, or legacy engine without drop routes) instead of polling every 3s.
    final delay = _consecutiveFailures >= 2 ? idleBackoffInterval : pollInterval;
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(_pollAndSchedule());
    });
  }

  Future<void> pollOnce() async {
    if (_disposed || _polling) return;
    _polling = true;
    try {
      final since = _cursor ?? 0;
      final page = await fetchEvents(since);
      if (_disposed) return;
      _consecutiveFailures = 0;
      // First sync only records the cursor so previously received files never replay.
      if (_cursor == null) {
        _cursor = page.cursor;
        return;
      }
      if (page.cursor > _cursor!) {
        _cursor = page.cursor;
      }
      for (final event in page.items) {
        if (event.seq > _cursor!) _cursor = event.seq;
        final sender = event.senderDeviceName.trim().isEmpty
            ? (isEnglish ? 'Other device' : '其他设备')
            : event.senderDeviceName.trim();
        final label = event.label.trim().isEmpty
            ? (isEnglish ? '${event.itemCount} file(s)' : '${event.itemCount} 个文件')
            : event.label.trim();
        final title = isEnglish
            ? 'Files received from $sender'
            : '收到来自「$sender」的文件';
        await showNotification(
          NotifyPost(
            group: 'mesh-drop',
            key: event.batchId.isNotEmpty ? event.batchId : event.eventId,
            attention: false,
            title: title,
            text: label,
            publicText: title,
            sessionId: 'mesh-drop',
            host: HostRef.local,
            kind: 'mesh-drop',
            eventId: event.primaryPath,
          ),
        );
      }
    } catch (_) {
      _consecutiveFailures++;
      // Mesh unpaired, offline, or legacy engine without drop routes: stay silent.
    } finally {
      _polling = false;
    }
  }
}

final meshDropInboxProvider = Provider<MeshDropInboxController?>((ref) {
  final api = ref.watch(meshApiProvider);
  if (api == null) return null;
  final notify = ref.watch(notifyChannelProvider);
  final controller = MeshDropInboxController(
    fetchEvents: (since) => api.dropEvents(since: since),
    showNotification: (post) => notify.tryShow(post),
  );
  controller.start();
  ref.onDispose(controller.dispose);
  return controller;
});
