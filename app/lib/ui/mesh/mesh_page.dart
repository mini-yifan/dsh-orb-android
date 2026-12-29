import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';
import '../../state/mesh_state.dart';
import '../../usage/usage_stats.dart';
import '../common/overview_card.dart';
import '../common/status_dot.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import 'mesh_audit_page.dart';
import 'mesh_memory_page.dart';
import 'mesh_session_page.dart';
import 'mesh_touchpad_page.dart';
import 'mesh_ui.dart';

/// 互联: this phone's view of the Mesh. It talks to the local engine's
/// `/.dsh-mesh/v1` routes with the same authenticated [DshConnection] as the
/// rest of the app; the plugin does the peer work.
///
/// Joining follows the desktop settings page: flip the switch, the system
/// browser opens the account server, the user approves this phone there, and
/// this page polls until the plugin has the credentials.
class MeshPage extends ConsumerStatefulWidget {
  const MeshPage({super.key});

  static Route<void> route() => MaterialPageRoute<void>(builder: (_) => const MeshPage());

  @override
  ConsumerState<MeshPage> createState() => _MeshPageState();
}

class _MeshPageState extends ConsumerState<MeshPage> with WidgetsBindingObserver {
  /// How often the page re-checks a link the browser is holding.
  static const _linkPollInterval = Duration(seconds: 2);

  /// Built-in default Mesh server for DSH Orb; users running a self-hosted
  /// server can replace it in the address field at any time.
  static const _fallbackDefaultServer = 'https://dshorb.top';

  String _resolvedDefaultServer([MeshStatus? status]) {
    final fromPlugin = (status ?? _status)?.defaultServer.trim() ?? '';
    return fromPlugin.isNotEmpty ? fromPlugin : _fallbackDefaultServer;
  }

  final _server = TextEditingController();
  final _deviceName = TextEditingController();
  final _expanded = <String>{};
  final _collapsedWorkspaces = <String>{};
  String? _expandedPeerId;
  String? _creatingWorkspaceKey;
  MeshStatus? _status;
  MeshTree? _tree;
  MeshPrefs? _prefs;
  MeshMemoryStatus? _memoryStatus;
  MeshBackupStatus? _backupStatus;
  bool _loading = true;
  bool _pairingBusy = false;
  bool _memoryBusy = false;
  bool _dropBusy = false;
  String? _error;
  Timer? _poll;
  Timer? _linkPoll;
  int _load = 0;

