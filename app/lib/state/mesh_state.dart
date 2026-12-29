import 'dart:convert';

import 'package:dsh_client/dsh_client.dart' show DshConnection, DshHttpResponse;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connection_state.dart';

/// One device in the Mesh tree. The local device is included with `self: true`;
/// the UI hides it because it is already shown in the header.
class MeshNode {
  const MeshNode({
    required this.nodeId,
    required this.name,
    required this.platform,
    required this.online,
    required this.self,
    this.lastSeenAt,
    this.supportsDrop = false,
    this.transport,
    this.localIp,
    this.workspaces = const [],
  });

  factory MeshNode.fromJson(Object? raw) {
    final json = _record(raw);
    final nodeId = _string(json['nodeId']);
    final workspaces = <MeshWorkspace>[
      for (final item in _list(json['workspaces'])) MeshWorkspace.fromJson(item, nodeId),
    ];
    return MeshNode(
      nodeId: nodeId,
      name: _string(json['name'], nodeId.isEmpty ? 'device' : nodeId),
      platform: _string(json['platform'], 'unknown'),
      online: json['online'] != false,
      self: json['self'] == true,
      lastSeenAt: _integerOrNull(json['lastSeenAt']),
      supportsDrop: json['supportsDrop'] == true,
      transport: _stringOrNull(json['transport']),
      localIp: _stringOrNull(json['localIp']),
      workspaces: workspaces,
    );
  }

  final String nodeId;
  final String name;
  final String platform;
  final bool online;
  final bool self;
  final int? lastSeenAt;
  final bool supportsDrop;
  final String? transport;
  final String? localIp;
  final List<MeshWorkspace> workspaces;

  /// True for online Windows / macOS peers that can be driven as a remote touchpad.
  bool get supportsRemoteTouchpad =>
      online && !self && (platform == 'win32' || platform == 'darwin');

  MeshNode copyWith({List<MeshWorkspace>? workspaces}) => MeshNode(
    nodeId: nodeId,
    name: name,
    platform: platform,
    online: online,
    self: self,
    lastSeenAt: lastSeenAt,
    supportsDrop: supportsDrop,
    transport: transport,
    localIp: localIp,
    workspaces: workspaces ?? this.workspaces,
  );
}

class MeshWorkspace {
  const MeshWorkspace({
    required this.nodeId,
    required this.workspaceId,
    required this.name,
    this.path,
    this.sessions = const [],
  });

  factory MeshWorkspace.fromJson(Object? raw, String nodeId) {
    final json = _record(raw);
    final workspaceId = _string(json['workspaceId']);
    return MeshWorkspace(
      nodeId: nodeId,
      workspaceId: workspaceId,
      name: _string(json['title'], _string(json['name'], workspaceId)),
      path: _stringOrNull(json['path']),
      sessions: [
        for (final item in _list(json['sessions'])) MeshSession.fromJson(item, nodeId, workspaceId),
      ],
    );
  }

  final String nodeId;
  final String workspaceId;
  final String name;
  final String? path;
  final List<MeshSession> sessions;

  int get latestAt => sessions.fold(0, (latest, session) => session.updatedAt > latest ? session.updatedAt : latest);
}

class MeshSession {
  const MeshSession({
    required this.nodeId,
    required this.workspaceId,
    required this.sessionId,
    required this.title,
    required this.status,
    required this.controllable,
    required this.updatedAt,
    this.taskId,
  });

  factory MeshSession.fromJson(Object? raw, String nodeId, String workspaceId) {
    final json = _record(raw);
    final sessionId = _string(json['sessionId']);
    return MeshSession(
      nodeId: nodeId,
      workspaceId: workspaceId,
      sessionId: sessionId,
      title: _string(json['title'], sessionId),
      status: _string(json['status'], 'idle'),
      controllable: json['controllable'] == true,
      updatedAt: _integer(json['updatedAt']),
      taskId: _stringOrNull(json['taskId']),
    );
  }

  final String nodeId;
  final String workspaceId;
  final String sessionId;
  final String title;
  final String status;
  final bool controllable;
  final int updatedAt;
  final String? taskId;

  bool get running => status == 'running';
  bool get waitingApproval => status == 'waiting-approval';
  bool get waitingQuestion => status == 'waiting-question';
  bool get failed => status == 'failed';
}

class MeshTree {
  const MeshTree({required this.nodes, required this.cursor});

  factory MeshTree.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshTree(
      nodes: [for (final item in _list(json['nodes'])) MeshNode.fromJson(item)],
      cursor: _integer(json['cursor']),
    );
  }

  final List<MeshNode> nodes;
  final int cursor;

  /// Devices other than this phone, in the order the host sent them.
  List<MeshNode> get peers => [for (final node in nodes) if (!node.self) node];
}

class MeshStatus {
  const MeshStatus({
    required this.paired,
    this.serverUrl = '',
    this.serverFingerprint = '',
    this.node,
    this.connection = 'unpaired',
    this.peersOnline = 0,
    this.peersTotal = 0,
    this.error,
    this.defaultServer = '',
    this.deviceName = '',
    this.deviceNameSaved = false,
  });

