// 互联访问记录: the phone's view of the lightweight bidirectional audit log.
// Direct FS/Exec calls never create a workspace-tree session, so this list is
// the only trace of cross-device access on this device (FR-5).
//
// Strings are kept local (bilingual) instead of adding ARB keys: this page is
// self-contained and the locale follows the app's current locale.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/mesh_state.dart';
import '../common/capsule_chip.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';

class MeshAuditPage extends ConsumerStatefulWidget {
  const MeshAuditPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const MeshAuditPage());

  @override
  ConsumerState<MeshAuditPage> createState() => _MeshAuditPageState();
}

class _MeshAuditPageState extends ConsumerState<MeshAuditPage> {
  String _direction = 'all';
  List<MeshAuditEntry> _items = const [];
  int _total = 0;
  bool _loading = false;
  String? _error;
  int _load = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  bool get _zh => (Localizations.maybeLocaleOf(context)?.languageCode ?? 'en') == 'zh';

  String _t(String zh, String en) => _zh ? zh : en;

  Future<void> _refresh() async {
    final api = ref.read(meshApiProvider);
    if (api == null) {
      setState(() => _error = _t('本机引擎未运行。', 'The local engine is not running.'));
      return;
    }
    final token = ++_load;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await api.fetchAuditLog(direction: _direction, limit: 200);
      if (!mounted || token != _load) return;
      setState(() {
        _items = page.items;
        _total = page.total;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || token != _load) return;
      setState(() {
        _error = error is MeshApiException ? error.message : error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t('清空访问记录', 'Clear access log')),
        content: Text(_t('确定清空全部互联访问记录吗？', 'Clear all interconnect access records?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(_t('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(_t('清空', 'Clear')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    try {
      await api.clearAuditLog();
      await _refresh();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is MeshApiException ? error.message : error.toString());
      }
    }
  }

  String _directionLabel(String direction) {
    switch (direction) {
      case 'outbound':
        return _t('本机访问其他设备', 'Outbound');
      case 'inbound':
        return _t('其他设备访问本机', 'Inbound');
      default:
        return _t('全部', 'All');
    }
  }

  String _outcomeLabel(MeshAuditEntry entry) {
    switch (entry.outcome) {
      case 'rejected':
        return _t('用户拒绝', 'Rejected by user');
      case 'permission_denied':
        return _t('权限不足', 'Permission denied');
      case 'error':
        return _t('失败', 'Failed');
      default:
        return _t('成功', 'OK');
    }
  }

  String _kindLabel(MeshAuditEntry entry) {
    switch (entry.kind) {
      case 'fs_write':
        return _t('写入', 'Write');
      case 'fs_transfer':
        return _t('传输', 'Transfer');
      case 'fs_manage':
        return _t('变更', 'Manage');
      case 'exec':
        return _t('命令', 'Command');
      default:
        return _t('读取', 'Read');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppPage.list(
      title: _t('互联访问记录', 'Interconnect access log'),
      subtitle: Text(_t(
        '只记录时间、设备、任务目的、操作与结果，不保存文件内容。',
        'Only time, devices, task purpose, operation and result are stored — never file contents.',
      )),
      actions: [
        IconButton(
          onPressed: () => _refresh(),
          tooltip: _t('刷新', 'Refresh'),
          icon: const Icon(AppIcons.refresh),
        ),
        IconButton(
          onPressed: _clear,
          tooltip: _t('清空', 'Clear'),
          icon: const Icon(AppIcons.delete),
        ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final direction in const ['all', 'outbound', 'inbound'])
                CapsuleChoiceChip(
                  label: _directionLabel(direction),
                  selected: _direction == direction,
                  onSelected: () {
                    if (_direction == direction) return;
                    setState(() => _direction = direction);
                    _refresh();
                  },
                ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          )
        else if (_loading && _items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Text(_t('暂无互联访问记录。', 'No interconnect access records yet.')),
          )
        else
          SettingsSection(
            children: [
              for (final entry in _items) _auditTile(entry),
            ],
            footer: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text(_t('共 $_total 条记录（最多显示 200 条）', '$_total records (showing up to 200)')),
            ),
          ),
      ],
    );
  }

  Widget _auditTile(MeshAuditEntry entry) {
    final theme = Theme.of(context);
    final time = DateTime.fromMillisecondsSinceEpoch(entry.timestamp);
    final stamp = '${time.year}-${_two(time.month)}-${_two(time.day)} '
        '${_two(time.hour)}:${_two(time.minute)}:${_two(time.second)}';
    return SettingsTile(
      icon: entry.outbound ? AppIcons.send : AppIcons.download,
      title: entry.purpose.isEmpty ? entry.action : entry.purpose,
      subtitle: [
        stamp,
        '${entry.outbound ? '→' : '←'} ${entry.peerDeviceName.isEmpty ? entry.peerNodeId : entry.peerDeviceName}',
        '${_kindLabel(entry)} · ${entry.action}',
        _outcomeLabel(entry) + (entry.errorCode == null ? '' : ' (${entry.errorCode})'),
        if (entry.targetSummary.isNotEmpty) entry.targetSummary,
      ].join('\n'),
      trailing: Icon(
        entry.failed ? AppIcons.error : AppIcons.done,
        size: 16,
        color: entry.failed ? theme.colorScheme.error : null,
      ),
    );
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}