  /// The browser hand-off in flight, if any.
  MeshLinkStart? _link;
  bool _serverTouched = false;
  bool _deviceNameTouched = false;
  String _suggestedDeviceModel = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadDeviceSuggestion());
    unawaited(_refresh());
    _startPolling();
  }

  void _startPolling() {
    if (_poll != null || !mounted) return;
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      unawaited(_refresh(quiet: true));
    });
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPolling();
      if (mounted && ModalRoute.of(context)?.isCurrent != false) {
        unawaited(_refresh(quiet: true));
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _stopPolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopPolling();
    _linkPoll?.cancel();
    _server.dispose();
    _deviceName.dispose();
    super.dispose();
  }

  Future<void> _loadDeviceSuggestion() async {
    try {
      final info = await ref.read(usageDeviceProvider)();
      final model = info.model.trim();
      if (!mounted || model.isEmpty) return;
      setState(() {
        _suggestedDeviceModel = model;
        _syncDeviceNameFromStatus(_status);
      });
    } catch (_) {}
  }

  void _syncDeviceNameFromStatus(MeshStatus? status) {
    if (_deviceNameTouched) return;
    final fromStatus = status?.deviceName.trim() ?? '';
    final preferred = (status?.deviceNameSaved == true && fromStatus.isNotEmpty)
        ? fromStatus
        : (_suggestedDeviceModel.isNotEmpty
            ? _suggestedDeviceModel
            : (fromStatus.isNotEmpty ? fromStatus : 'android-node'));
    if (_deviceName.text != preferred) {
      _deviceName.text = preferred;
    }
  }

  Future<void> _refresh({bool quiet = false}) async {
    final api = ref.read(meshApiProvider);
    final token = ++_load;
    if (api == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _status = null;
          _tree = null;
          _prefs = null;
          _memoryStatus = null;
          _backupStatus = null;
          _error = null;
        });
      }
      return;
    }
    if (!quiet && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final status = await api.status();
      final tree = status.paired ? await api.tree() : const MeshTree(nodes: [], cursor: 0);
      final prefs = status.paired
          ? await api.prefs().then<MeshPrefs?>((v) => v).catchError((_) => null)
          : null;
      final memoryStatus = status.paired
          ? await api.memoryStatus().then<MeshMemoryStatus?>((v) => v).catchError((_) => null)
          : null;
      final backupStatus = status.paired
          ? await api.backupStatus().then<MeshBackupStatus?>((v) => v).catchError((_) => null)
          : null;
      if (!mounted || token != _load) return;
      setState(() {
        _status = status;
        _tree = tree;
        _prefs = prefs;
        _memoryStatus = memoryStatus;
        _backupStatus = backupStatus;
        _loading = false;
        // A quiet poll must not wipe the message from the last action: the
        // user would see their failed tap as "nothing happened".
        if (!quiet) _error = null;
        // Offer the deployment's server until the user types their own, but
        // never overwrite an address they are already editing.
        final fallback = _resolvedDefaultServer(status);
        if (!_serverTouched && _server.text.trim().isEmpty && fallback.isNotEmpty) {
          _server.text = fallback;
        }
        _syncDeviceNameFromStatus(status);
      });
    } catch (error) {
      if (!mounted || token != _load) return;
      setState(() {
        _loading = false;
        // A background poll failing is not the user's action; keep quiet about
        // it while the page already shows what they did.
        if (!quiet || _status == null) _error = _errorText(error);
      });
    }
  }

  String _errorText(Object error) {
    final l10n = context.l10n;
    if (error is MeshApiException) {
      return error.message.isEmpty ? l10n.meshRequestFailed : error.message;
    }
    return error.toString();
  }

  /// The address the switch links against: what the user typed, or the default
  /// server when the field is untouched.
  String get _targetServer {
    final typed = _server.text.trim();
    return typed.isEmpty ? _resolvedDefaultServer() : typed;
  }

  /// Flip the switch on: create the link, open the browser, then poll for the
  /// approval. Nothing here blocks on the browser.
  Future<void> _join() async {
    final api = ref.read(meshApiProvider);
    if (api == null) {
      setState(() => _error = context.l10n.meshEngineOff);
      return;
    }
    final target = _targetServer;
    if (target.isEmpty) {
      setState(() => _error = context.l10n.meshServerRequired);
      return;
    }
    final deviceName = _deviceName.text.trim();
    if (deviceName.isEmpty) {
      setState(() => _error = context.l10n.meshNameEmpty);
      return;
    }
    setState(() {
      _pairingBusy = true;
      _error = null;
    });
    try {
      final started = await api.startLink(target, name: deviceName);
      if (!mounted) return;
      if (started.approvalUrl.isEmpty) {
        throw const MeshApiException(0, 'link_failed', '');
      }
      setState(() => _link = started);
      final opened = await _launchApprovalUrl(started.approvalUrl);
      if (!mounted) return;
      if (!opened) {
        // The card keeps the URL visible so it can be copied with one tap.
        setState(() => _error = context.l10n.meshLinkOpenFailed);
      }
      _startLinkPolling();
    } catch (error) {
      if (mounted) {
        setState(() {
          _link = null;
          _error = _errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _pairingBusy = false);
    }
  }

  /// Ask the browser approval question every couple of seconds. Polling beats
  /// one long request here: Android suspends the app while the browser is in
  /// front, and the plugin keeps the pending link across that gap.
  void _startLinkPolling() {
    _linkPoll?.cancel();
    _linkPoll = Timer.periodic(_linkPollInterval, (_) => unawaited(_pollLink()));
  }

  Future<void> _pollLink() async {
    final api = ref.read(meshApiProvider);
    if (api == null || _link == null) return;
    try {
      final result = await api.pollLink();
      if (!mounted) return;
      if (result.pending) return;
      _linkPoll?.cancel();
      _deviceNameTouched = false;
      setState(() {
        _link = null;
        _status = result.status ?? _status;
      });
      await _refresh();
    } catch (error) {
      if (!mounted) return;
      _linkPoll?.cancel();
      setState(() {
        _link = null;
        _error = _errorText(error);
      });
    }
  }

  /// Flip the switch off while the browser is still open.
  Future<void> _cancelLink() async {
    _linkPoll?.cancel();
    final api = ref.read(meshApiProvider);
    setState(() => _link = null);
    await api?.cancelLink().catchError((_) {});
  }

  Future<void> _unpair() async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.meshLeave),
        content: Text(l10n.meshLeaveConfirm),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l10n.commonCancel)),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l10n.meshLeave)),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    try {
      await api.unpair();
      _deviceNameTouched = false;
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    }
  }

  Future<void> _rename() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initial: _status?.node?.name ?? ''),
    );
    if (name == null || !mounted) return;
    if (name.trim().isEmpty) {
      setState(() => _error = context.l10n.meshNameEmpty);
      return;
    }
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    try {
      await api.rename(name.trim());
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final api = ref.watch(meshApiProvider);
    final status = _status;
    return AppPage.list(
      title: l10n.meshTitle,
      subtitle: Text(l10n.meshSubtitle),
      actions: [
        IconButton(
          onPressed: () => unawaited(_refresh()),
          tooltip: l10n.meshRefresh,
          icon: const Icon(AppIcons.refresh),
        ),
      ],
      children: [
        if (api == null)
          _messageCard(l10n.meshEngineOff)
        else if (status == null && _loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (status?.paired != true) ...[
          if (_error != null) _errorCard(_error!),
          _joinCard(l10n),
          // The access log outlives pairing: after 「退出互联」 the user must
          // still be able to audit what happened on this device.
          _auditSection(l10n),
        ] else ...[
          if (_error != null) _errorCard(_error!),
          _header(l10n, status!),
          _renameSection(l10n),
          _treeSection(l10n, _tree),
          if (_prefs != null) _dropSection(l10n, _prefs!),
          if (_memoryStatus != null) _memorySection(l10n, _memoryStatus!),
          if (_backupStatus != null) _backupSection(l10n, _backupStatus!),
          _auditSection(l10n),
          _leaveSection(l10n),
        ],
      ],
    );
  }

  Widget _messageCard(String text) => SettingsSection(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ],
  );

  Widget _errorCard(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Material(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(AppIcons.error, size: 18, color: Theme.of(context).colorScheme.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _joinCard(L10n l10n) {
    final linking = _link != null;
    final defaultServer = _resolvedDefaultServer();
    return SettingsSection(
      title: l10n.meshJoinTitle,
      footer: Text(l10n.meshJoinHint),
      children: [
        SettingsSwitchTile(
          icon: AppIcons.link,
          title: l10n.meshConnectToggle,
          subtitle: linking
              ? l10n.meshWaitingApproval
              : l10n.meshConnectToggleHint,
          value: linking,
          onChanged: _pairingBusy
              ? null
              : (next) => unawaited(next ? _join() : _cancelLink()),
        ),
        if (_pairingBusy && !linking)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(
              children: [
                const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 12),
                Text(l10n.meshOpeningBrowser, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        if (defaultServer.isNotEmpty && !linking)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.meshServerDefaultHint(defaultServer),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: TextField(
            controller: _server,
            enabled: !_pairingBusy && !linking,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: l10n.meshServerAddress,
              hintText: l10n.meshServerAddressPlaceholder,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() => _serverTouched = true),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _deviceName,
            enabled: !_pairingBusy && !linking,
            decoration: InputDecoration(
              labelText: l10n.meshDeviceNameLabel,
              hintText: l10n.meshDeviceNameHint,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() => _deviceNameTouched = true),
          ),
        ),
        if (linking) ...[
          if (_link!.approvalUrl.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                l10n.meshApprovalFallback,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (_link!.approvalUrl.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SelectableText(
                _link!.approvalUrl,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(_reopenBrowser()),
                    icon: const Icon(AppIcons.openExternal, size: 18),
                    label: Text(l10n.meshOpenBrowserAgain),
                  ),
                ),
                if (_link!.approvalUrl.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => unawaited(_copyApprovalUrl()),
                    icon: const Icon(AppIcons.copy, size: 18),
                    label: Text(l10n.meshCopyLink),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Try external browser first (easier to switch browsers), then platform
  /// default and in-app Custom Tabs as fallbacks on restrictive Android ROMs.
  Future<bool> _launchApprovalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return false;
    for (final mode in const [
      LaunchMode.externalApplication,
      LaunchMode.platformDefault,
      LaunchMode.inAppBrowserView,
    ]) {
      try {
        if (await launchUrl(uri, mode: mode)) return true;
      } catch (_) {
        // Try the next launch mode.
      }
    }
    return false;
  }

  Future<void> _copyApprovalUrl() async {
    final url = _link?.approvalUrl ?? '';
    if (url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.meshLinkCopied)));
  }

  Future<void> _reopenBrowser() async {
    final url = _link?.approvalUrl ?? '';
    if (url.isEmpty) return;
    final opened = await _launchApprovalUrl(url);
    if (!opened && mounted) setState(() => _error = context.l10n.meshLinkOpenFailed);
  }

  Widget _header(L10n l10n, MeshStatus status) => OverviewCard(
    leading: const OverviewGlyph(AppIcons.remoteHost, tint: 4),
    title: Text(status.node?.name ?? l10n.meshThisPhone),
    subtitle: Text('${status.serverUrl} · ${l10n.meshPeers(status.peersOnline, status.peersTotal)}'),
    footer: OverviewFooter(
      tone: status.connected ? StatusTone.ok : StatusTone.warn,
      text: status.connected ? l10n.meshConnected : l10n.meshOffline,
    ),
    onTap: () => unawaited(_refresh()),
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
  );

  Widget _treeSection(L10n l10n, MeshTree? tree) {
    final peers = [...?tree?.peers];
    if (peers.isEmpty) {
      return SettingsSection(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Text(l10n.meshNoPeers, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      );
    }
    peers.sort((left, right) {
      if (left.online != right.online) return left.online ? -1 : 1;
      return left.name.toLowerCase().compareTo(right.name.toLowerCase());
    });
    return Column(
      children: [
        for (final peer in peers) _peerSection(l10n, peer),
      ],
    );
  }

  void _resetWorkspaceStates() {
    _collapsedWorkspaces.clear();
    _expanded.clear();
  }

  Future<void> _createSession(MeshNode peer, MeshWorkspace workspace) async {
    final api = ref.read(meshApiProvider);
    if (api == null) {
      setState(() => _error = context.l10n.meshEngineOff);
      return;
    }
    if (!peer.online || _creatingWorkspaceKey != null) return;
    final key = '${peer.nodeId}/${workspace.workspaceId}';
    setState(() {
      _creatingWorkspaceKey = key;
      _error = null;
    });
    try {
      final created = await api.createSession(peer.nodeId, workspace.workspaceId);
      if (!mounted) return;
      final rawTitle = created.title.trim();
      final title = (rawTitle.isEmpty || rawTitle == created.sessionId)
          ? context.l10n.meshNewSession
          : rawTitle;
      setState(() {
        _creatingWorkspaceKey = null;
        _expandedPeerId = peer.nodeId;
        _collapsedWorkspaces.remove(key);
      });
      unawaited(_refresh(quiet: true));
      await Navigator.of(context).push(
        MeshSessionPage.route(
          nodeId: peer.nodeId,
          sessionId: created.sessionId,
          title: title,
          nodeName: peer.name,
          workspaceName: workspace.name,
          controllable: true,
        ),
      );
      if (mounted) unawaited(_refresh(quiet: true));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _creatingWorkspaceKey = null;
        _error = _errorText(error);
      });
    }
  }

  void _openTouchpad(MeshNode peer) {
    final controllable = [
      for (final node in _tree?.peers ?? const <MeshNode>[])
        if (node.supportsRemoteTouchpad) node,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    Navigator.of(context).push(
      MeshTouchpadPage.route(
        initialNodeId: peer.nodeId,
        peers: controllable.isEmpty ? [peer] : controllable,
      ),
    );
  }

  Widget _peerSection(L10n l10n, MeshNode peer) {
    final isExpanded = _expandedPeerId == peer.nodeId;
    final children = <Widget>[
      SettingsTile(
        icon: AppIcons.remoteHost,
        title: peer.name,
        subtitle: peer.online ? l10n.meshOnline : l10n.meshOffline,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (peer.supportsRemoteTouchpad)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: IconButton(
                  key: ValueKey('mesh_remote_touchpad_${peer.nodeId}'),
                  tooltip: l10n.meshRemoteTouchpadOpen,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                  padding: EdgeInsets.zero,
                  icon: const Icon(AppIcons.phoneControl, size: 19),
                  onPressed: () => _openTouchpad(peer),
                ),
              ),
            Icon(isExpanded ? AppIcons.collapse : AppIcons.expand, size: 18),
          ],
        ),
        chevron: false,
        onTap: () => setState(() {
          _expandedPeerId = isExpanded ? null : peer.nodeId;
          _resetWorkspaceStates();
        }),
      ),
    ];
    if (isExpanded) {
      final workspaces = [...peer.workspaces]
        ..sort((left, right) {
          final latest = right.latestAt.compareTo(left.latestAt);
          return latest != 0 ? latest : left.name.compareTo(right.name);
        });
      if (workspaces.isEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Text(l10n.meshNoSessions),
          ),
        );
      }
      for (final workspace in workspaces) {
        final key = '${peer.nodeId}/${workspace.workspaceId}';
        final workspaceCollapsed = _collapsedWorkspaces.contains(key);
        final creating = _creatingWorkspaceKey == key;
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 2),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() {
                      if (workspaceCollapsed) {
                        _collapsedWorkspaces.remove(key);
                      } else {
                        _collapsedWorkspaces.add(key);
                      }
                      _expanded.remove(key);
                    }),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: Row(
                        children: [
                          const Icon(AppIcons.folder, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              workspace.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(workspaceCollapsed ? AppIcons.expand : AppIcons.collapse, size: 16),
                        ],
                      ),
                    ),
                  ),
                ),
                if (peer.online)
                  IconButton(
                    tooltip: l10n.meshNewSession,
                    visualDensity: VisualDensity.compact,
                    icon: creating
                        ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(AppIcons.add, size: 18),
                    onPressed: _creatingWorkspaceKey != null
                        ? null
                        : () => unawaited(_createSession(peer, workspace)),
                  ),
              ],
            ),
          ),
        );
        if (workspaceCollapsed) continue;
        final sessions = [...workspace.sessions]..sort((left, right) => right.updatedAt.compareTo(left.updatedAt));
        if (sessions.isEmpty) {
          children.add(Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: Text(l10n.meshNoSessions)));
          continue;
        }
        final expanded = _expanded.contains(key);
        final shown = expanded ? sessions : sessions.take(5).toList();
        for (final session in shown) {
          children.add(_sessionTile(l10n, peer, workspace, session));
        }
        final hidden = sessions.length - shown.length;
        if (hidden > 0) {
          children.add(
            SettingsTile(
              icon: AppIcons.expand,
              title: l10n.meshShowMore(hidden),
              chevron: false,
              onTap: () => setState(() => _expanded.add(key)),
            ),
          );
        } else if (expanded && sessions.length > 5) {
          children.add(
            SettingsTile(
              icon: AppIcons.collapse,
              title: l10n.meshShowLess,
              chevron: false,
              onTap: () => setState(() => _expanded.remove(key)),
            ),
          );
        }
      }
    }
    return SettingsSection(children: children);
  }

  Widget _sessionTile(L10n l10n, MeshNode peer, MeshWorkspace workspace, MeshSession session) {
    final canChat = session.controllable && peer.online;
    final details = <String>[meshStatusLabel(l10n, session.status)];
    if (session.status == 'idle') {
      final updated = meshUpdatedLabel(context, session.updatedAt);
      if (updated.isNotEmpty) details.add(updated);
    }
    if (!canChat) details.add(l10n.meshReadOnly);
    return SettingsTile(
      icon: canChat ? AppIcons.chat : AppIcons.lock,
      title: session.title,
      subtitle: details.join(' · '),
      trailing: const Icon(AppIcons.disclosure, size: 16),
      onTap: () => Navigator.of(context).push(
        MeshSessionPage.route(
          nodeId: peer.nodeId,
          sessionId: session.sessionId,
          title: session.title,
          nodeName: peer.name,
          workspaceName: workspace.name,
          controllable: canChat,
        ),
      ),
    );
  }

  Widget _renameSection(L10n l10n) => SettingsSection(
    children: [
      SettingsTile(icon: AppIcons.edit, title: l10n.meshRename, onTap: () => unawaited(_rename())),
    ],
  );

  Future<void> _updateMemoryPrefs(Map<String, Object?> patch) async {
    if (_memoryBusy) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    setState(() {
      _memoryBusy = true;
      _error = null;
    });
    try {
      await api.updateMemoryPrefs(patch);
      await _refresh(quiet: true);
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _memoryBusy = false);
    }
  }

  Future<void> _setIncognito(bool enabled) async {
    if (_memoryBusy) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    setState(() {
      _memoryBusy = true;
      _error = null;
    });
    try {
      await api.setMemoryIncognito(enabled);
      await _refresh(quiet: true);
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _memoryBusy = false);
    }
  }

  Future<void> _syncMemoryNow() async {
    if (_memoryBusy) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    setState(() {
      _memoryBusy = true;
      _error = null;
    });
    try {
      await api.syncMemory();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.l10n.meshMemorySynced)));
      await _refresh(quiet: true);
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _memoryBusy = false);
    }
  }

  Future<void> _updateBackupPrefs(Map<String, Object?> patch) async {
    if (_memoryBusy) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    setState(() {
      _memoryBusy = true;
      _error = null;
    });
    try {
      await api.updateBackupPrefs(patch);
      await _refresh(quiet: true);
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _memoryBusy = false);
    }
  }

  Future<void> _pickBackupTarget(L10n l10n, MeshBackupStatus backup) async {
    final peers = _tree?.peers ?? const <MeshNode>[];
    final current = backup.prefs.targetNodeId ?? '';
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l10n.meshBackupTargetDialogTitle),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
              l10n.meshBackupTargetDialogHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(''),
            child: Row(
              children: [
                Icon(current.isEmpty ? AppIcons.radioOn : AppIcons.radioOff, size: 18),
                const SizedBox(width: 10),
                Expanded(child: Text(l10n.meshBackupTargetNone)),
              ],
            ),
          ),
          for (final peer in peers)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(peer.nodeId),
              child: Row(
                children: [
                  Icon(current == peer.nodeId ? AppIcons.radioOn : AppIcons.radioOff, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('${peer.name} (${peer.online ? l10n.meshOnline : l10n.meshOffline})'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null || picked == current || !mounted) return;
    await _updateBackupPrefs({'targetNodeId': picked});
  }

  Future<void> _updateDropPrefs(Map<String, Object?> patch, {bool showSaved = false}) async {
    if (_dropBusy) return;
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    setState(() {
      _dropBusy = true;
      _error = null;
    });
    try {
      final updated = await api.updatePrefs(patch);
      if (mounted) {
        setState(() => _prefs = updated);
        if (showSaved) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(context.l10n.meshDropSaved)));
        }
      }
      await _refresh(quiet: true);
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _dropBusy = false);
    }
  }

  Future<void> _editReceiveDir(L10n l10n, MeshPrefs prefs) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _ReceiveDirDialog(
        initial: prefs.receiveDir.isNotEmpty ? prefs.receiveDir : prefs.effectiveReceiveDir,
        defaultDir: prefs.defaultReceiveDir,
      ),
    );
    if (result == null || !mounted) return;
    await _updateDropPrefs({'receiveDir': result}, showSaved: true);
  }

  Widget _dropSection(L10n l10n, MeshPrefs prefs) {
    return SettingsSection(
      title: l10n.meshDropSectionTitle,
      footer: Text(l10n.meshDropSectionFooter),
      children: [
        SettingsSwitchTile(
          icon: AppIcons.autoSwitch,
          title: l10n.meshDropEnabled,
          subtitle: l10n.meshDropEnabledHint,
          value: prefs.dropEnabled,
          onChanged: _dropBusy ? null : (v) => unawaited(_updateDropPrefs({'dropEnabled': v}, showSaved: true)),
        ),
        SettingsTile(
          icon: AppIcons.folder,
          title: l10n.meshDropReceiveDir,
          subtitle: prefs.effectiveReceiveDir,
          trailing: const Icon(AppIcons.disclosure, size: 16),
          onTap: _dropBusy ? null : () => unawaited(_editReceiveDir(l10n, prefs)),
        ),
      ],
    );
  }

  Widget _memorySection(L10n l10n, MeshMemoryStatus memory) {
    final prefs = memory.prefs;
    return SettingsSection(
      title: l10n.meshMemorySectionTitle,
      footer: Text(l10n.meshMemorySectionFooter),
      children: [
        SettingsSwitchTile(
          icon: AppIcons.verified,
          title: l10n.meshMemoryEnabled,
          subtitle: l10n.meshMemoryEnabledHint,
          value: prefs.enabled,
          onChanged: _memoryBusy ? null : (v) => unawaited(_updateMemoryPrefs({'enabled': v})),
        ),
        SettingsSwitchTile(
          icon: AppIcons.cloud,
          title: l10n.meshMemoryMailbox,
          subtitle: l10n.meshMemoryMailboxHint,
          value: prefs.offlineMailboxEnabled,
          onChanged: _memoryBusy ? null : (v) => unawaited(_updateMemoryPrefs({'offlineMailboxEnabled': v})),
        ),
        SettingsSwitchTile(
          icon: AppIcons.hideSecret,
          title: l10n.meshMemoryIncognito,
          subtitle: l10n.meshMemoryIncognitoHint,
          value: prefs.incognito,
          onChanged: _memoryBusy ? null : (v) => unawaited(_setIncognito(v)),
        ),
        SettingsTile(
          icon: AppIcons.document,
          title: l10n.meshMemoryOpenBook,
          subtitle: l10n.meshMemoryBookSummary(memory.episodeCount, memory.factCount),
          trailing: const Icon(AppIcons.disclosure, size: 16),
          onTap: () async {
            await Navigator.of(context).push(MeshMemoryPage.route());
            if (mounted) unawaited(_refresh(quiet: true));
          },
        ),
        SettingsTile(
          icon: AppIcons.autoSwitch,
          title: l10n.meshMemorySyncNow,
          subtitle: l10n.meshMemorySyncHint,
          chevron: false,
          onTap: _memoryBusy ? null : () => unawaited(_syncMemoryNow()),
        ),
      ],
    );
  }

  Widget _backupSection(L10n l10n, MeshBackupStatus backup) {
    final targetId = backup.prefs.targetNodeId ?? '';
    final targetLabel = targetId.isEmpty
        ? l10n.meshBackupTargetNone
        : (backup.targetNodeName?.isNotEmpty == true ? backup.targetNodeName! : targetId);
    final maxMb = (backup.prefs.maxFileBytes / (1024 * 1024)).round().clamp(1, 10000);
    final usedMb = (backup.localUsedBytes / (1024 * 1024)).round();
    return SettingsSection(
      title: l10n.meshBackupSectionTitle,
      footer: Text(l10n.meshBackupSectionFooter),
      children: [
        SettingsSwitchTile(
          icon: AppIcons.folder,
          title: l10n.meshBackupEnabled,
          subtitle: l10n.meshBackupEnabledHint,
          value: backup.prefs.enabled,
          onChanged: _memoryBusy ? null : (v) => unawaited(_updateBackupPrefs({'enabled': v})),
        ),
        SettingsTile(
          icon: AppIcons.remoteHost,
          title: l10n.meshBackupTarget,
          subtitle: l10n.meshBackupTargetHint(targetLabel),
          trailing: const Icon(AppIcons.disclosure, size: 16),
          onTap: _memoryBusy ? null : () => unawaited(_pickBackupTarget(l10n, backup)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Text(
            l10n.meshBackupUsage(maxMb, backup.localFileCount, usedMb),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  Widget _auditSection(L10n l10n) => SettingsSection(
    children: [
      SettingsTile(
        icon: AppIcons.history,
        title: l10n.meshAuditOpen,
        subtitle: l10n.meshAuditSubtitle,
        trailing: const Icon(AppIcons.disclosure, size: 16),
        onTap: () => Navigator.of(context).push(MeshAuditPage.route()),
      ),
    ],
  );

  Widget _leaveSection(L10n l10n) => SettingsSection(
    children: [
      SettingsTile(
        icon: AppIcons.logout,
        title: l10n.meshLeave,
        danger: true,
        onTap: () => unawaited(_unpair()),
      ),
    ],
  );
}

class _ReceiveDirDialog extends StatefulWidget {
  const _ReceiveDirDialog({required this.initial, required this.defaultDir});

  final String initial;
  final String defaultDir;

  @override
  State<_ReceiveDirDialog> createState() => _ReceiveDirDialogState();
}

class _ReceiveDirDialogState extends State<_ReceiveDirDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickFolder() async {
    try {
      final path = await FilePicker.getDirectoryPath(
        initialDirectory: _controller.text.trim().isNotEmpty ? _controller.text.trim() : null,
      );
      if (path != null && path.trim().isNotEmpty && mounted) {
        setState(() => _controller.text = path.trim());
      }
    } catch (_) {
      // Ignore cancelled or unsupported folder pickers; user can still type the path.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.meshDropReceiveDirDialogTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            maxLines: 2,
            minLines: 1,
            decoration: InputDecoration(
              labelText: l10n.meshDropReceiveDir,
              hintText: l10n.meshDropReceiveDirHint,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _pickFolder,
              icon: const Icon(AppIcons.folder, size: 18),
              label: Text(l10n.meshDropPickFolder),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(''),
          child: Text(l10n.meshDropResetDefault),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.commonCancel)),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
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
      title: Text(l10n.meshRename),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        decoration: InputDecoration(labelText: l10n.meshRenameHint, border: const OutlineInputBorder()),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.commonCancel)),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}