  factory MeshStatus.fromJson(Object? raw) {
    final json = _record(raw);
    final server = _record(json['server']);
    final node = _record(json['node']);
    final error = _string(json['error']);
    return MeshStatus(
      paired: json['paired'] == true,
      serverUrl: _string(server['url']),
      serverFingerprint: _string(server['fp']),
      node: node.isEmpty ? null : MeshNode.fromJson(node),
      connection: _string(json['connection'], 'unpaired'),
      peersOnline: _integer(json['peersOnline']),
      peersTotal: _integer(json['peersTotal']),
      error: error.isEmpty ? null : error,
      defaultServer: _string(json['defaultServer']),
      deviceName: _string(json['deviceName']),
      deviceNameSaved: json['deviceNameSaved'] == true,
    );
  }

  final bool paired;
  final String serverUrl;
  final String serverFingerprint;
  final MeshNode? node;
  final String connection;
  final int peersOnline;
  final int peersTotal;

  /// Why the runtime is offline, when the plugin knows; shown instead of a bare
  /// 「离线」 so a startup failure is actionable.
  final String? error;

  /// Origin the sign-in switch offers first. Empty means the deployment bundled
  /// none and the address field has to be filled in.
  final String defaultServer;

  /// Resolved local device name (saved custom name, active node name, or default).
  final String deviceName;

  /// Whether a custom or confirmed device name is already persisted on device.
  final bool deviceNameSaved;

  bool get connected => connection == 'connected';
}

/// The approval hand-off the browser has to finish: created by
/// [MeshApi.startLink] and completed by the phone polling [MeshApi.pollLink].
class MeshLinkStart {
  const MeshLinkStart({required this.approvalUrl, required this.linkId, required this.expiresAt});

  factory MeshLinkStart.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshLinkStart(
      approvalUrl: _string(json['approvalUrl']),
      linkId: _string(json['linkId']),
      expiresAt: _integer(json['expiresAt']),
    );
  }

  /// The page the phone opens in the system browser; approving there is what
  /// hands this device its credentials.
  final String approvalUrl;
  final String linkId;

  /// Epoch milliseconds the link stops being collectable.
  final int expiresAt;
}

/// One `/link/poll` answer: `pending` while the browser has not approved yet,
/// `status` once it has and the plugin adopted the credentials.
class MeshLinkPoll {
  const MeshLinkPoll({required this.pending, this.status});

  factory MeshLinkPoll.fromJson(Object? raw) {
    final json = _record(raw);
    final status = _record(json['status']);
    return MeshLinkPoll(
      pending: json['pending'] != false,
      status: status.isEmpty ? null : MeshStatus.fromJson(status),
    );
  }

  final bool pending;
  final MeshStatus? status;
}

class MeshEvent {
  const MeshEvent({required this.seq, required this.type, required this.data});

  final int seq;
  final String type;
  final Map<String, Object?> data;
}

class MeshFrames {
  const MeshFrames({required this.events, required this.cursor});

  final List<MeshEvent> events;
  final int cursor;
}

/// One `device_agent` task, from the local `/.dsh-mesh/v1/tasks` route. The
/// floating strip uses `originNodeId` to keep only tasks this phone dispatched.
class MeshTaskFile {
  const MeshTaskFile({
    required this.name,
    required this.size,
    required this.direction,
    required this.state,
  });

  factory MeshTaskFile.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshTaskFile(
      name: _string(json['name']),
      size: _integer(json['size']),
      direction: _string(json['direction']),
      state: _string(json['state']),
    );
  }

  final String name;
  final int size;
  final String direction;
  final String state;
}

class MeshTask {
  const MeshTask({
    required this.taskId,
    required this.originNodeId,
    required this.targetNodeId,
    required this.sessionId,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.workspaceId,
    this.prompt,
    this.callerSessionId,
    this.files = const [],
  });

  factory MeshTask.fromJson(Object? raw) {
    final json = _record(raw);
    final workspace = _string(json['workspaceId']);
    final prompt = _string(json['prompt']);
    final caller = _string(json['callerSessionId']);
    return MeshTask(
      taskId: _string(json['taskId']),
      originNodeId: _string(json['originNodeId']),
      targetNodeId: _string(json['targetNodeId']),
      sessionId: _string(json['sessionId']),
      status: _string(json['status'], 'unknown'),
      createdAt: _integer(json['createdAt']),
      updatedAt: _integer(json['updatedAt']),
      workspaceId: workspace.isEmpty ? null : workspace,
      prompt: prompt.isEmpty ? null : prompt,
      callerSessionId: caller.isEmpty ? null : caller,
      files: [for (final item in _list(json['files'])) MeshTaskFile.fromJson(item)],
    );
  }

  final String taskId;
  final String originNodeId;
  final String targetNodeId;
  final String sessionId;

  /// running | waiting-input | done | failed | cancelled | unknown
  final String status;
  final int createdAt;
  final int updatedAt;
  final String? workspaceId;

  /// The asking text, for the bookmark + task cards.
  final String? prompt;

  /// The local conversation that called `device_agent`, for attribution.
  final String? callerSessionId;
  final List<MeshTaskFile> files;

  bool get running => status == 'running' || status == 'waiting-input';
}

/// One lightweight interconnect access record (design doc §3.3). Only
/// metadata is stored; file contents, images and credentials never are.
class MeshAuditEntry {
  const MeshAuditEntry({
    required this.id,
    required this.timestamp,
    required this.direction,
    required this.localDeviceName,
    required this.peerNodeId,
    required this.peerDeviceName,
    required this.purpose,
    required this.kind,
    required this.action,
    required this.targetSummary,
    required this.approval,
    required this.outcome,
    this.actor = 'orb-agent',
    this.bytes,
    this.errorCode,
    this.durationMs,
  });

