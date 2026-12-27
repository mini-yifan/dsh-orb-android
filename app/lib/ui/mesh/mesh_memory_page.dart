// 跨端超级记忆本: completely independent from Companion House memory.
// Shares the same `/.dsh-mesh/v1/memory/*` routes as desktop so users can browse,
// search, add, edit, or forget cross-device memories (with optional backup copy
// deletion) straight from the phone.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/mesh_state.dart';
import '../common/capsule_chip.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';

class MeshMemoryPage extends ConsumerStatefulWidget {
  const MeshMemoryPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const MeshMemoryPage());

  @override
  ConsumerState<MeshMemoryPage> createState() => _MeshMemoryPageState();
}

class _MeshMemoryPageState extends ConsumerState<MeshMemoryPage> {
  final _search = TextEditingController();
  String _kind = 'all';
  List<MeshMemoryItem> _items = const [];
  bool _loading = false;
  bool _busy = false;
  String? _error;
  int _load = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _isCoreProfile(MeshMemoryItem item) =>
      !item.isEpisode && (item.category == 'profile' || item.category == 'preference');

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
      final query = _search.text.trim();
      final items = await api.memoryItems(
        q: query.isEmpty ? null : query,
        kind: _kind,
      );
      if (!mounted || token != _load) return;
      setState(() {
        _items = items;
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

  Future<void> _syncNow() async {
    if (_busy) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.syncMemory();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.l10n.meshMemorySynced)));
      await _refresh();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is MeshApiException ? error.message : error.toString());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add({String initialCategory = 'note'}) async {
    final l10n = context.l10n;
    final result = await _showTextDialog(
      title: l10n.meshMemoryAddTitle,
      hint: l10n.meshMemoryAddHint,
      confirmLabel: l10n.commonSave,
      showCategoryPicker: true,
      initialCategory: initialCategory,
    );
    if (result == null || result.text.isEmpty || !mounted) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.addMemory(result.text, category: result.category);
      await _refresh();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is MeshApiException ? error.message : error.toString());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(MeshMemoryItem item) async {
    final l10n = context.l10n;
    final initial = item.isEpisode ? item.summary : item.content;
    final result = await _showTextDialog(
      title: l10n.meshMemoryEditTitle,
      hint: l10n.meshMemoryAddHint,
      initial: initial,
      confirmLabel: l10n.commonSave,
      showCategoryPicker: !item.isEpisode,
      initialCategory: item.category,
    );
    if (result == null || result.text.isEmpty || !mounted) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.updateMemory(
        item.kind,
        item.id,
        item.isEpisode
            ? {'summary': result.text}
            : {'content': result.text, 'category': result.category},
      );
      await _refresh();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is MeshApiException ? error.message : error.toString());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forget(MeshMemoryItem item) async {
    final l10n = context.l10n;
    var deleteBackup = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(l10n.meshMemoryForgetTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.meshMemoryForgetConfirm),
              if (item.hasBackup) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: deleteBackup,
                  title: Text(l10n.meshMemoryForgetDeleteBackup),
                  onChanged: (value) => setDialogState(() => deleteBackup = value == true),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.meshMemoryForgetAction),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.forgetMemory(item.kind, item.id, deleteBackup: deleteBackup);
      await _refresh();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is MeshApiException ? error.message : error.toString());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<_MemoryDialogResult?> _showTextDialog({
    required String title,
    required String hint,
    required String confirmLabel,
    String initial = '',
    bool showCategoryPicker = false,
    String initialCategory = 'note',
  }) => showDialog<_MemoryDialogResult>(
    context: context,
    builder: (_) => _MemoryTextDialog(
      title: title,
      hint: hint,
      initial: initial,
      confirmLabel: confirmLabel,
      showCategoryPicker: showCategoryPicker,
      initialCategory: initialCategory,
    ),
  );

  String _kindLabel(L10n l10n, String kind) {
    switch (kind) {
      case 'episode':
        return l10n.meshMemoryFilterEpisode;
      case 'fact':
        return l10n.meshMemoryFilterFact;
      default:
        return l10n.meshMemoryFilterAll;
    }
  }

  String _categoryLabel(L10n l10n, String category) {
    switch (category) {
      case 'profile':
        return l10n.meshMemoryCategoryProfile;
      case 'preference':
        return l10n.meshMemoryCategoryPreference;
      case 'project':
        return l10n.meshMemoryCategoryProject;
      default:
        return l10n.meshMemoryCategoryNote;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final showCore = _kind == 'all' || _kind == 'fact';
    final coreItems = showCore ? _items.where(_isCoreProfile).toList() : const <MeshMemoryItem>[];
    final otherItems = showCore ? _items.where((i) => !_isCoreProfile(i)).toList() : _items;

    return AppPage.list(
      title: l10n.meshMemoryPageTitle,
      subtitle: Text(l10n.meshMemoryPageSubtitle),
      actions: [
        IconButton(
          onPressed: _busy ? null : () => unawaited(_add()),
          tooltip: l10n.meshMemoryAddTitle,
          icon: const Icon(AppIcons.add),
        ),
        IconButton(
          onPressed: _busy ? null : () => unawaited(_syncNow()),
          tooltip: l10n.meshMemorySyncNow,
          icon: const Icon(AppIcons.autoSwitch),
        ),
        IconButton(
          onPressed: () => unawaited(_refresh()),
          tooltip: l10n.meshRefresh,
          icon: const Icon(AppIcons.refresh),
        ),
      ],
      children: [
        SettingsSection(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(AppIcons.info, size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.meshMemoryIndependentNotice,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => unawaited(_refresh()),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(AppIcons.search, size: 18),
              hintText: l10n.meshMemorySearchHint,
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _search.clear();
                        setState(() {});
                        unawaited(_refresh());
                      },
                      icon: const Icon(AppIcons.clear, size: 18),
                    ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in const ['all', 'episode', 'fact'])
                CapsuleChoiceChip(
                  label: _kindLabel(l10n, kind),
                  selected: _kind == kind,
                  onSelected: () {
                    if (_kind == kind) return;
                    setState(() => _kind = kind);
                    unawaited(_refresh());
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
            child: Text(l10n.meshMemoryEmpty),
          )
        else ...[
          if (coreItems.isNotEmpty)
            SettingsSection(
              title: l10n.meshMemoryCoreSectionTitle,
              footer: Text(l10n.meshMemoryCoreSectionFooter),
              children: [
                for (final item in coreItems) _memoryItemCard(l10n, item, isCore: true),
              ],
            ),
          if (otherItems.isNotEmpty)
            SettingsSection(
              title: coreItems.isNotEmpty ? l10n.meshMemoryWorkSectionTitle : null,
              children: [
                for (final item in otherItems) _memoryItemCard(l10n, item),
              ],
            ),
        ],
      ],
    );
  }

  Widget _memoryItemCard(L10n l10n, MeshMemoryItem item, {bool isCore = false}) {
    final theme = Theme.of(context);
    final time = DateTime.fromMillisecondsSinceEpoch(item.updatedAt);
    final stamp = '${time.year}-${_two(time.month)}-${_two(time.day)} '
        '${_two(time.hour)}:${_two(time.minute)}';
    final kindLabel = item.isEpisode
        ? l10n.meshMemoryKindEpisode
        : (isCore ? l10n.meshMemoryCoreBadge : l10n.meshMemoryKindFact);
    final sourceDevice = item.originDeviceName.isEmpty ? item.originNodeId : item.originDeviceName;
    final meta = [
      kindLabel,
      if (!item.isEpisode) _categoryLabel(l10n, item.category),
      if (sourceDevice.isNotEmpty) l10n.meshMemorySourcePrefix(sourceDevice),
      stamp,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            meta,
            style: theme.textTheme.labelSmall?.copyWith(
              color: isCore ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (item.isEpisode && item.title.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(item.title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 4),
          Text(item.isEpisode ? item.summary : item.content, style: theme.textTheme.bodyMedium),
          if (item.artifacts.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final artifact in item.artifacts) _artifactRow(l10n, artifact),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton.icon(
                onPressed: _busy ? null : () => unawaited(_edit(item)),
                icon: const Icon(AppIcons.edit, size: 16),
                label: Text(l10n.commonEdit),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: _busy ? null : () => unawaited(_forget(item)),
                style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                icon: const Icon(AppIcons.delete, size: 16),
                label: Text(l10n.meshMemoryForgetAction),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _artifactRow(L10n l10n, MeshMemoryArtifact artifact) {
    final theme = Theme.of(context);
    final badgeText = artifact.isBackedUp
        ? l10n.meshMemoryBackedUpBadge(artifact.backupDeviceName!)
        : l10n.meshMemoryNotBackedUpBadge;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.document, size: 15, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  artifact.fileName.isEmpty ? artifact.originPath : artifact.fileName,
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                badgeText,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: artifact.isBackedUp
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (artifact.smartPeek != null && artifact.smartPeek!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              artifact.smartPeek!,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}

class _MemoryDialogResult {
  const _MemoryDialogResult(this.text, this.category);
  final String text;
  final String category;
}

class _MemoryTextDialog extends StatefulWidget {
  const _MemoryTextDialog({
    required this.title,
    required this.hint,
    required this.confirmLabel,
    this.initial = '',
    this.showCategoryPicker = false,
    this.initialCategory = 'note',
  });

  final String title;
  final String hint;
  final String confirmLabel;
  final String initial;
  final bool showCategoryPicker;
  final String initialCategory;

  @override
  State<_MemoryTextDialog> createState() => _MemoryTextDialogState();
}

class _MemoryTextDialogState extends State<_MemoryTextDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);
  late String _category = _validCategory(widget.initialCategory);

  static String _validCategory(String value) {
    if (value == 'profile' || value == 'preference' || value == 'project' || value == 'note') {
      return value;
    }
    return 'note';
  }

  String _categoryLabel(L10n l10n, String category) {
    switch (category) {
      case 'profile':
        return l10n.meshMemoryCategoryProfile;
      case 'preference':
        return l10n.meshMemoryCategoryPreference;
      case 'project':
        return l10n.meshMemoryCategoryProject;
      default:
        return l10n.meshMemoryCategoryNote;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showCategoryPicker) ...[
            Text(l10n.meshMemoryCategoryLabel, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final cat in const ['profile', 'preference', 'project', 'note'])
                  CapsuleChoiceChip(
                    label: _categoryLabel(l10n, cat),
                    selected: _category == cat,
                    onSelected: () => setState(() => _category = cat),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _controller,
            maxLines: 4,
            autofocus: true,
            decoration: InputDecoration(
              hintText: widget.hint,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            _MemoryDialogResult(_controller.text.trim(), _category),
          ),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
