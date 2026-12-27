import 'package:dsh_app/state/mesh_state.dart';
import 'package:dsh_app/ui/mesh/mesh_memory_page.dart';
import 'package:dsh_app/ui/mesh/mesh_page.dart';
import 'package:dsh_client/dsh_client.dart' show DshConnection;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';

class _FakeMemoryMeshApi extends MeshApi {
  _FakeMemoryMeshApi({
    List<MeshMemoryItem>? items,
  }) : _items = List.of(items ?? _defaultItems),
       super(DshConnection(Uri.parse('http://127.0.0.1:9')));

  final List<MeshMemoryItem> _items;
  bool _mailbox = false;
  bool _backupEnabled = false;
  String _targetNodeId = '';
  final List<String?> queries = [];
  final List<String> kinds = [];
  final List<Map<String, Object?>> memoryPrefPatches = [];
  final List<Map<String, Object?>> backupPrefPatches = [];
  final List<(String, String)> added = [];
  final List<(String, String, Map<String, Object?>)> updated = [];
  final List<(String, String, bool)> forgotten = [];
  int syncCalls = 0;

  static final _defaultItems = <MeshMemoryItem>[
    const MeshMemoryItem(
      id: 'ep-1',
      kind: 'episode',
      originNodeId: 'mac',
      originDeviceName: '书房 Mac',
      updatedAt: 1760000000000,
      title: '完成季度汇报 PPT',
      summary: '修改了第 3 页市场图表并调整配色',
      artifacts: [
        MeshMemoryArtifact(
          fileName: 'Q4-Report.pptx',
          originPath: '/Users/demo/Q4-Report.pptx',
          backupStatus: 'backed-up',
          backupDeviceName: '云电脑 Win11',
          backupPath: 'D:\\OrbBackups\\Q4-Report.pptx',
          smartPeek: 'Q4 营收同比增长 24%',
        ),
        MeshMemoryArtifact(
          fileName: 'notes.txt',
          originPath: '/Users/demo/notes.txt',
          backupStatus: 'skipped',
        ),
      ],
    ),
    const MeshMemoryItem(
      id: 'f-profile',
      kind: 'fact',
      originNodeId: 'phone',
      originDeviceName: '随身手机',
      updatedAt: 1760000050000,
      content: '用户叫老高，称呼你为小奥',
      category: 'profile',
    ),
    const MeshMemoryItem(
      id: 'f-1',
      kind: 'fact',
      originNodeId: 'phone',
      originDeviceName: '随身手机',
      updatedAt: 1760000100000,
      content: '做汇报 PPT 默认用深色简洁风格',
      category: 'preference',
    ),
  ];

  @override
  Future<MeshStatus> status() async => const MeshStatus(
    paired: true,
    serverUrl: 'https://mesh.example',
    node: MeshNode(
      nodeId: 'phone',
      name: '随身手机',
      platform: 'android',
      online: true,
      self: true,
    ),
    connection: 'connected',
    peersOnline: 1,
    peersTotal: 1,
  );

  @override
  Future<MeshTree> tree() async => MeshTree.fromJson({
    'cursor': 1,
    'nodes': [
      {
        'nodeId': 'phone',
        'name': '随身手机',
        'platform': 'android',
        'online': true,
        'self': true,
        'workspaces': [],
      },
      {
        'nodeId': 'pc',
        'name': '云电脑 Win11',
        'platform': 'win32',
        'online': true,
        'workspaces': [],
      },
    ],
  });

  @override
  Future<MeshMemoryStatus> memoryStatus() async => MeshMemoryStatus(
    prefs: MeshMemoryPrefs(
      enabled: true,
      offlineMailboxEnabled: _mailbox,
      smartPeekEnabled: true,
      incognito: false,
    ),
    episodeCount: _items.where((i) => i.isEpisode).length,
    factCount: _items.where((i) => !i.isEpisode).length,
    serverStorageMode: _mailbox ? 'encrypted-mailbox' : 'zero-storage',
  );

  @override
  Future<MeshMemoryPrefs> updateMemoryPrefs(Map<String, Object?> patch) async {
    memoryPrefPatches.add(patch);
    if (patch['offlineMailboxEnabled'] is bool) {
      _mailbox = patch['offlineMailboxEnabled'] as bool;
    }
    return MeshMemoryPrefs(offlineMailboxEnabled: _mailbox);
  }

  @override
  Future<MeshMemoryStatus> setMemoryIncognito(bool enabled, {String? sessionId}) async =>
      memoryStatus();