  factory MeshAuditEntry.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshAuditEntry(
      id: _string(json['id']),
      timestamp: _integer(json['timestamp']),
      direction: _string(json['direction'], 'outbound'),
      localDeviceName: _string(json['localDeviceName']),
      peerNodeId: _string(json['peerNodeId']),
      peerDeviceName: _string(json['peerDeviceName']),
      purpose: _string(json['purpose']),
      kind: _string(json['kind'], 'fs_read'),
      action: _string(json['action']),
      targetSummary: _string(json['targetSummary']),
      approval: _string(json['approval'], 'not_applicable'),
      outcome: _string(json['outcome'], 'ok'),
      actor: _string(json['actor'], 'orb-agent'),
      bytes: _integerOrNull(json['bytes']),
      errorCode: _stringOrNull(json['errorCode']),
      durationMs: _integerOrNull(json['durationMs']),
    );
  }

  final String id;
  final int timestamp;
  final String direction; // outbound | inbound
  final String localDeviceName;
  final String peerNodeId;
  final String peerDeviceName;
  final String actor;
  final String purpose;
  final String kind; // fs_read | fs_write | fs_transfer | fs_manage | exec
  final String action;
  final String targetSummary;
  final int? bytes;
  final String approval; // auto_readonly | user_allowed | user_rejected | not_applicable
  final String outcome; // ok | rejected | permission_denied | error
  final String? errorCode;
  final int? durationMs;

  bool get failed => outcome != 'ok';
  bool get outbound => direction == 'outbound';
}

class MeshAuditLogPage {
  const MeshAuditLogPage(this.items, this.total);
  final List<MeshAuditEntry> items;
  final int total;
}

class MeshApiException implements Exception {
  const MeshApiException(this.statusCode, this.code, this.message);

  final int statusCode;
  final String code;
  final String message;

  @override
  String toString() => message;
}

/// The phone-facing `/.dsh-mesh/v1` client. It uses the local engine's
/// authenticated [DshConnection], so the cookie, host fence and launch token
/// stay in the same place as every other local DSH request.
class MeshApi {
  MeshApi(this.connection);

  final DshConnection connection;

  static const _root = '/.dsh-mesh/v1';

  Future<MeshStatus> status() async => MeshStatus.fromJson(await _get('/status'));

  Future<MeshTree> tree() async => MeshTree.fromJson(await _get('/tree'));

  /// The device tasks that involve this node, for the bookmark strip and task
  /// cards. The contract's route answers a bare array; tolerate `{tasks}` too.
  Future<List<MeshTask>> tasks() async {
    final decoded = await _getAny('/tasks');
    final list = decoded is List ? decoded : (decoded is Map ? _list(decoded['tasks']) : const <Object?>[]);
    return [for (final item in list) MeshTask.fromJson(item)];
  }

  Future<List<MeshNode>> nodes() async {
    final decoded = await _getAny('/nodes');
    final list = decoded is List
        ? decoded
        : (decoded is Map
              ? _list(decoded['items'] ?? decoded['nodes'])
              : const <Object?>[]);
    return [for (final item in list) MeshNode.fromJson(item)];
  }

  /// The local interconnect access log. [direction] is all | outbound | inbound.
  /// The route answers `{ items, total }`; a bare array is tolerated too.
  Future<MeshAuditLogPage> fetchAuditLog({String direction = 'all', int limit = 200}) async {
    final decoded = await _get('/audit', query: {
      'direction': direction,
      'limit': '$limit',
    });
    final list = _list(decoded['items']);
    return MeshAuditLogPage(
      [for (final item in list) MeshAuditEntry.fromJson(item)],
      _integer(decoded['total'], list.length),
    );
  }

