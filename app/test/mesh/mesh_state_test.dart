import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/state/mesh_state.dart';
import 'package:dsh_client/dsh_client.dart' show DshConnection;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('mesh models', () {
    test('parses status and keeps the local device addressable', () {
      final status = MeshStatus.fromJson({
        'paired': true,
        'server': {'url': 'https://mesh.example:443', 'fp': 'fp'},
        'node': {'nodeId': 'phone', 'name': 'Phone', 'platform': 'android', 'online': true},
        'connection': 'connected',
        'peersOnline': 1,
        'peersTotal': 2,
      });
      expect(status.paired, isTrue);
      expect(status.connected, isTrue);
      expect(status.serverUrl, 'https://mesh.example:443');
      expect(status.node?.name, 'Phone');
      expect(status.peersOnline, 1);
    });

    test('reads the default server and the offline reason the plugin reports', () {
      final status = MeshStatus.fromJson({
        'paired': false,
        'connection': 'unpaired',
        'peersOnline': 0,
        'peersTotal': 0,
        'defaultServer': 'https://mesh.example',
        'deviceName': '主力手机',
        'deviceNameSaved': true,
      });
      expect(status.defaultServer, 'https://mesh.example');
      expect(status.deviceName, '主力手机');
      expect(status.deviceNameSaved, isTrue);

      final failed = MeshStatus.fromJson({
        'paired': true,
        'server': {'url': 'https://mesh.example', 'fp': ''},
        'connection': 'offline',
        'peersOnline': 0,
        'peersTotal': 0,
        'error': 'boom',
      });
      // A startup failure is shown instead of a bare 「离线」, so this has to survive parsing.
      expect(failed.error, 'boom');
      expect(failed.connected, isFalse);
    });

    test('parses a link start and keeps pending polls distinct from an approved one', () {
      final started = MeshLinkStart.fromJson({
        'approvalUrl': 'https://mesh.example/app/link/link-1',
        'linkId': 'link-1',
        'expiresAt': 4102444800000,
      });
      expect(started.approvalUrl, 'https://mesh.example/app/link/link-1');
      expect(started.linkId, 'link-1');

      final pending = MeshLinkPoll.fromJson({'pending': true});
      expect(pending.pending, isTrue);
      expect(pending.status, isNull);

      final approved = MeshLinkPoll.fromJson({
        'pending': false,
        'status': {
          'paired': true,
          'server': {'url': 'https://mesh.example', 'fp': ''},
          'connection': 'connected',
          'peersOnline': 0,
          'peersTotal': 0,
        },
      });
      expect(approved.pending, isFalse);
      expect(approved.status?.paired, isTrue);
    });

    test('parses a nested tree and attaches node/workspace ids to sessions', () {
      final tree = MeshTree.fromJson({
        'cursor': 7,
        'nodes': [
          {
            'nodeId': 'phone',
            'name': 'Phone',
            'platform': 'android',
            'online': true,
            'self': true,
            'workspaces': [
              {
                'workspaceId': 'w-self',
                'title': 'This phone',
                'sessions': [
                  {'sessionId': 's-self', 'title': 'Self', 'status': 'idle', 'controllable': false},
                ],
              },
            ],
          },
          {
            'nodeId': 'pc',
            'name': 'PC',
            'platform': 'win32',
            'online': true,
            'workspaces': [
              {
                'workspaceId': 'w-orb',
                'title': 'dsh_orb',
                'path': r'C:\Users\me\.dsh\dsh_orb',
                'sessions': [
                  {
                    'sessionId': 's-task',
                    'title': 'Task',
                    'status': 'running',
                    'controllable': true,
                    'updatedAt': 123,
                  },
                ],
              },
            ],
          },
        ],
      });
      expect(tree.peers.map((node) => node.nodeId), ['pc']);
      final workspace = tree.peers.single.workspaces.single;
      expect(workspace.latestAt, 123);
      final session = workspace.sessions.single;
      expect(session.nodeId, 'pc');
      expect(session.workspaceId, 'w-orb');
      expect(session.controllable, isTrue);
      expect(session.running, isTrue);
    });
  });

  group('mesh transcript reducer', () {
    MeshEvent event(int seq, String type, Map<String, Object?> data) =>
        MeshEvent(seq: seq, type: type, data: data);

    test('keeps real user messages and drops runtime context', () {
      final rows = reduceMeshEvents([
        event(1, 'user/message', {
          'source': {'kind': 'system'},
          'content': [
            {'type': 'text', 'text': 'runtime context'},
          ],
        }),
        event(2, 'user/message', {
          'source': {'kind': 'user'},
          'content': [
            {'type': 'text', 'text': '看一下桌面'},
          ],
        }),
      ]);
      expect(rows, hasLength(1));
      expect(rows.single.kind, MeshRowKind.user);
      expect(rows.single.text, '看一下桌面');
    });

    test('reduces assistant text, reasoning, and tool results', () {
      final rows = reduceMeshEvents([
        event(1, 'assistant/message', {
          'turn': 1,
          'step': 1,
          'message': {
            'content': [
              {'type': 'reasoning', 'text': '先列目录'},
              {'type': 'tool-call', 'id': 'call-1', 'name': 'pwsh', 'arguments': '{"command":"dir"}'},
              {'type': 'text', 'text': '已完成。'},
            ],
          },
        }),
        event(2, 'tool/result', {
          'message': {
            'role': 'tool',
            'isError': false,
            'source': {'kind': 'tool', 'callId': 'call-1'},
            'content': [
              {'type': 'text', 'text': 'file.txt'},
            ],
          },
        }),
      ]);
      expect(rows.map((row) => row.kind), [
        MeshRowKind.reasoning,
        MeshRowKind.tool,
        MeshRowKind.assistant,
      ]);
      final tool = rows[1];
      expect(tool.toolName, 'pwsh');
      expect(tool.args, '{"command":"dir"}');
      expect(tool.result, 'file.txt');
      expect(tool.isError, isFalse);
    });

    test('attaches a tool result by callId even when the result has no name', () {
      final rows = reduceMeshEvents([
        event(1, 'tool/call', {'callId': 'c9', 'name': 'bash', 'arguments': 'ls'}),
        event(2, 'tool/result', {
          'callId': 'c9',
          'message': {
            'content': [
              {'type': 'text', 'text': 'ok'},
            ],
            'isError': true,
          },
        }),
      ]);
      expect(rows, hasLength(1));
      expect(rows.single.toolName, 'bash');
      expect(rows.single.args, 'ls');
      expect(rows.single.result, 'ok');
      expect(rows.single.isError, isTrue);
    });
  });

  group('mesh audit entries (FR-5)', () {
    test('parses all metadata fields and keeps optional fields nullable', () {
      final entry = MeshAuditEntry.fromJson({
        'id': 'a1',
        'timestamp': 1730000000000,
        'direction': 'inbound',
        'localDeviceName': '书房 Mac',
        'peerNodeId': 'node-phone',
        'peerDeviceName': '随身手机',
        'actor': 'orb-agent',
        'purpose': '查找手机昨日截图以识别订单号',
        'kind': 'fs_read',
        'action': 'list',
        'targetSummary': '/sdcard/Pictures/Screenshots',
        'approval': 'auto_readonly',
        'outcome': 'ok',
        'bytes': 48211,
        'durationMs': 12,
      });
      expect(entry.direction, 'inbound');
      expect(entry.outbound, isFalse);
      expect(entry.purpose, '查找手机昨日截图以识别订单号');
      expect(entry.bytes, 48211);
      expect(entry.durationMs, 12);
      expect(entry.errorCode, isNull);
      expect(entry.failed, isFalse);
    });

    test('marks rejected / permission-denied outcomes as failed', () {
      final rejected = MeshAuditEntry.fromJson({
        'direction': 'outbound', 'outcome': 'rejected', 'approval': 'user_rejected',
        'errorCode': 'USER_REJECTED',
      });
      expect(rejected.failed, isTrue);
      expect(rejected.outbound, isTrue);
      expect(rejected.errorCode, 'USER_REJECTED');
      final denied = MeshAuditEntry.fromJson({
        'direction': 'outbound', 'outcome': 'permission_denied',
        'errorCode': 'ANDROID_STORAGE_PERMISSION_DENIED',
      });
      expect(denied.failed, isTrue);
      expect(denied.errorCode, 'ANDROID_STORAGE_PERMISSION_DENIED');
    });
  });

  group('MeshApi.nodes', () {
    test('parses items wrapper, nodes wrapper, and bare array', () async {
      Object? payload = {
        'items': [
          {'nodeId': 'mac-1', 'name': 'Mac2', 'platform': 'darwin', 'online': true, 'self': false},
          {'nodeId': 'phone-1', 'name': 'Phone', 'platform': 'android', 'online': true, 'self': true},
        ],
      };
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((req) {
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(payload))
          ..close();
      });

      final api = MeshApi(DshConnection(Uri.parse('http://127.0.0.1:${server.port}')));

      final fromItems = await api.nodes();
      expect(fromItems.map((n) => n.nodeId), ['mac-1', 'phone-1']);
      expect(fromItems.first.supportsRemoteTouchpad, isTrue);
      expect(fromItems.last.supportsRemoteTouchpad, isFalse);

      payload = {
        'nodes': [
          {'nodeId': 'win-1', 'name': 'PC', 'platform': 'win32', 'online': true, 'self': false},
        ],
      };
      final fromNodes = await api.nodes();
      expect(fromNodes.map((n) => n.nodeId), ['win-1']);
      expect(fromNodes.single.supportsRemoteTouchpad, isTrue);

      payload = [
        {'nodeId': 'mac-2', 'name': 'MacBook', 'platform': 'darwin', 'online': true, 'self': false},
      ];
      final fromList = await api.nodes();
      expect(fromList.map((n) => n.nodeId), ['mac-2']);
      expect(fromList.single.supportsRemoteTouchpad, isTrue);
    });
  });
}