  @override
  Future<List<MeshMemoryItem>> memoryItems({String? q, String kind = 'all', int limit = 80}) async {
    queries.add(q);
    kinds.add(kind);
    return _items.where((item) {
      if (kind != 'all' && item.kind != kind) return false;
      if (q != null && q.isNotEmpty) {
        final hay = '${item.title} ${item.summary} ${item.content}'.toLowerCase();
        if (!hay.contains(q.toLowerCase())) return false;
      }
      return true;
    }).toList();
  }

  @override
  Future<MeshMemoryItem> addMemory(String content, {String category = 'note'}) async {
    added.add((content, category));
    final item = MeshMemoryItem(
      id: 'f-new',
      kind: 'fact',
      originNodeId: 'phone',
      originDeviceName: '随身手机',
      updatedAt: 1760000200000,
      content: content,
      category: category,
    );
    _items.add(item);
    return item;
  }

  @override
  Future<MeshMemoryItem> updateMemory(String kind, String id, Map<String, Object?> patch) async {
    updated.add((kind, id, patch));
    final idx = _items.indexWhere((i) => i.kind == kind && i.id == id);
    final old = _items[idx];
    final next = MeshMemoryItem(
      id: old.id,
      kind: old.kind,
      originNodeId: old.originNodeId,
      originDeviceName: old.originDeviceName,
      updatedAt: old.updatedAt,
      title: old.title,
      summary: (patch['summary'] as String?) ?? old.summary,
      content: (patch['content'] as String?) ?? old.content,
      category: (patch['category'] as String?) ?? old.category,
      artifacts: old.artifacts,
    );
    _items[idx] = next;
    return next;
  }

  @override
  Future<void> forgetMemory(String kind, String id, {bool deleteBackup = false}) async {
    forgotten.add((kind, id, deleteBackup));
    _items.removeWhere((i) => i.kind == kind && i.id == id);
  }

  @override
  Future<Map<String, Object?>> syncMemory() async {
    syncCalls += 1;
    return {'ok': true};
  }

  @override
  Future<MeshBackupStatus> backupStatus() async => MeshBackupStatus(
    prefs: MeshBackupPrefs(
      enabled: _backupEnabled,
      targetNodeId: _targetNodeId.isEmpty ? null : _targetNodeId,
      maxFileBytes: 100 * 1024 * 1024,
    ),
    targetNodeName: _targetNodeId == 'pc' ? '云电脑 Win11' : null,
    targetOnline: _targetNodeId == 'pc',
    localFileCount: 2,
    localUsedBytes: 12 * 1024 * 1024,
  );