  /// Clear every local audit row; returns how many were removed.
  Future<int> clearAuditLog() async {
    final response = await connection.delete('$_root/audit');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      Map<String, Object?> body = const {};
      if (response.body.isNotEmpty) {
        try {
          final decoded = jsonDecode(response.text);
          if (decoded is Map) body = decoded.cast<String, Object?>();
        } catch (_) {
          // The error message below still covers plain text.
        }
      }
      final code = _string(body['error'], 'http_${response.statusCode}');
      final message = _string(body['message'], response.text.trim());
      throw MeshApiException(response.statusCode, code, message.isEmpty ? code : message);
    }
    try {
      final decoded = jsonDecode(response.text);
      if (decoded is Map) return _integer(decoded['cleared']);
    } catch (_) {
      // An empty success body means nothing was left to clear.
    }
    return 0;
  }

  /// Like [_get] but the body may be an array (`/tasks`, `/nodes`).
  Future<Object?> _getAny(String path) async {
    final response = await connection.get('$_root$path');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      Map<String, Object?> body = const {};
      if (response.body.isNotEmpty) {
        try {
          final decoded = jsonDecode(response.text);
          if (decoded is Map) body = decoded.cast<String, Object?>();
        } catch (_) {
          // The error message below still covers plain text.
        }
      }
      final code = _string(body['error'], 'http_${response.statusCode}');
      final message = _string(body['message'], response.text.trim());
      throw MeshApiException(response.statusCode, code, message.isEmpty ? code : message);
    }
    if (response.body.isEmpty) return null;
    try {
      return jsonDecode(response.text);
    } catch (_) {
      return null;
    }
  }

  Future<MeshFrames> page(String nodeId, String sessionId) async {
    final body = await _get('/sessions/${_segment(nodeId)}/${_segment(sessionId)}/page');
    final events = <MeshEvent>[];
    for (final record in _list(body['records'])) {
      final row = _record(record);
      if (_string(row['type']) != 'event') continue;
      final event = _event(row['event']);
      if (event != null) events.add(event);
    }
    return _frames(events, _integer(body['cursor']));
  }

  Future<MeshFrames> stream(String nodeId, String sessionId, int since) async {
    final body = await _get(
      '/sessions/${_segment(nodeId)}/${_segment(sessionId)}/stream',
      query: {'since': '$since'},
    );
    final events = <MeshEvent>[];
    for (final item in _list(body['items'])) {
      final row = _record(item);
      final event = _event(row['event'], seq: _integer(row['seq']));
      if (event != null) events.add(event);
    }
    return _frames(events, _integer(body['cursor']));
  }

  Future<MeshSession> createSession(String nodeId, String workspaceId) async {
    final body = await _post('/sessions/${_segment(nodeId)}/create', {'workspaceId': workspaceId});
    return MeshSession.fromJson(body, nodeId, workspaceId);
  }

  Future<void> prompt(String nodeId, String sessionId, String text) async {
    await _post('/sessions/${_segment(nodeId)}/${_segment(sessionId)}/prompt', {'text': text});
  }

  Future<void> cancel(String nodeId, String sessionId) async {
    await _post('/sessions/${_segment(nodeId)}/${_segment(sessionId)}/cancel', const <String, Object?>{});
  }

  Future<void> pair(String pairing, {String? name}) async {
    await _post('/pair', {
      'pairing': pairing,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
    });
  }

  /// Hosted mode, step 1: ask for a link and get the browser URL back.
  ///
  /// Returns immediately — the approval happens in the browser, and this phone
  /// must not hold a request open for it.
  Future<MeshLinkStart> startLink(String serverUrl, {String? name}) async =>
      MeshLinkStart.fromJson(await _post('/link', {
        'serverUrl': serverUrl,
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      }));

  /// Hosted mode, step 2: one collect attempt. `pending` means keep polling.
  Future<MeshLinkPoll> pollLink() async =>
      MeshLinkPoll.fromJson(await _post('/link/poll', const <String, Object?>{}));

  /// Stop waiting for an approval the user gave up on.
  Future<void> cancelLink() async => _post('/link/cancel', const <String, Object?>{});

  /// Whether a link is still waiting for its browser approval.
  Future<bool> linkPending() async {
    final body = await _get('/link/status');
    return body['pending'] == true;
  }

  Future<void> unpair() async => _post('/unpair', const <String, Object?>{});

  Future<void> rename(String name) async => _post('/name', {'name': name});

  Future<MeshPrefs> prefs() async =>
      MeshPrefs.fromJson(await _get('/prefs'));

  Future<MeshPrefs> updatePrefs(Map<String, Object?> patch) async =>
      MeshPrefs.fromJson(await _put('/prefs', patch));

  Future<MeshMemoryStatus> memoryStatus() async =>
      MeshMemoryStatus.fromJson(await _get('/memory/status'));

  Future<MeshMemoryPrefs> updateMemoryPrefs(Map<String, Object?> patch) async =>
      MeshMemoryPrefs.fromJson(await _put('/memory/prefs', patch));

  Future<MeshMemoryStatus> setMemoryIncognito(bool enabled, {String? sessionId}) async =>
      MeshMemoryStatus.fromJson(await _post('/memory/incognito', {
        'enabled': enabled,
        if (sessionId != null && sessionId.isNotEmpty) 'sessionId': sessionId,
      }));

  Future<List<MeshMemoryItem>> memoryItems({String? q, String kind = 'all', int limit = 80}) async {
    final body = await _get('/memory/items', query: {
      'kind': kind,
      'limit': '$limit',
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
    });
    return [for (final item in _list(body['items'])) MeshMemoryItem.fromJson(item)];
  }

  Future<MeshMemoryItem> addMemory(String content, {String category = 'note'}) async =>
      MeshMemoryItem.fromJson(await _post('/memory/items', {'content': content, 'category': category}));

  Future<MeshMemoryItem> updateMemory(String kind, String id, Map<String, Object?> patch) async =>
      MeshMemoryItem.fromJson(await _put('/memory/items/${_segment(kind)}/${_segment(id)}', patch));

  Future<void> forgetMemory(String kind, String id, {bool deleteBackup = false}) async {
    await _delete('/memory/items/${_segment(kind)}/${_segment(id)}', query: {
      if (deleteBackup) 'deleteBackup': 'true',
    });
  }

  Future<Map<String, Object?>> syncMemory() async =>
      _post('/memory/sync', const <String, Object?>{});

  Future<MeshBackupStatus> backupStatus() async =>
      MeshBackupStatus.fromJson(await _get('/backup/status'));

  Future<MeshBackupPrefs> updateBackupPrefs(Map<String, Object?> patch) async =>
      MeshBackupPrefs.fromJson(await _put('/backup/prefs', patch));

  Future<MeshRemoteInputStatus> remoteInputStatus(String nodeId) async =>
      MeshRemoteInputStatus.fromJson(
        await _get('/remote-input/${_segment(nodeId)}/status', timeout: const Duration(seconds: 5)),
      );

  Future<MeshRemoteOrbAvatar> remoteOrbAvatar(
    String nodeId, {
    Duration timeout = const Duration(seconds: 10),
  }) async => MeshRemoteOrbAvatar.fromJson(
    await _get('/remote-input/${_segment(nodeId)}/orb-avatar', timeout: timeout),
  );

  Future<MeshRemoteAppsResult> listRemoteApps(
    String nodeId, {
    bool includeAll = false,
    Duration timeout = const Duration(seconds: 15),
  }) async => MeshRemoteAppsResult.fromJson(
    await _get(
      '/remote-input/${_segment(nodeId)}/apps',
      query: includeAll ? const {'all': '1'} : null,
      timeout: timeout,
    ),
  );

  Future<Map<String, Object?>> sendRemoteInput(
    String nodeId,
    List<Map<String, Object?>> events, {
    Duration timeout = const Duration(seconds: 4),
  }) async =>
      _post('/remote-input/${_segment(nodeId)}', {'events': events}, timeout: timeout);

  Future<MeshDropEventsPage> dropEvents({int since = 0}) async =>
      MeshDropEventsPage.fromJson(await _get('/drop/events', query: {'since': '$since'}));

  Future<Map<String, Object?>> _put(String path, Object? body) async {
    final response = await connection.putJson('$_root$path', body);
    return _decode(response);
  }

  Future<Map<String, Object?>> _delete(String path, {Map<String, String>? query}) async {
    final response = await connection.delete('$_root$path', query: query);
    return _decode(response);
  }

  Future<Map<String, Object?>> _get(String path, {Map<String, String>? query, Duration? timeout}) async {
    final response = await connection.get('$_root$path', query: query, timeout: timeout);
    return _decode(response);
  }

  Future<Map<String, Object?>> _post(String path, Object? body, {Duration? timeout}) async {
    final response = await connection.postJson('$_root$path', body, timeout: timeout);
    return _decode(response);
  }

  Map<String, Object?> _decode(DshHttpResponse response) {
    Map<String, Object?> body = const {};
    if (response.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(response.text);
        if (decoded is Map) body = decoded.cast<String, Object?>();
      } catch (_) {
        // A proxy or an older host may answer with plain text; the status/error
        // below still carries the useful part.
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = _string(body['error'], 'http_${response.statusCode}');
      final message = _string(body['message'], response.text.trim());
      throw MeshApiException(response.statusCode, code, message.isEmpty ? code : message);
    }
    return body;
  }

  static String _segment(String value) => Uri.encodeComponent(value);

  static MeshFrames _frames(List<MeshEvent> events, int cursor) {
    events.sort((left, right) => left.seq.compareTo(right.seq));
    final seen = <int>{};
    final unique = <MeshEvent>[];
    for (final event in events) {
      if (event.seq < 0 || !seen.add(event.seq)) continue;
      unique.add(event);
    }
    final last = unique.isEmpty ? 0 : unique.last.seq;
    return MeshFrames(events: unique, cursor: cursor > last ? cursor : last);
  }

  static MeshEvent? _event(Object? raw, {int? seq}) {
    final event = _record(raw);
    final type = _string(event['type']);
    final number = seq ?? _integer(event['seq'], -1);
    if (type.isEmpty || number < 0) return null;
    return MeshEvent(seq: number, type: type, data: _record(event['data']));
  }
}

