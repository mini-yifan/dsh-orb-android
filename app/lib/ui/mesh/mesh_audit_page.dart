// 互联访问记录: the phone's view of the lightweight bidirectional audit log.
// Direct FS/Exec calls never create a workspace-tree session, so this list is
// the only trace of cross-device access on this device (FR-5).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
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

  Future<void> _refresh() async {
    final l10n = appL10n;
    final api = ref.read(meshApiProvider);
    if (api == null) {
      setState(() => _error = l10n.meshEngineOff);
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
    final l10n = appL10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.meshAuditClear),
        content: Text(l10n.meshAuditClearConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.meshAuditCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.meshAuditClear),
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

  String _directionLabel(L10n l10n, String direction) {
    switch (direction) {
      case 'outbound':
        return l10n.meshAuditOutbound;
      case 'inbound':
        return l10n.meshAuditInbound;
      default:
        return l10n.meshAuditAll;
    }
  }

  String _outcomeLabel(L10n l10n, MeshAuditEntry entry) {
    switch (entry.outcome) {
      case 'rejected':
        return l10n.meshAuditRejected;
      case 'permission_denied':
        return l10n.meshAuditPermissionDenied;
      case 'error':
        return l10n.meshAuditFailed;
      default:
        return l10n.meshAuditOk;
    }
  }

  String _kindLabel(L10n l10n, MeshAuditEntry entry) {
    switch (entry.kind) {
      case 'fs_write':
        return l10n.meshAuditKindWrite;
      case 'fs_transfer':
        return l10n.meshAuditKindTransfer;
      case 'fs_manage':
        return l10n.meshAuditKindManage;
      case 'exec':
        return l10n.meshAuditKindExec;
      default:
        return l10n.meshAuditKindRead;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return AppPage.list(
      title: l10n.meshAuditOpen,
      subtitle: Text(l10n.meshAuditSubtitle),
      actions: [
        IconButton(
          onPressed: () => _refresh(),
          tooltip: l10n.meshAuditRefresh,
          icon: const Icon(AppIcons.refresh),
        ),
        IconButton(
          onPressed: _clear,
          tooltip: l10n.meshAuditClear,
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
                  label: _directionLabel(l10n, direction),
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
            child: Text(l10n.meshAuditEmpty),
          )
        else
          SettingsSection(
            footer: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text(l10n.meshAuditCount(_total)),
            ),
            children: [
              for (final entry in _items) _auditTile(l10n, entry),
            ],
          ),
      ],
    );
  }

  Widget _auditTile(L10n l10n, MeshAuditEntry entry) {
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
        '${_kindLabel(l10n, entry)} · ${entry.action}',
        _outcomeLabel(l10n, entry) + (entry.errorCode == null ? '' : ' (${entry.errorCode})'),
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