  @override
  Future<MeshBackupPrefs> updateBackupPrefs(Map<String, Object?> patch) async {
    backupPrefPatches.add(patch);
    if (patch['enabled'] is bool) _backupEnabled = patch['enabled'] as bool;
    if (patch['targetNodeId'] is String) _targetNodeId = patch['targetNodeId'] as String;
    return MeshBackupPrefs(enabled: _backupEnabled, targetNodeId: _targetNodeId);
  }
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

void main() {
  group('super memory & backup models', () {
    test('parses memory status, artifacts with smartPeek, and backup status', () {
      final status = MeshMemoryStatus.fromJson({
        'prefs': {
          'enabled': true,
          'offlineMailboxEnabled': true,
          'smartPeekEnabled': false,
          'incognito': false,
        },
        'episodeCount': 3,
        'factCount': 4,
        'pendingMailboxCount': 1,
        'lastSyncAt': 1760000000000,
        'serverStorageMode': 'encrypted-mailbox',
      });
      expect(status.totalCount, 7);
      expect(status.prefs.offlineMailboxEnabled, isTrue);
      expect(status.prefs.smartPeekEnabled, isFalse);
      expect(status.serverStorageMode, 'encrypted-mailbox');

      final item = MeshMemoryItem.fromJson({
        'id': 'e1',
        'kind': 'episode',
        'originNodeId': 'mac',
        'originDeviceName': 'MacBook',
        'updatedAt': 1234,
        'title': '修改合同',
        'summary': '更新了付款条款',
        'artifacts': [
          {
            'fileName': 'contract.docx',
            'originPath': '/tmp/contract.docx',
            'backupStatus': 'backed-up',
            'backup': {
              'deviceName': '云电脑',
              'backupPath': 'D:\\backup\\contract.docx',
            },
            'smartPeek': '甲方付款周期 30 天',
          },
          {
            'fileName': 'draft.txt',
            'originPath': '/tmp/draft.txt',
            'backupStatus': 'skipped',
          },
        ],
      });
      expect(item.isEpisode, isTrue);
      expect(item.hasBackup, isTrue);
      expect(item.artifacts.first.isBackedUp, isTrue);
      expect(item.artifacts.first.backupDeviceName, '云电脑');
      expect(item.artifacts.first.smartPeek, '甲方付款周期 30 天');
      expect(item.artifacts.last.isBackedUp, isFalse);

      final backup = MeshBackupStatus.fromJson({
        'prefs': {
          'enabled': true,
          'targetNodeId': 'win-cloud',
          'maxFileBytes': 100 * 1024 * 1024,
        },
        'targetNodeName': '云电脑',
        'targetOnline': true,
        'localFileCount': 5,
        'localUsedBytes': 20 * 1024 * 1024,
      });
      expect(backup.prefs.enabled, isTrue);
      expect(backup.targetNodeName, '云电脑');
      expect(backup.targetOnline, isTrue);
      expect(backup.localFileCount, 5);
    });
  });

  testWidgets('MeshMemoryPage shows independence notice, filters, searches, adds, edits, and forgets with backup deletion', (
    tester,
  ) async {
    usePhoneView(tester);
    final api = _FakeMemoryMeshApi();
    await tester.pumpWidget(
      testApp(
        const MeshMemoryPage(),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('伙伴小屋'), findsOneWidget);
    expect(find.text('常驻个人画像与习惯'), findsOneWidget);
    expect(find.text('跨端工作记录'), findsOneWidget);
    expect(find.text('用户叫老高，称呼你为小奥'), findsOneWidget);
    expect(find.text('完成季度汇报 PPT'), findsOneWidget);
    expect(find.text('已备份至 云电脑 Win11'), findsOneWidget);
    expect(find.text('仅记录记忆（未备份）'), findsOneWidget);
    expect(find.text('Q4 营收同比增长 24%'), findsOneWidget);
    expect(find.text('做汇报 PPT 默认用深色简洁风格'), findsOneWidget);

    // Filter to facts only.
    await tester.tap(find.text('画像与偏好').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(api.kinds.last, 'fact');
    expect(find.text('完成季度汇报 PPT'), findsNothing);
    expect(find.text('用户叫老高，称呼你为小奥'), findsOneWidget);
    expect(find.text('做汇报 PPT 默认用深色简洁风格'), findsOneWidget);

    // Back to all and search.
    await tester.tap(find.text('全部'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'PPT');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(api.queries.last, 'PPT');

    // Clear search so all items (including newly added profile fact) are visible.
    await tester.enterText(find.byType(TextField), '');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Add a memory with explicit profile category chosen.
    await tester.tap(find.byTooltip('添加一条记忆'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('个人画像'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '负责 AI 产品架构');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(api.added, [('负责 AI 产品架构', 'profile')]);

    // Edit the pinned profile fact and switch its category to preference.
    await _tapVisible(tester, find.text('编辑').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('偏好习惯'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '回答简洁先给结论');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(api.updated.single.$1, 'fact');
    expect(api.updated.single.$2, 'f-profile');
    expect(api.updated.single.$3, {'content': '回答简洁先给结论', 'category': 'preference'});

    // Forget the work episode (after the 3 pinned core facts) with optional backup deletion checked.
    await _tapVisible(tester, find.text('忘掉').at(3));
    await tester.pumpAndSettle();
    expect(find.text('同时删除备份设备上的对应文件副本'), findsOneWidget);
    await tester.tap(find.text('同时删除备份设备上的对应文件副本'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '忘掉'));
    await tester.pumpAndSettle();
    expect(api.forgotten, [('episode', 'ep-1', true)]);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('MeshPage shows Super Memory and Backup controls, persists switches/target, and opens MeshMemoryPage', (
    tester,
  ) async {
    usePhoneView(tester);
    final api = _FakeMemoryMeshApi();
    await tester.pumpWidget(
      testApp(
        const MeshPage(),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Toggle offline encrypted mailbox switch.
    final mailboxTile = find.text('离线加密暂存信箱（默认关闭）');
    await Scrollable.ensureVisible(tester.element(mailboxTile), alignment: 0.5);
    await tester.pump();
    await tester.tap(mailboxTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.memoryPrefPatches, [{'offlineMailboxEnabled': true}]);

    // Pick backup device.
    final targetTile = find.text('指定备份设备');
    await _tapVisible(tester, targetTile);
    await tester.pumpAndSettle();
    expect(find.text('选择备份设备'), findsOneWidget);
    await tester.tap(find.text('云电脑 Win11 (在线)'));
    await tester.pumpAndSettle();
    expect(api.backupPrefPatches, [{'targetNodeId': 'pc'}]);

    // Open Super Memory page from Interconnect settings.
    final openBook = find.text('查看超级记忆本');
    await _tapVisible(tester, openBook);
    await tester.pumpAndSettle();
    expect(find.text('超级记忆本'), findsWidgets);
    expect(find.textContaining('伙伴小屋'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