final meshApiProvider = Provider<MeshApi?>((ref) {
  final connection = ref.watch(localConnectionProvider).value;
  if (connection == null) return null;
  return MeshApi(connection.client.connection);
});

/// A transcript row reduced from durable DSH events. The page does not try to
/// re-create the whole chat renderer; it keeps the same event semantics as the
/// desktop Mesh window and hands text to the existing Markdown widget.
enum MeshRowKind { user, assistant, reasoning, tool }

class MeshRow {
  const MeshRow({
    required this.id,
    required this.kind,
    required this.text,
    this.toolName = '',
    this.args = '',
    this.result = '',
    this.isError = false,
  });

  final String id;
  final MeshRowKind kind;
  final String text;
  final String toolName;
  final String args;
  final String result;
  final bool isError;
}

class _RowBuilder {
  _RowBuilder({
    required this.id,
    required this.kind,
    required this.text,
    this.toolName = '',
  });

  final String id;
  MeshRowKind kind;
  String text;
  String toolName;
  String args = '';
  String result = '';
  bool isError = false;

  MeshRow build() => MeshRow(
    id: id,
    kind: kind,
    text: text,
    toolName: toolName,
    args: args,
    result: result,
    isError: isError,
  );
}

List<MeshRow> reduceMeshEvents(Iterable<MeshEvent> source) {
  final events = source.toList()..sort((left, right) => left.seq.compareTo(right.seq));
  final rows = <_RowBuilder>[];
  final byId = <String, _RowBuilder>{};

  _RowBuilder upsert(String id, _RowBuilder Function() create) {
    final existing = byId[id];
    if (existing != null) return existing;
    final row = create();
    rows.add(row);
    byId[id] = row;
    return row;
  }

  for (final event in events) {
    final data = event.data;
    switch (event.type) {
      case 'user/message':
        final source = _record(data['source']);
        final kind = _string(source['kind']);
        if (kind.isNotEmpty && kind != 'user') continue;
        final text = _contentText(data['content']);
        if (text.trim().isEmpty) continue;
        upsert('user:${event.seq}', () => _RowBuilder(id: 'user:${event.seq}', kind: MeshRowKind.user, text: text));
      case 'assistant/message':
        final message = _record(data['message']);
        final content = message['content'];
        if (content is String) {
          if (content.trim().isNotEmpty) {
            upsert('assistant:${event.seq}', () => _RowBuilder(id: 'assistant:${event.seq}', kind: MeshRowKind.assistant, text: content));
          }
          continue;
        }
        final parts = _list(content);
        for (var index = 0; index < parts.length; index += 1) {
          final part = _record(parts[index]);
          final type = _string(part['type']);
          if (type == 'tool-call' || type == 'tool_use') {
            final name = _string(part['name']);
            if (name.isEmpty) continue;
            final callId = _string(part['id'], _string(part['callId']));
            final id = callId.isEmpty ? 'tool:${event.seq}:$index' : 'tool:$callId';
            final row = upsert(id, () => _RowBuilder(id: id, kind: MeshRowKind.tool, text: name, toolName: name));
            row.toolName = name;
            row.args = _arguments(part['arguments']);
            continue;
          }
          final text = _string(part['text']);
          if (text.trim().isEmpty) continue;
          final reasoning = type == 'reasoning' || type == 'thinking';
          final kind = reasoning ? MeshRowKind.reasoning : MeshRowKind.assistant;
          final id = '${reasoning ? 'reasoning' : 'assistant'}:${event.seq}:$index';
          upsert(id, () => _RowBuilder(id: id, kind: kind, text: text));
        }
      case 'tool/call':
        final name = _string(data['name']);
        if (name.isEmpty) continue;
        final callId = _string(data['callId']);
        final id = callId.isEmpty ? 'tool:${event.seq}' : 'tool:$callId';
        final row = upsert(id, () => _RowBuilder(id: id, kind: MeshRowKind.tool, text: name, toolName: name));
        row.toolName = name;
        row.args = _arguments(data['arguments']);
      case 'tool/result':
        final message = _record(data['message']);
        final source = _record(message['source']);
        final callId = _string(data['callId'], _string(message['toolCallId'], _string(source['callId'])));
        if (callId.isEmpty) continue;
        final id = 'tool:$callId';
        final existing = byId[id];
        final name = existing?.toolName ?? _string(data['name'], 'tool');
        final row = upsert(id, () => _RowBuilder(id: id, kind: MeshRowKind.tool, text: name, toolName: name));
        row.result = _contentText(message['content']);
        row.isError = message['isError'] == true || data['isError'] == true;
      default:
        // turn/start, turn/end, titles, inbox splices and assistant deltas do
        // not add a row; the status chip and the next message carry the state.
        break;
    }
  }
  return [for (final row in rows) row.build()];
}

