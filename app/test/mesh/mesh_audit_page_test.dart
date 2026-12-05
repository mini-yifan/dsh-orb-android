import 'package:dsh_app/state/mesh_state.dart';
import 'package:dsh_app/ui/mesh/mesh_audit_page.dart';
import 'package:dsh_client/dsh_client.dart' show DshConnection;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';

class _FakeMeshApi extends MeshApi {
  _FakeMeshApi({this.logPage, this.error})
      : super(DshConnection(Uri.parse('http://127.0.0.1:9')));

  MeshAuditLogPage? logPage;
  Object? error;
  final directions = <String>[];
  int clearCalls = 0;

  @override
  Future<MeshAuditLogPage> fetchAuditLog({String direction = 'all', int limit = 200}) async {
    directions.add(direction);
    final failure = error;
    if (failure != null) throw failure;
    return logPage ?? const MeshAuditLogPage([], 0);
  }

  @override
  Future<int> clearAuditLog() async {
    clearCalls += 1;
    return clearCalls;
  }
}

MeshAuditEntry _entry({
  required String direction,
  required String peer,
  required String purpose,
  required String kind,
  required String action,
  String outcome = 'ok',
  String? errorCode,
  String target = '',
  int bytes = 0,
}) => MeshAuditEntry(
      id: '$peer-$action',
      timestamp: DateTime(2026, 12, 5, 21, 30).millisecondsSinceEpoch,
      direction: direction,
      localDeviceName: '备用手机',
      peerNodeId: 'node-$peer',
      peerDeviceName: peer,
      purpose: purpose,
      kind: kind,
      action: action,
      targetSummary: target,
      approval: 'user_allowed',
      outcome: outcome,
      bytes: bytes,
      errorCode: errorCode,
    );

void main() {
  testWidgets('lists both directions with purpose, peer, kind and outcome', (tester) async {
    usePhoneView(tester);
    final api = _FakeMeshApi(
      logPage: MeshAuditLogPage([
        _entry(
          direction: 'outbound',
          peer: 'Mac1',
          purpose: '把图片传到手机',
          kind: 'fs_write',
          action: 'write',
          target: '/sdcard/Download/a.jpg',
          bytes: 2048,
        ),
        _entry(
          direction: 'inbound',
          peer: 'DESKTOP-21VASOI',
          purpose: '在手机执行命令',
          kind: 'exec',
          action: 'exec',
          outcome: 'error',
          errorCode: 'SENSITIVE_PATH_DENIED',
        ),
      ], 2),
    );
    await tester.pumpWidget(testApp(const MeshAuditPage(), overrides: [meshApiProvider.overrideWithValue(api)]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('互联访问记录'), findsWidgets);
    expect(find.text('把图片传到手机'), findsOneWidget);
    expect(find.textContaining('写入'), findsWidgets);
    expect(find.textContaining('Mac1'), findsWidgets);
    expect(find.textContaining('DESKTOP-21VASOI'), findsWidgets);
    expect(find.textContaining('失败'), findsWidgets);
    expect(find.textContaining('SENSITIVE_PATH_DENIED'), findsOneWidget);
    expect(find.textContaining('共 2 条记录'), findsOneWidget);

    await tester.tap(find.text('其他设备访问本机'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(api.directions, ['all', 'inbound']);
  });

  testWidgets('shows the empty line when this device has no rows', (tester) async {
    usePhoneView(tester);
    final api = _FakeMeshApi(logPage: const MeshAuditLogPage([], 0));
    await tester.pumpWidget(testApp(const MeshAuditPage(), overrides: [meshApiProvider.overrideWithValue(api)]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('暂无互联访问记录。'), findsOneWidget);
  });

  testWidgets('a missing engine explains itself instead of an empty list', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(const MeshAuditPage(), overrides: [meshApiProvider.overrideWithValue(null)]));
    await tester.pump();
    expect(find.textContaining('互联'), findsWidgets);
    // meshEngineOff wording is shared with the mesh page.
    expect(find.textContaining('引擎'), findsWidgets);
  });

  testWidgets('a failing request shows the host message', (tester) async {
    usePhoneView(tester);
    final api = _FakeMeshApi(error: const MeshApiException(500, 'audit_unreadable', '审计日志不可读'));
    await tester.pumpWidget(testApp(const MeshAuditPage(), overrides: [meshApiProvider.overrideWithValue(api)]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('审计日志不可读'), findsOneWidget);
  });

  testWidgets('clearing asks first, then refreshes', (tester) async {
    usePhoneView(tester);
    final api = _FakeMeshApi(logPage: const MeshAuditLogPage([], 0));
    await tester.pumpWidget(testApp(const MeshAuditPage(), overrides: [meshApiProvider.overrideWithValue(api)]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip('清空访问记录'));
    await tester.pumpAndSettle();
    expect(find.text('确定清空全部互联访问记录吗？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '清空访问记录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(api.clearCalls, 1);
    expect(api.directions.length, greaterThanOrEqualTo(2));
  });
}