Map<String, Object?> _record(Object? value) =>
    value is Map ? value.cast<String, Object?>() : const <String, Object?>{};

List<Object?> _list(Object? value) => value is List ? value : const <Object?>[];

String _string(Object? value, [String fallback = '']) => value is String ? value : fallback;

String? _stringOrNull(Object? value) => value is String && value.isNotEmpty ? value : null;

int _integer(Object? value, [int fallback = 0]) => value is num ? value.toInt() : fallback;

int? _integerOrNull(Object? value) => value is num ? value.toInt() : null;

String _contentText(Object? content) {
  if (content is String) return content;
  final parts = <String>[];
  for (final part in _list(content)) {
    final row = _record(part);
    if (_string(row['type']) != 'text') continue;
    final text = _string(row['text']);
    if (text.isNotEmpty) parts.add(text);
  }
  return parts.join('\n');
}

String _arguments(Object? value) {
  if (value is String) return value;
  if (value == null) return '';
  try {
    return jsonEncode(value);
  } catch (_) {
    return '$value';
  }
}

class MeshMemoryPrefs {
  const MeshMemoryPrefs({
    this.enabled = true,
    this.offlineMailboxEnabled = false,
    this.smartPeekEnabled = true,
    this.incognito = false,
  });

  factory MeshMemoryPrefs.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshMemoryPrefs(
      enabled: json['enabled'] != false,
      offlineMailboxEnabled: json['offlineMailboxEnabled'] == true,
      smartPeekEnabled: json['smartPeekEnabled'] != false,
      incognito: json['incognito'] == true,
    );
  }

  final bool enabled;
  final bool offlineMailboxEnabled;
  final bool smartPeekEnabled;
  final bool incognito;
}

class MeshMemoryStatus {
  const MeshMemoryStatus({
    required this.prefs,
    this.episodeCount = 0,
    this.factCount = 0,
    this.pendingMailboxCount = 0,
    this.lastSyncAt,
    this.serverStorageMode = 'zero-storage',
  });

  factory MeshMemoryStatus.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshMemoryStatus(
      prefs: MeshMemoryPrefs.fromJson(json['prefs']),
      episodeCount: _integer(json['episodeCount']),
      factCount: _integer(json['factCount']),
      pendingMailboxCount: _integer(json['pendingMailboxCount']),
      lastSyncAt: _integerOrNull(json['lastSyncAt']),
      serverStorageMode: _string(json['serverStorageMode'], 'zero-storage'),
    );
  }

  final MeshMemoryPrefs prefs;
  final int episodeCount;
  final int factCount;
  final int pendingMailboxCount;
  final int? lastSyncAt;
  final String serverStorageMode;

  int get totalCount => episodeCount + factCount;
}

class MeshMemoryArtifact {
  const MeshMemoryArtifact({
    required this.fileName,
    required this.originPath,
    required this.backupStatus,
    this.backupDeviceName,
    this.backupPath,
    this.smartPeek,
  });

  factory MeshMemoryArtifact.fromJson(Object? raw) {
    final json = _record(raw);
    final backup = _record(json['backup']);
    return MeshMemoryArtifact(
      fileName: _string(json['fileName']),
      originPath: _string(json['originPath']),
      backupStatus: _string(json['backupStatus'], 'skipped'),
      backupDeviceName: _stringOrNull(backup['deviceName']),
      backupPath: _stringOrNull(backup['backupPath']),
      smartPeek: _stringOrNull(json['smartPeek']),
    );
  }

  final String fileName;
  final String originPath;
  final String backupStatus;
  final String? backupDeviceName;
  final String? backupPath;
  final String? smartPeek;

  bool get isBackedUp => backupDeviceName != null && backupDeviceName!.isNotEmpty;
}

class MeshMemoryItem {
  const MeshMemoryItem({
    required this.id,
    required this.kind,
    required this.originNodeId,
    required this.originDeviceName,
    required this.updatedAt,
    this.title = '',
    this.summary = '',
    this.content = '',
    this.category = 'note',
    this.artifacts = const [],
  });

  factory MeshMemoryItem.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshMemoryItem(
      id: _string(json['id']),
      kind: _string(json['kind'], 'fact'),
      originNodeId: _string(json['originNodeId']),
      originDeviceName: _string(json['originDeviceName']),
      updatedAt: _integer(json['updatedAt']),
      title: _string(json['title']),
      summary: _string(json['summary']),
      content: _string(json['content']),
      category: _string(json['category'], 'note'),
      artifacts: [for (final a in _list(json['artifacts'])) MeshMemoryArtifact.fromJson(a)],
    );
  }

  final String id;
  final String kind;
  final String originNodeId;
  final String originDeviceName;
  final int updatedAt;
  final String title;
  final String summary;
  final String content;
  final String category;
  final List<MeshMemoryArtifact> artifacts;

  bool get isEpisode => kind == 'episode';
  bool get hasBackup => artifacts.any((a) => a.isBackedUp);
  String get displayText => isEpisode ? (title.isEmpty ? summary : '$title\n$summary') : content;
}

class MeshBackupPrefs {
  const MeshBackupPrefs({
    this.enabled = false,
    this.targetNodeId,
    this.backupDir,
    this.maxFileBytes = 100 * 1024 * 1024,
    this.quotaBytes = 10 * 1024 * 1024 * 1024,
  });

  factory MeshBackupPrefs.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshBackupPrefs(
      enabled: json['enabled'] == true,
      targetNodeId: _stringOrNull(json['targetNodeId']),
      backupDir: _stringOrNull(json['backupDir']),
      maxFileBytes: _integer(json['maxFileBytes'], 100 * 1024 * 1024),
      quotaBytes: _integer(json['quotaBytes'], 10 * 1024 * 1024 * 1024),
    );
  }

  final bool enabled;
  final String? targetNodeId;
  final String? backupDir;
  final int maxFileBytes;
  final int quotaBytes;
}

class MeshBackupStatus {
  const MeshBackupStatus({
    required this.prefs,
    this.targetNodeName,
    this.targetOnline = false,
    this.localUsedBytes = 0,
    this.localFileCount = 0,
  });

  factory MeshBackupStatus.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshBackupStatus(
      prefs: MeshBackupPrefs.fromJson(json['prefs']),
      targetNodeName: _stringOrNull(json['targetNodeName']),
      targetOnline: json['targetOnline'] == true,
      localUsedBytes: _integer(json['localUsedBytes']),
      localFileCount: _integer(json['localFileCount']),
    );
  }

  final MeshBackupPrefs prefs;
  final String? targetNodeName;
  final bool targetOnline;
  final int localUsedBytes;
  final int localFileCount;
}

class MeshRemoteInputStatus {
  const MeshRemoteInputStatus({
    required this.supported,
    required this.platform,
    required this.accessibilityGranted,
    this.transport = '',
    this.reason,
    this.orbAvatarVersion = '',
  });

  factory MeshRemoteInputStatus.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshRemoteInputStatus(
      supported: json['supported'] == true,
      platform: _string(json['platform'], 'unknown'),
      accessibilityGranted: json['accessibilityGranted'] == true,
      transport: _string(json['transport']),
      reason: _stringOrNull(json['reason']),
      orbAvatarVersion: _string(json['orbAvatarVersion']),
    );
  }

  final bool supported;
  final String platform;
  final bool accessibilityGranted;
  final String transport;
  final String? reason;
  final String orbAvatarVersion;
}

class MeshRemoteOrbAvatar {
  const MeshRemoteOrbAvatar({
    required this.version,
    this.mime = 'image/png',
    this.dataBase64 = '',
  });

  factory MeshRemoteOrbAvatar.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshRemoteOrbAvatar(
      version: _string(json['version']),
      mime: _string(json['mime'], 'image/png'),
      dataBase64: _string(json['dataBase64']),
    );
  }

  Map<String, Object?> toJson() => {
    'version': version,
    'mime': mime,
    if (dataBase64.isNotEmpty) 'dataBase64': dataBase64,
  };

  final String version;
  final String mime;
  final String dataBase64;
}

class MeshRemoteApp {
  const MeshRemoteApp({
    required this.id,
    required this.name,
    required this.target,
    this.isAi = true,
    this.isDefault = false,
    this.iconPngBase64 = '',
  });

  static const defaultDeepSeekHarness = MeshRemoteApp(
    id: 'deepseek-harness',
    name: 'DeepSeek Harness',
    target: 'DeepSeek Harness',
    isAi: true,
    isDefault: true,
  );

  factory MeshRemoteApp.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshRemoteApp(
      id: _string(json['id'], 'deepseek-harness'),
      name: _string(json['name'], 'DeepSeek Harness'),
      target: _string(json['target']),
      isAi: json['isAi'] == true,
      isDefault: json['isDefault'] == true,
      iconPngBase64: _string(json['iconPngBase64']),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'target': target,
    'isAi': isAi,
    if (isDefault) 'isDefault': true,
    if (iconPngBase64.isNotEmpty) 'iconPngBase64': iconPngBase64,
  };

  final String id;
  final String name;
  final String target;
  final bool isAi;
  final bool isDefault;
  final String iconPngBase64;
}

class MeshRemoteAppsResult {
  const MeshRemoteAppsResult({
    required this.platform,
    required this.apps,
    this.transport = '',
  });

  factory MeshRemoteAppsResult.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshRemoteAppsResult(
      platform: _string(json['platform'], 'unknown'),
      transport: _string(json['transport']),
      apps: [for (final item in _list(json['apps'])) MeshRemoteApp.fromJson(item)],
    );
  }

  final String platform;
  final List<MeshRemoteApp> apps;
  final String transport;
}

class MeshPrefs {
  const MeshPrefs({
    this.allowIncoming = true,
    this.allowGuardedTools = false,
    this.dropEnabled = true,
    this.receiveDir = '',
    this.defaultReceiveDir = '/sdcard/Download/DSH-Go/mesh',
    this.effectiveReceiveDir = '/sdcard/Download/DSH-Go/mesh',
  });

  factory MeshPrefs.fromJson(Object? raw) {
    final json = _record(raw);
    final receiveDir = _string(json['receiveDir']);
    final defaultDir = _string(json['defaultReceiveDir'], '/sdcard/Download/DSH-Go/mesh');
    final effective = _string(json['effectiveReceiveDir']);
    return MeshPrefs(
      allowIncoming: json['allowIncoming'] != false,
      allowGuardedTools: json['allowGuardedTools'] == true,
      dropEnabled: json['dropEnabled'] != false,
      receiveDir: receiveDir,
      defaultReceiveDir: defaultDir,
      effectiveReceiveDir: effective.isNotEmpty
          ? effective
          : (receiveDir.trim().isNotEmpty ? receiveDir.trim() : defaultDir),
    );
  }

  final bool allowIncoming;
  final bool allowGuardedTools;
  final bool dropEnabled;
  final String receiveDir;
  final String defaultReceiveDir;
  final String effectiveReceiveDir;
}

class MeshDropEvent {
  const MeshDropEvent({
    required this.seq,
    required this.eventId,
    required this.batchId,
    required this.senderNodeId,
    required this.senderDeviceName,
    required this.receiveDir,
    required this.savedPaths,
    required this.itemCount,
    required this.totalBytes,
    required this.label,
    required this.receivedAt,
  });

  factory MeshDropEvent.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshDropEvent(
      seq: _integer(json['seq']),
      eventId: _string(json['eventId']),
      batchId: _string(json['batchId']),
      senderNodeId: _string(json['senderNodeId']),
      senderDeviceName: _string(json['senderDeviceName'], 'device'),
      receiveDir: _string(json['receiveDir']),
      savedPaths: [
        for (final item in _list(json['savedPaths']))
          if (item is String && item.isNotEmpty) item,
      ],
      itemCount: _integer(json['itemCount'], 1),
      totalBytes: _integer(json['totalBytes']),
      label: _string(json['label']),
      receivedAt: _integer(json['receivedAt']),
    );
  }

  final int seq;
  final String eventId;
  final String batchId;
  final String senderNodeId;
  final String senderDeviceName;
  final String receiveDir;
  final List<String> savedPaths;
  final int itemCount;
  final int totalBytes;
  final String label;
  final int receivedAt;

  /// Primary path to open when the user taps the received-files notification.
  String get primaryPath => savedPaths.isNotEmpty ? savedPaths.first : receiveDir;
}

class MeshDropEventsPage {
  const MeshDropEventsPage({required this.items, required this.cursor});

  factory MeshDropEventsPage.fromJson(Object? raw) {
    final json = _record(raw);
    return MeshDropEventsPage(
      items: [for (final item in _list(json['items'])) MeshDropEvent.fromJson(item)],
      cursor: _integer(json['cursor']),
    );
  }

  final List<MeshDropEvent> items;
  final int cursor;
}