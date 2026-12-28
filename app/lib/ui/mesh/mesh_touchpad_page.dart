import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../feel/feel.dart';
import '../../l10n/l10n.dart';
import '../../speech/voice_cloud.dart';
import '../../state/account_state.dart';
import '../../state/android_features.dart' show operatingSystemProvider;
import '../../state/connection_state.dart';
import '../../state/hosts_state.dart';
import '../../state/mesh_state.dart';
import '../../state/voice_model_state.dart';
import '../../state/voice_settings.dart';
import '../../state/voice_state.dart';
import '../chat/voice/voice_controller.dart';
import '../chat/voice/voice_widgets.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

/// Full-screen remote touchpad & direct voice/text controller for online
/// Windows and macOS Mesh peers. Uses the existing `dsh-mesh` encrypted tunnel
/// (LAN/P2P when direct, automatic Server Relay otherwise).
class MeshTouchpadPage extends ConsumerStatefulWidget {
  const MeshTouchpadPage({
    super.key,
    required this.initialNodeId,
    required this.initialPeers,
  });

  final String initialNodeId;
  final List<MeshNode> initialPeers;

  static Route<void> route({
    required String initialNodeId,
    required List<MeshNode> peers,
  }) => MaterialPageRoute<void>(
    builder: (_) => MeshTouchpadPage(
      initialNodeId: initialNodeId,
      initialPeers: peers,
    ),
  );

  @override
  ConsumerState<MeshTouchpadPage> createState() => _MeshTouchpadPageState();
}

enum _VoiceTarget { cursor, orb }

/// Calibrated direct waveforms for the remote touchpad so Android 12 linear motors
/// (e.g. OnePlus 7 Pro) produce genuinely distinct shallow taps vs deep long presses.
enum _PadFeel {
  tap([10], [65], Haptic.tap),
  doubleTap([9, 46, 10], [60, 0, 90], Haptic.toolDone),
  rightClick([15], [150], Haptic.on),
  grab([14, 34], [140, 255], Haptic.press),
  release([12], [95], Haptic.off),
  btnLeftDown([12], [125], Haptic.tap),
  btnRightDown([16], [175], Haptic.on),
  btnUp([8], [55], Haptic.off),
  gesture([14, 48, 28], [110, 0, 245], Haptic.success),
  key([8], [75], Haptic.tick),
  enter([10, 34, 12], [155, 0, 95], Haptic.send),
  keyRepeat([6], [48], Haptic.streamCode),
  orbTap([14], [155], Haptic.on),
  orbDrag([12, 26], [130, 240], Haptic.press),
  orbSnap([8], [70], Haptic.tick),
  micOn([10, 42, 18], [90, 0, 215], Haptic.micOn),
  micOff([16, 42, 10], [195, 0, 85], Haptic.micOff),
  cancelZone([16], [135], Haptic.off),
  cancelExit([8], [75], Haptic.tick),
  stopped([22, 36, 12], [175, 0, 85], Haptic.stopped),
  send([10, 30, 16], [110, 0, 215], Haptic.send),
  switchDevice([10], [95], Haptic.tap);

  const _PadFeel(this.timings, this.amplitudes, this.fallback);
  final List<int> timings;
  final List<int> amplitudes;
  final Haptic fallback;
}

void _padHaptic(_PadFeel feel) =>
    Feel.pulse(feel.timings, feel.amplitudes, fallback: feel.fallback);

class _MeshTouchpadPageState extends ConsumerState<MeshTouchpadPage>
    with WidgetsBindingObserver {
  static const _prefPointerSpeed = 'mesh_touchpad_pointer_speed';
  static const _prefScrollSpeed = 'mesh_touchpad_scroll_speed';
  static const _prefNaturalScroll = 'mesh_touchpad_natural_scroll';
  static const _prefTapToClick = 'mesh_touchpad_tap_to_click';
  static const _prefOrbOnRight = 'mesh_touchpad_orb_on_right';
  static const _prefOrbYFrac = 'mesh_touchpad_orb_y_frac';

  static const _peerPollInterval = Duration(seconds: 8);
  static const _moveMinInterval = Duration(milliseconds: 20);
  static const _tapMaxDuration = Duration(milliseconds: 220);
  static const _tapMaxTravel = 9.0;
  static const _twoFingerTapMaxTravel = 16.0;
  static const _doubleClickWindow = Duration(milliseconds: 320);
  static const _longPressDragDelay = Duration(milliseconds: 350);
  static const _longPressMaxTravel = 10.0;
  static const _threeFingerSwipeThreshold = 52.0;
  static const _orbSize = 48.0;
  static const _orbEdgeMargin = 12.0;
  static const _orbHoldDelay = Duration(milliseconds: 280);
  static const _cancelSlideOffset = 60.0;

  late List<MeshNode> _peers;
  late String _activeNodeId;
  MeshApi? _api;
  String _transport = '';
  String? _warning;
  String? _toastText;
  Timer? _toastTimer;
  Timer? _peerPollTimer;
  Timer? _moveThrottleTimer;
  Timer? _backspaceRepeatTimer;
  Timer? _longPressDragTimer;
  Timer? _orbHoldTimer;

  // Touchpad preferences (persisted in SharedPreferences).
  double _pointerSpeed = 1.4;
  double _scrollSpeed = 1.0;
  bool _naturalScroll = true;
  bool _tapToClick = true;
  bool _orbOnRight = true;
  double _orbYFrac = 0.52;

  // Coalesced in-flight dispatcher state (never queues unbounded requests).
  double _pendingDx = 0;
  double _pendingDy = 0;
  double _pendingScrollX = 0;
  double _pendingScrollY = 0;
  bool _moveInFlight = false;
  DateTime _lastMoveSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _generation = 0;

  // Touchpad pointer state machine.
  final Map<int, Offset> _pointers = {};
  final Map<int, Offset> _pointerDownAt = {};
  int _maxPointersInGesture = 0;
  DateTime? _gestureStart;
  double _maxTravelInGesture = 0;
  bool _gestureMoved = false;
  bool _dragLocked = false;
  bool _longPressDragActive = false;
  DateTime? _lastSingleTapUp;
  Offset? _threeFingerStartCentroid;
  bool _threeFingerFired = false;
  bool _padHintDismissed = false;
  Offset? _touchGlowPos;

  // Mini floating ball inside touchpad area (drag left/right, tap=pin PC orb, hold=dictate to PC orb).
  int? _orbPointer;
  Offset? _orbDownGlobal;
  Offset? _orbDragPos;
  bool _orbDragging = false;
  bool _orbVoiceActive = false;
  Size _padSize = Size.zero;

  // Hardware-style button hold state.
  bool _leftBtnDown = false;
  bool _rightBtnDown = false;
  int? _leftBtnPointer;
  int? _rightBtnPointer;

  // Bottom bar: keyboard text input (default) vs WeChat-style direct voice.
  bool _keyboardMode = true;
  final _textController = TextEditingController();
  final _textFocusNode = FocusNode();
  final _voiceSink = TextEditingController();
  late final VoiceInputController _voice;
  _VoiceTarget _voiceTarget = _VoiceTarget.cursor;
  bool _holdingVoice = false;
  bool _voiceCancelling = false;
  DateTime? _voiceHoldStartedAt;
  bool _sendingText = false;

  MeshNode? get _activeNode {
    for (final p in _peers) {
      if (p.nodeId == _activeNodeId) return p;
    }
    return _peers.isNotEmpty ? _peers.first : null;
  }

  bool get _isMac => _activeNode?.platform == 'darwin';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _api = ref.read(meshApiProvider);
    _peers = widget.initialPeers.where((p) => p.supportsRemoteTouchpad).toList();
    _activeNodeId = widget.initialNodeId;
    if (_peers.every((p) => p.nodeId != _activeNodeId) && _peers.isNotEmpty) {
      _activeNodeId = _peers.first.nodeId;
    }

    // Hidden voice controller: recognized text is injected straight onto the
    // remote computer cursor and NEVER displayed in a phone text box.
    _voice = VoiceInputController(
      input: _voiceSink,
      bridge: ref.read(voiceBridgeProvider),
      mode: () async {
        final mode = await ref.read(voiceSettingsProvider.notifier).ready();
        return mounted && ref.read(harmonyLocalVoiceProvider)
            ? voiceModeOnHarmonyLocal(mode)
            : mode;
      },
      harmony: () => ref.read(operatingSystemProvider) == 'ohos',
      cloud: (mode) => ref.read(voiceCloudProvider)(mode),
      cloudLikely: () => ref.read(voiceCloudLikelyProvider)(),
      signedIn: () => ref.read(accountProvider).signedIn,
      modelReady: () =>
          mounted &&
          (ref.read(activeConnectionProvider).value?.isLocal ?? false) &&
          ref.read(voiceModelProvider).status == VoiceModelStatus.ready,
      client: () =>
          mounted ? ref.read(activeConnectionProvider).value?.client : null,
      inputOwner: () => mounted ? ref.read(activeHostProvider) : null,
      onRecognized: _handleVoiceRecognized,
    );
    _voice.onMessage = (msg) {
      if (!mounted) return;
      _showToast(msg.text);
    };
    _voice.addListener(_onVoiceChanged);

    unawaited(_loadPrefs());
    unawaited(_probeActiveStatus());
    unawaited(_refreshPeers());
    _peerPollTimer = Timer.periodic(_peerPollInterval, (_) {
      if (mounted) unawaited(_refreshPeers());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _longPressDragTimer?.cancel();
      _longPressDragTimer = null;
      _orbHoldTimer?.cancel();
      _orbHoldTimer = null;
      _releaseAllOnNode(_activeNodeId);
      if (_voice.active) unawaited(_voice.cancel());
      setState(() {
        _leftBtnDown = false;
        _rightBtnDown = false;
        _dragLocked = false;
        _longPressDragActive = false;
        _orbPointer = null;
        _orbDragging = false;
        _orbDragPos = null;
        _orbVoiceActive = false;
        _holdingVoice = false;
        _voiceCancelling = false;
        _touchGlowPos = null;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _peerPollTimer?.cancel();
    _moveThrottleTimer?.cancel();
    _toastTimer?.cancel();
    _backspaceRepeatTimer?.cancel();
    _longPressDragTimer?.cancel();
    _orbHoldTimer?.cancel();
    _releaseAllOnNode(_activeNodeId, fromDispose: true);
    _voice.removeListener(_onVoiceChanged);
    _voice.dispose();
    _voiceSink.dispose();
    _textController.dispose();
    _textFocusNode.dispose();
    super.dispose();
  }

  void _onVoiceChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _handleVoiceRecognized() {
    final text = _voiceSink.text.trim();
    _voiceSink.clear();
    if (text.isEmpty || !mounted) return;
    final target = _voiceTarget;
    _voiceTarget = _VoiceTarget.cursor;
    if (target == _VoiceTarget.orb) {
      unawaited(_sendOrbDraft(text));
    } else {
      unawaited(_sendText(text));
    }
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _pointerSpeed = (prefs.getDouble(_prefPointerSpeed) ?? 1.4).clamp(0.5, 3.0);
        _scrollSpeed = (prefs.getDouble(_prefScrollSpeed) ?? 1.0).clamp(0.5, 2.5);
        _naturalScroll = prefs.getBool(_prefNaturalScroll) ?? true;
        _tapToClick = prefs.getBool(_prefTapToClick) ?? true;
        _orbOnRight = prefs.getBool(_prefOrbOnRight) ?? true;
        _orbYFrac = (prefs.getDouble(_prefOrbYFrac) ?? 0.52).clamp(0.14, 0.86);
      });
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_prefPointerSpeed, _pointerSpeed);
      await prefs.setDouble(_prefScrollSpeed, _scrollSpeed);
      await prefs.setBool(_prefNaturalScroll, _naturalScroll);
      await prefs.setBool(_prefTapToClick, _tapToClick);
      await prefs.setBool(_prefOrbOnRight, _orbOnRight);
      await prefs.setDouble(_prefOrbYFrac, _orbYFrac);
    } catch (_) {}
  }

  Future<void> _refreshPeers() async {
    final api = ref.read(meshApiProvider);
    if (api == null) return;
    try {
      final tree = await api.tree();
      if (!mounted) return;
      final onlineDesktops = tree.peers
          .where((p) => p.supportsRemoteTouchpad)
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      setState(() {
        _peers = onlineDesktops;
        if (_peers.isNotEmpty && _peers.every((p) => p.nodeId != _activeNodeId)) {
          _warning = context.l10n.meshRemoteDeviceOffline;
        } else if (_warning == context.l10n.meshRemoteDeviceOffline) {
          _warning = null;
        }
      });
    } catch (_) {
      // Quiet background poll failure.
    }
  }

  Future<void> _probeActiveStatus() async {
    final api = ref.read(meshApiProvider);
    final nodeId = _activeNodeId;
    final gen = _generation;
    if (api == null || nodeId.isEmpty) return;
    try {
      final status = await api.remoteInputStatus(nodeId);
      if (!mounted || gen != _generation || nodeId != _activeNodeId) return;
      setState(() {
        if (status.transport.isNotEmpty) _transport = status.transport;
        _warning = _warningForStatus(status);
      });
    } catch (error) {
      if (!mounted || gen != _generation || nodeId != _activeNodeId) return;
      setState(() {
        _warning = _warningForError(error);
      });
    }
  }

  String? _warningForStatus(MeshRemoteInputStatus status) {
    final l10n = context.l10n;
    if (!status.supported) {
      return l10n.meshRemoteUpgradeRequired;
    }
    if (!status.accessibilityGranted && status.platform == 'darwin') {
      return l10n.meshRemoteAccessibilityMissing;
    }
    return null;
  }

  String? _warningForError(Object error) {
    final l10n = context.l10n;
    if (error is MeshApiException) {
      switch (error.code) {
        case 'permission_denied':
          return l10n.meshRemoteAccessibilityMissing;
        case 'unsupported':
        case 'capability_not_supported':
        case 'method_not_found':
          return l10n.meshRemoteUpgradeRequired;
        case 'peer_offline':
        case 'offline':
          return l10n.meshRemoteDeviceOffline;
        default:
          return error.message.isNotEmpty ? error.message : l10n.meshRequestFailed;
      }
    }
    return null;
  }

  void _switchDevice(MeshNode target) {
    if (target.nodeId == _activeNodeId) return;
    _padHaptic(_PadFeel.switchDevice);
    _releaseAllOnNode(_activeNodeId);
    _pendingDx = 0;
    _pendingDy = 0;
    _pendingScrollX = 0;
    _pendingScrollY = 0;
    _moveThrottleTimer?.cancel();
    _moveThrottleTimer = null;
    _moveInFlight = false;
    _generation += 1;
    setState(() {
      _activeNodeId = target.nodeId;
      _transport = '';
      _warning = null;
      _leftBtnDown = false;
      _rightBtnDown = false;
      _dragLocked = false;
      _touchGlowPos = null;
    });
    unawaited(_probeActiveStatus());
  }

  void _releaseAllOnNode(String nodeId, {bool fromDispose = false}) {
    final api = fromDispose ? _api : (ref.read(meshApiProvider) ?? _api);
    if (api == null || nodeId.isEmpty) return;
    _api = api;
    unawaited(
      api
          .sendRemoteInput(nodeId, const [
            {'type': 'releaseAll'},
          ])
          .then<void>((_) {}, onError: (_) {}),
    );
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toastText = message);
    _toastTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _toastText = null);
    });
  }

  // ── Coalesced low-latency input dispatch ───────────────────────────────────

  void _queueMove(double dx, double dy) {
    _pendingDx += dx;
    _pendingDy += dy;
    _scheduleMotionFlush();
  }

  void _queueScroll(double dx, double dy) {
    _pendingScrollX += dx;
    _pendingScrollY += dy;
    _scheduleMotionFlush();
  }

  void _scheduleMotionFlush() {
    if (_moveInFlight) return;
    final elapsed = DateTime.now().difference(_lastMoveSentAt);
    if (elapsed >= _moveMinInterval) {
      unawaited(_flushPendingMotion());
    } else {
      _moveThrottleTimer ??= Timer(_moveMinInterval - elapsed, () {
        _moveThrottleTimer = null;
        if (mounted) unawaited(_flushPendingMotion());
      });
    }
  }

  List<Map<String, Object?>> _drainMotionEvents() {
    final events = <Map<String, Object?>>[];
    if (_pendingDx.abs() >= 0.25 || _pendingDy.abs() >= 0.25) {
      events.add({
        'type': 'move',
        'dx': _pendingDx.clamp(-4000.0, 4000.0),
        'dy': _pendingDy.clamp(-4000.0, 4000.0),
      });
      _pendingDx = 0;
      _pendingDy = 0;
    }
    if (_pendingScrollX.abs() >= 0.5 || _pendingScrollY.abs() >= 0.5) {
      events.add({
        'type': 'scroll',
        'dx': _pendingScrollX.clamp(-2000.0, 2000.0),
        'dy': _pendingScrollY.clamp(-2000.0, 2000.0),
      });
      _pendingScrollX = 0;
      _pendingScrollY = 0;
    }
    return events;
  }

  Future<void> _flushPendingMotion() async {
    if (_moveInFlight) return;
    final api = ref.read(meshApiProvider);
    final nodeId = _activeNodeId;
    final gen = _generation;
    if (api == null || nodeId.isEmpty) return;

    final events = _drainMotionEvents();
    if (events.isEmpty) return;

    _moveInFlight = true;
    _lastMoveSentAt = DateTime.now();
    try {
      final result = await api.sendRemoteInput(nodeId, events);
      if (!mounted || gen != _generation) return;
      _applySendResult(result);
    } catch (error) {
      if (!mounted || gen != _generation) return;
      final warning = _warningForError(error);
      if (warning != null && warning != _warning) {
        setState(() => _warning = warning);
      }
    } finally {
      _moveInFlight = false;
      if (mounted &&
          gen == _generation &&
          (_pendingDx.abs() >= 0.25 ||
              _pendingDy.abs() >= 0.25 ||
              _pendingScrollX.abs() >= 0.5 ||
              _pendingScrollY.abs() >= 0.5)) {
        _scheduleMotionFlush();
      }
    }
  }

  Future<void> _sendImmediate(List<Map<String, Object?>> discrete) async {
    final api = ref.read(meshApiProvider);
    final nodeId = _activeNodeId;
    final gen = _generation;
    if (api == null || nodeId.isEmpty) return;

    // Bundle any pending move delta ahead of the discrete action so clicks and
    // keystrokes always land at the exact latest cursor position.
    final events = <Map<String, Object?>>[..._drainMotionEvents(), ...discrete];
    try {
      final result = await api.sendRemoteInput(nodeId, events);
      if (!mounted || gen != _generation) return;
      _applySendResult(result);
    } catch (error) {
      if (!mounted || gen != _generation) return;
      final warning = _warningForError(error);
      if (warning != null) setState(() => _warning = warning);
    }
  }

  void _applySendResult(Map<String, Object?> result) {
    final nextTransport = result['transport'];
    final warning = result['warning'];
    String? nextWarning = _warning;
    if (warning == 'elevated_window') {
      nextWarning = context.l10n.meshRemoteElevatedWindow;
    } else if (_warning == context.l10n.meshRemoteElevatedWindow) {
      nextWarning = null;
    }
    if ((nextTransport is String &&
            nextTransport.isNotEmpty &&
            nextTransport != _transport) ||
        nextWarning != _warning) {
      setState(() {
        if (nextTransport is String && nextTransport.isNotEmpty) {
          _transport = nextTransport;
        }
        _warning = nextWarning;
      });
    }
  }

  Future<void> _sendOrbPin() async {
    _padHaptic(_PadFeel.orbTap);
    final api = ref.read(meshApiProvider) ?? _api;
    final nodeId = _activeNodeId;
    final gen = _generation;
    if (api == null || nodeId.isEmpty) return;
    try {
      final result = await api.sendRemoteInput(nodeId, const [
        {'type': 'orb', 'action': 'pin'},
      ]);
      if (!mounted || gen != _generation) return;
      _applySendResult(result);
      if (result['warning'] == 'orb_unavailable') {
        _showToast(context.l10n.meshRemoteOrbUnavailable);
      } else {
        _showToast(context.l10n.meshRemoteOrbOpened);
      }
    } catch (error) {
      if (!mounted || gen != _generation) return;
      final warning = _warningForError(error);
      if (warning != null) setState(() => _warning = warning);
    }
  }

  Future<void> _sendOrbDraft(String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    final api = ref.read(meshApiProvider) ?? _api;
    final nodeId = _activeNodeId;
    final gen = _generation;
    if (api == null || nodeId.isEmpty) return;
    try {
      final result = await api.sendRemoteInput(nodeId, [
        {'type': 'orb', 'action': 'draft', 'text': text},
      ]);
      if (!mounted || gen != _generation) return;
      _applySendResult(result);
      if (result['warning'] == 'orb_unavailable') {
        _showToast(context.l10n.meshRemoteOrbUnavailable);
      } else {
        final preview = text.length > 18 ? '${text.substring(0, 18)}…' : text;
        _showToast(context.l10n.meshRemoteOrbDraftSent(preview));
        _padHaptic(_PadFeel.send);
      }
    } catch (error) {
      if (!mounted || gen != _generation) return;
      final warning = _warningForError(error);
      if (warning != null) setState(() => _warning = warning);
    }
  }

  Future<void> _sendKey(List<String> keys) async {
    if (keys.length == 1 && keys.first == 'enter') {
      _padHaptic(_PadFeel.enter);
    } else {
      _padHaptic(_PadFeel.key);
    }
    await _sendImmediate([
      {'type': 'key', 'keys': keys},
    ]);
  }

  Future<void> _sendText(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _sendingText) return;
    setState(() => _sendingText = true);
    try {
      await _sendImmediate([
        {'type': 'text', 'text': text, 'submit': false},
      ]);
      if (!mounted) return;
      final preview = text.length > 20 ? '${text.substring(0, 20)}…' : text;
      _showToast(context.l10n.meshRemoteSentText(preview));
      _padHaptic(_PadFeel.send);
    } finally {
      if (mounted) setState(() => _sendingText = false);
    }
  }

  // ── Touchpad raw pointer state machine ─────────────────────────────────────

  Offset _centroid(Iterable<Offset> points) {
    var sx = 0.0;
    var sy = 0.0;
    var n = 0;
    for (final p in points) {
      sx += p.dx;
      sy += p.dy;
      n += 1;
    }
    return n == 0 ? Offset.zero : Offset(sx / n, sy / n);
  }

  void _triggerThreeFingerSwipe(double dx, double dy) {
    final l10n = context.l10n;
    final horizontal = dx.abs() >= dy.abs();
    late final List<String> keys;
    late final String label;
    if (_isMac) {
      if (horizontal) {
        if (dx < 0) {
          keys = const ['ctrl', 'right'];
          label = l10n.meshRemoteGestureSpaceRight;
        } else {
          keys = const ['ctrl', 'left'];
          label = l10n.meshRemoteGestureSpaceLeft;
        }
      } else {
        if (dy < 0) {
          keys = const ['ctrl', 'up'];
          label = l10n.meshRemoteGestureMissionControl;
        } else {
          keys = const ['ctrl', 'down'];
          label = l10n.meshRemoteGestureAppExpose;
        }
      }
    } else {
      if (horizontal) {
        if (dx < 0) {
          keys = const ['alt', 'shift', 'tab'];
          label = l10n.meshRemoteGesturePrevWindow;
        } else {
          keys = const ['alt', 'tab'];
          label = l10n.meshRemoteGestureNextWindow;
        }
      } else {
        if (dy < 0) {
          keys = const ['win', 'tab'];
          label = l10n.meshRemoteGestureTaskView;
        } else {
          keys = const ['win', 'd'];
          label = l10n.meshRemoteGestureShowDesktop;
        }
      }
    }
    _padHaptic(_PadFeel.gesture);
    _showToast(label);
    unawaited(_sendImmediate([
      {'type': 'key', 'keys': keys},
    ]));
  }

  void _onPadPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    _pointerDownAt[event.pointer] = event.localPosition;
    if (_pointers.length == 1) {
      _maxPointersInGesture = 1;
      _gestureStart = DateTime.now();
      _maxTravelInGesture = 0;
      _gestureMoved = false;
      _threeFingerStartCentroid = null;
      _threeFingerFired = false;
      _longPressDragTimer?.cancel();
      // Single-finger long-press drag (hold still ~350ms -> left button down).
      // Keeping double-tap separate ensures quick double-taps always fire count=2.
      final pointerId = event.pointer;
      _longPressDragTimer = Timer(_longPressDragDelay, () {
        _longPressDragTimer = null;
        if (!mounted ||
            _pointers.length != 1 ||
            !_pointers.containsKey(pointerId) ||
            _maxPointersInGesture != 1 ||
            _maxTravelInGesture >= _longPressMaxTravel ||
            _dragLocked) {
          return;
        }
        _dragLocked = true;
        _longPressDragActive = true;
        _lastSingleTapUp = null;
        _padHaptic(_PadFeel.grab);
        unawaited(_sendImmediate(const [
          {'type': 'mouseDown', 'button': 'left'},
        ]));
        setState(() {});
      });
      setState(() {
        _touchGlowPos = event.localPosition;
        if (!_padHintDismissed) _padHintDismissed = true;
      });
    } else if (_pointers.length > _maxPointersInGesture) {
      _maxPointersInGesture = _pointers.length;
      _longPressDragTimer?.cancel();
      _longPressDragTimer = null;
      if (_dragLocked) {
        _dragLocked = false;
        _longPressDragActive = false;
        _padHaptic(_PadFeel.release);
        unawaited(_sendImmediate(const [
          {'type': 'mouseUp', 'button': 'left'},
        ]));
      }
      if (_pointers.length == 3) {
        _threeFingerStartCentroid = _centroid(_pointers.values);
        _threeFingerFired = false;
      }
    }
  }

  void _onPadPointerMove(PointerMoveEvent event) {
    final prev = _pointers[event.pointer];
    _pointers[event.pointer] = event.localPosition;
    if (prev == null) return;

    final start = _pointerDownAt[event.pointer];
    if (start != null) {
      final travel = (event.localPosition - start).distance;
      if (travel > _maxTravelInGesture) _maxTravelInGesture = travel;
      if (travel > 4.0) _gestureMoved = true;
      if (travel >= _longPressMaxTravel && _longPressDragTimer != null) {
        _longPressDragTimer?.cancel();
        _longPressDragTimer = null;
      }
    }

    if (_pointers.length == 1 && _maxPointersInGesture == 1) {
      final delta = event.localPosition - prev;
      final speed = delta.distance;
      final accel = 1.0 + math.min(speed / 28.0, 1.8);
      final gain = _pointerSpeed * accel;
      _queueMove(delta.dx * gain, delta.dy * gain);
      setState(() => _touchGlowPos = event.localPosition);
    } else if (_pointers.length == 2 && _maxPointersInGesture == 2) {
      final delta = (event.localPosition - prev) * 0.5;
      final sign = _naturalScroll ? 1.0 : -1.0;
      final factor = _scrollSpeed * 2.4 * sign;
      _queueScroll(delta.dx * factor, delta.dy * factor);
    } else if (_pointers.length == 3 &&
        !_threeFingerFired &&
        _threeFingerStartCentroid != null) {
      final current = _centroid(_pointers.values);
      final diff = current - _threeFingerStartCentroid!;
      if (diff.dx.abs() >= _threeFingerSwipeThreshold ||
          diff.dy.abs() >= _threeFingerSwipeThreshold) {
        _threeFingerFired = true;
        _triggerThreeFingerSwipe(diff.dx, diff.dy);
      }
    }
  }

  void _onPadPointerUp(PointerUpEvent event) {
    _pointers.remove(event.pointer);
    _pointerDownAt.remove(event.pointer);
    if (_pointers.isNotEmpty) return;

    _longPressDragTimer?.cancel();
    _longPressDragTimer = null;
    final elapsed = _gestureStart == null
        ? const Duration(seconds: 1)
        : DateTime.now().difference(_gestureStart!);
    final wasDrag = _dragLocked;
    _dragLocked = false;
    _longPressDragActive = false;
    if (wasDrag) {
      _padHaptic(_PadFeel.release);
      unawaited(_sendImmediate(const [
        {'type': 'mouseUp', 'button': 'left'},
      ]));
    } else if (_tapToClick && elapsed <= _tapMaxDuration) {
      if (_maxPointersInGesture == 1 && _maxTravelInGesture <= _tapMaxTravel) {
        final now = DateTime.now();
        final prevTap = _lastSingleTapUp;
        final isDouble = prevTap != null && now.difference(prevTap) <= _doubleClickWindow;
        _lastSingleTapUp = isDouble ? null : now;
        if (isDouble) {
          _padHaptic(_PadFeel.doubleTap);
        } else {
          _padHaptic(_PadFeel.tap);
        }
        unawaited(_sendImmediate([
          {'type': 'click', 'button': 'left', 'count': isDouble ? 2 : 1},
        ]));
      } else if (_maxPointersInGesture == 2 &&
          _maxTravelInGesture <= _twoFingerTapMaxTravel &&
          !_gestureMoved) {
        _padHaptic(_PadFeel.rightClick);
        unawaited(_sendImmediate(const [
          {'type': 'click', 'button': 'right', 'count': 1},
        ]));
      }
    }

    _maxPointersInGesture = 0;
    _gestureStart = null;
    _maxTravelInGesture = 0;
    _gestureMoved = false;
    _threeFingerStartCentroid = null;
    _threeFingerFired = false;
    setState(() => _touchGlowPos = null);
  }

  void _onPadPointerCancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer);
    _pointerDownAt.remove(event.pointer);
    if (_pointers.isEmpty) {
      _longPressDragTimer?.cancel();
      _longPressDragTimer = null;
      if (_dragLocked) {
        _dragLocked = false;
        _longPressDragActive = false;
        unawaited(_sendImmediate(const [
          {'type': 'mouseUp', 'button': 'left'},
        ]));
      }
      _maxPointersInGesture = 0;
      _gestureStart = null;
      _threeFingerStartCentroid = null;
      _threeFingerFired = false;
      setState(() => _touchGlowPos = null);
    }
  }

  // ── Mini Floating Ball gestures (tap=pin PC orb, hold=voice to PC orb, drag=snap L/R) ──

  void _onOrbPointerDown(PointerDownEvent event) {
    if (_orbPointer != null) return;
    _orbPointer = event.pointer;
    _orbDownGlobal = event.position;
    _orbDragging = false;
    _orbVoiceActive = false;
    _orbHoldTimer?.cancel();
    _orbHoldTimer = Timer(_orbHoldDelay, () {
      _orbHoldTimer = null;
      if (!mounted || _orbPointer != event.pointer || _orbDragging) return;
      _orbVoiceActive = true;
      _voiceTarget = _VoiceTarget.orb;
      _voiceSink.clear();
      setState(() {
        _holdingVoice = true;
        _voiceCancelling = false;
      });
      _padHaptic(_PadFeel.micOn);
      unawaited(_voice.start());
    });
  }

  void _onOrbPointerMove(PointerMoveEvent event) {
    if (_orbPointer != event.pointer || _orbDownGlobal == null) return;
    final offset = event.position - _orbDownGlobal!;
    if (_orbVoiceActive) {
      final shouldCancel = offset.dy < -_cancelSlideOffset;
      if (shouldCancel != _voiceCancelling) {
        _padHaptic(shouldCancel ? _PadFeel.cancelZone : _PadFeel.cancelExit);
        setState(() => _voiceCancelling = shouldCancel);
      }
      return;
    }
    if (!_orbDragging && offset.distance > 10.0) {
      _orbHoldTimer?.cancel();
      _orbHoldTimer = null;
      _orbDragging = true;
      _padHaptic(_PadFeel.orbDrag);
    }
    if (_orbDragging && _padSize.width > 0 && _padSize.height > 0) {
      final baseLeft = _orbOnRight
          ? _padSize.width - _orbSize - _orbEdgeMargin
          : _orbEdgeMargin;
      final baseTop = (_orbYFrac * _padSize.height - _orbSize / 2)
          .clamp(12.0, math.max(12.0, _padSize.height - _orbSize - 12.0));
      setState(() {
        _orbDragPos = Offset(
          (baseLeft + offset.dx).clamp(4.0, math.max(4.0, _padSize.width - _orbSize - 4.0)),
          (baseTop + offset.dy).clamp(8.0, math.max(8.0, _padSize.height - _orbSize - 8.0)),
        );
      });
    }
  }

  void _onOrbPointerUp(PointerEvent event) {
    if (_orbPointer != event.pointer) return;
    _orbHoldTimer?.cancel();
    _orbHoldTimer = null;
    final wasVoice = _orbVoiceActive;
    final wasDrag = _orbDragging;
    final cancelled = _voiceCancelling;
    final finalDragPos = _orbDragPos;

    _orbPointer = null;
    _orbDownGlobal = null;
    _orbVoiceActive = false;
    _orbDragging = false;
    _orbDragPos = null;

    if (wasVoice) {
      setState(() {
        _holdingVoice = false;
        _voiceCancelling = false;
      });
      if (cancelled) {
        _padHaptic(_PadFeel.stopped);
        _voiceTarget = _VoiceTarget.cursor;
        unawaited(_voice.cancel());
      } else {
        _padHaptic(_PadFeel.micOff);
        unawaited(_voice.stop());
      }
      return;
    }

    if (wasDrag) {
      _padHaptic(_PadFeel.orbSnap);
      if (finalDragPos != null && _padSize.width > 0 && _padSize.height > 0) {
        final centerX = finalDragPos.dx + _orbSize / 2;
        final centerY = finalDragPos.dy + _orbSize / 2;
        setState(() {
          _orbOnRight = centerX >= _padSize.width / 2;
          _orbYFrac = (centerY / _padSize.height).clamp(0.14, 0.86);
        });
        unawaited(_savePrefs());
      } else {
        setState(() {});
      }
      return;
    }

    if (event is PointerUpEvent) {
      unawaited(_sendOrbPin());
    }
  }

  // ── ThinkBook-style hardware buttons ───────────────────────────────────────

  void _onLeftBtnDown(PointerDownEvent e) {
    if (_leftBtnPointer != null) return;
    _leftBtnPointer = e.pointer;
    _padHaptic(_PadFeel.btnLeftDown);
    setState(() => _leftBtnDown = true);
    unawaited(_sendImmediate(const [
      {'type': 'mouseDown', 'button': 'left'},
    ]));
  }

  void _onLeftBtnUp(PointerEvent e) {
    if (_leftBtnPointer != e.pointer) return;
    _leftBtnPointer = null;
    if (e is PointerUpEvent) _padHaptic(_PadFeel.btnUp);
    setState(() => _leftBtnDown = false);
    unawaited(_sendImmediate(const [
      {'type': 'mouseUp', 'button': 'left'},
    ]));
  }

  void _onRightBtnDown(PointerDownEvent e) {
    if (_rightBtnPointer != null) return;
    _rightBtnPointer = e.pointer;
    _padHaptic(_PadFeel.btnRightDown);
    setState(() => _rightBtnDown = true);
    unawaited(_sendImmediate(const [
      {'type': 'mouseDown', 'button': 'right'},
    ]));
  }

  void _onRightBtnUp(PointerEvent e) {
    if (_rightBtnPointer != e.pointer) return;
    _rightBtnPointer = null;
    if (e is PointerUpEvent) _padHaptic(_PadFeel.btnUp);
    setState(() => _rightBtnDown = false);
    unawaited(_sendImmediate(const [
      {'type': 'mouseUp', 'button': 'right'},
    ]));
  }

  // ── Voice Hold-to-Talk gestures ────────────────────────────────────────────

  void _onVoiceHoldStart(LongPressStartDetails details) {
    _voiceHoldStartedAt = DateTime.now();
    _voiceTarget = _VoiceTarget.cursor;
    _voiceSink.clear();
    setState(() {
      _holdingVoice = true;
      _voiceCancelling = false;
    });
    _padHaptic(_PadFeel.micOn);
    unawaited(_voice.start());
  }

  void _onVoiceHoldMove(LongPressMoveUpdateDetails details) {
    if (!_holdingVoice) return;
    final shouldCancel = details.localOffsetFromOrigin.dy < -_cancelSlideOffset;
    if (shouldCancel != _voiceCancelling) {
      _padHaptic(shouldCancel ? _PadFeel.cancelZone : _PadFeel.cancelExit);
      setState(() => _voiceCancelling = shouldCancel);
    }
  }

  void _onVoiceHoldEnd(LongPressEndDetails details) {
    final cancelled = _voiceCancelling;
    final started = _voiceHoldStartedAt;
    _voiceHoldStartedAt = null;
    setState(() {
      _holdingVoice = false;
      _voiceCancelling = false;
    });
    if (cancelled) {
      _padHaptic(_PadFeel.stopped);
      unawaited(_voice.cancel());
      return;
    }
    if (started != null &&
        DateTime.now().difference(started) < const Duration(milliseconds: 300)) {
      _padHaptic(_PadFeel.stopped);
      unawaited(_voice.cancel());
      _showToast(context.l10n.meshRemoteHoldTooShort);
      return;
    }
    _padHaptic(_PadFeel.micOff);
    unawaited(_voice.stop());
  }

  void _onVoiceHoldCancel() {
    if (!_holdingVoice) return;
    _voiceHoldStartedAt = null;
    setState(() {
      _holdingVoice = false;
      _voiceCancelling = false;
    });
    unawaited(_voice.cancel());
  }

  // ── Settings bottom sheet ──────────────────────────────────────────────────

  Future<void> _openSettings() async {
    final l10n = context.l10n;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final theme = Theme.of(context);
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.meshRemoteSettingsTitle,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(l10n.meshRemotePointerSpeed),
                      Text(
                        '${_pointerSpeed.toStringAsFixed(1)}×',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _pointerSpeed,
                    min: 0.5,
                    max: 3.0,
                    divisions: 25,
                    onChanged: (v) {
                      setSheetState(() => _pointerSpeed = v);
                      setState(() => _pointerSpeed = v);
                    },
                    onChangeEnd: (_) => unawaited(_savePrefs()),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(l10n.meshRemoteScrollSpeed),
                      Text(
                        '${_scrollSpeed.toStringAsFixed(1)}×',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _scrollSpeed,
                    min: 0.5,
                    max: 2.5,
                    divisions: 20,
                    onChanged: (v) {
                      setSheetState(() => _scrollSpeed = v);
                      setState(() => _scrollSpeed = v);
                    },
                    onChangeEnd: (_) => unawaited(_savePrefs()),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.meshRemoteNaturalScroll),
                    value: _naturalScroll,
                    onChanged: (v) {
                      setSheetState(() => _naturalScroll = v);
                      setState(() => _naturalScroll = v);
                      unawaited(_savePrefs());
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.meshRemoteTapToClick),
                    value: _tapToClick,
                    onChanged: (v) {
                      setSheetState(() => _tapToClick = v);
                      setState(() => _tapToClick = v);
                      unawaited(_savePrefs());
                    },
                  ),
                  const Divider(height: 20),
                  Text(
                    l10n.meshRemoteGestureGuideTitle,
                    style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isMac ? l10n.meshRemoteGestureGuideMac : l10n.meshRemoteGestureGuideWin,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.meshRemoteOrbGuide,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ── UI Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 100;

    return Scaffold(
      backgroundColor: scheme.surface,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(l10n, theme, scheme),
            _buildDeviceSwitcher(l10n, theme, scheme),
            _buildStatusSlot(theme, scheme),
            Expanded(
              child: Stack(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, keyboardOpen ? 6 : 12),
                    child: Column(
                      children: [
                        if (!keyboardOpen) ...[
                          _buildShortcutStrip(l10n, theme, scheme),
                          const SizedBox(height: 12),
                        ],
                        Expanded(child: _buildTouchpadUnit(l10n, theme, scheme)),
                      ],
                    ),
                  ),
                  if (_holdingVoice || _voice.phase == VoicePhase.transcribing)
                    _buildVoiceOverlay(l10n, theme, scheme),
                ],
              ),
            ),
            _buildBottomBar(l10n, theme, scheme),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(L10n l10n, ThemeData theme, ColorScheme scheme) {
    final transportLabel = _transportLabel(l10n, _transport);
    final isDirect = _transport == 'LAN' || _transport == 'P2P';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 2),
      child: Row(
        children: [
          IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            icon: const Icon(AppIcons.back),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(
              l10n.meshRemoteTouchpadTitle,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (transportLabel != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: isDirect
                    ? scheme.primaryContainer.withValues(alpha: 0.7)
                    : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                  width: 0.8,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: isDirect ? const Color(0xFF22C55E) : scheme.onSurfaceVariant,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    transportLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: isDirect ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: l10n.meshRemoteSettingsTitle,
            icon: const Icon(AppIcons.configure),
            onPressed: () => unawaited(_openSettings()),
          ),
        ],
      ),
    );
  }

  String? _transportLabel(L10n l10n, String raw) => switch (raw) {
    'LAN' => l10n.meshRemoteTransportLan,
    'P2P' => l10n.meshRemoteTransportDirect,
    'TURN' => l10n.meshRemoteTransportTurn,
    'Relay' => l10n.meshRemoteTransportRelay,
    _ => null,
  };

  Widget _buildDeviceSwitcher(L10n l10n, ThemeData theme, ColorScheme scheme) {
    if (_peers.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            l10n.meshRemoteNoDevices,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }

    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        itemCount: _peers.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final peer = _peers[index];
          final active = peer.nodeId == _activeNodeId;
          final osTag = peer.platform == 'darwin' ? 'Mac' : 'Win';
          return AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.press),
            curve: AppMotion.std,
            decoration: BoxDecoration(
              color: active ? scheme.primaryContainer : scheme.surfaceContainerHighest.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active
                    ? scheme.primary.withValues(alpha: 0.45)
                    : scheme.outlineVariant.withValues(alpha: 0.45),
                width: active ? 1.1 : 0.8,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _switchDevice(peer),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        AppIcons.computer,
                        size: 15,
                        color: active ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        peer.name,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontSize: 13,
                          fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                          color: active ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: active
                              ? scheme.primary.withValues(alpha: 0.14)
                              : scheme.onSurface.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          osTag,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: active ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (active) ...[
                        const SizedBox(width: 6),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: Color(0xFF22C55E),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildStatusSlot(ThemeData theme, ColorScheme scheme) {
    final hasToast = _toastText != null;
    final hasWarning = _warning != null;
    if (!hasToast && !hasWarning) {
      return const SizedBox(height: 6);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: AnimatedSwitcher(
        duration: AppMotion.of(context, AppMotion.press),
        child: hasToast
            ? Container(
                key: ValueKey('toast:$_toastText'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: scheme.inverseSurface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.done, size: 14, color: scheme.onInverseSurface),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _toastText!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onInverseSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : Container(
                key: ValueKey('warn:$_warning'),
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(AppIcons.warning, size: 16, color: scheme.onErrorContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _warning!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => unawaited(_probeActiveStatus()),
                      child: Icon(AppIcons.refresh, size: 16, color: scheme.onErrorContainer),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildShortcutStrip(L10n l10n, ThemeData theme, ColorScheme scheme) {
    final undoKeys = _isMac ? ['cmd', 'z'] : ['ctrl', 'z'];
    final switchKeys = _isMac ? ['cmd', 'tab'] : ['alt', 'tab'];
    return Row(
      children: [
        Expanded(
          child: _ShortcutKey(
            label: l10n.meshRemoteShortcutEsc,
            onTap: () => unawaited(_sendKey(['escape'])),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ShortcutKey(
            label: l10n.meshRemoteShortcutUndo,
            onTap: () => unawaited(_sendKey(undoKeys)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ShortcutKey(
            label: l10n.meshRemoteShortcutSwitch,
            onTap: () => unawaited(_sendKey(switchKeys)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ShortcutKey(
            icon: AppIcons.back,
            semanticLabel: l10n.meshRemoteShortcutBackspace,
            onTap: () => unawaited(_sendKey(['backspace'])),
            onLongPressStart: () {
              _padHaptic(_PadFeel.grab);
              _backspaceRepeatTimer?.cancel();
              _backspaceRepeatTimer = Timer.periodic(
                const Duration(milliseconds: 80),
                (_) {
                  _padHaptic(_PadFeel.keyRepeat);
                  unawaited(_sendImmediate(const [
                    {'type': 'key', 'keys': ['backspace']},
                  ]));
                },
              );
            },
            onLongPressEnd: () {
              _backspaceRepeatTimer?.cancel();
              _backspaceRepeatTimer = null;
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ShortcutKey(
            icon: AppIcons.enterKey,
            semanticLabel: l10n.meshRemoteShortcutEnter,
            onTap: () => unawaited(_sendKey(['enter'])),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ShortcutKey(
            key: const ValueKey('touchpad_more_shortcuts'),
            icon: AppIcons.more,
            semanticLabel: l10n.meshRemoteShortcutMore,
            onTap: () {
              _padHaptic(_PadFeel.key);
              unawaited(_openMoreShortcuts());
            },
          ),
        ),
      ],
    );
  }

  String _formatKeyToken(String token) {
    if (_isMac) {
      return switch (token) {
        'cmd' => '⌘',
        'ctrl' => '⌃',
        'alt' => '⌥',
        'shift' => '⇧',
        'escape' => 'Esc',
        'backspace' => '⌫',
        'delete' => 'Del',
        'enter' => '↩',
        'space' => 'Space',
        'left' => '←',
        'right' => '→',
        'up' => '↑',
        'down' => '↓',
        'pageup' => 'PgUp',
        'pagedown' => 'PgDn',
        _ => token.length == 1 ? token.toUpperCase() : token[0].toUpperCase() + token.substring(1),
      };
    }
    return switch (token) {
      'win' => 'Win',
      'ctrl' => 'Ctrl',
      'alt' => 'Alt',
      'shift' => 'Shift',
      'escape' => 'Esc',
      'backspace' => 'Back',
      'delete' => 'Del',
      'enter' => 'Enter',
      'space' => 'Space',
      'left' => '←',
      'right' => '→',
      'up' => '↑',
      'down' => '↓',
      'pageup' => 'PgUp',
      'pagedown' => 'PgDn',
      _ => token.length == 1 ? token.toUpperCase() : token[0].toUpperCase() + token.substring(1),
    };
  }

  String _formatCombo(List<String> keys) =>
      keys.map(_formatKeyToken).join(_isMac ? '' : '+');

  Future<void> _openMoreShortcuts() async {
    final l10n = context.l10n;
    final isMac = _isMac;
    final mod = isMac ? 'cmd' : 'ctrl';
    final editItems = <_ShortcutDef>[
      _ShortcutDef(l10n.meshRemoteShortcutCopy, [mod, 'c']),
      _ShortcutDef(l10n.meshRemoteShortcutPaste, [mod, 'v']),
      _ShortcutDef(l10n.meshRemoteShortcutCut, [mod, 'x']),
      _ShortcutDef(l10n.meshRemoteShortcutSelectAll, [mod, 'a']),
      _ShortcutDef(l10n.meshRemoteShortcutRedo, isMac ? const ['cmd', 'shift', 'z'] : const ['ctrl', 'y']),
      _ShortcutDef(l10n.meshRemoteShortcutSave, [mod, 's']),
      _ShortcutDef(l10n.meshRemoteShortcutFind, [mod, 'f']),
      _ShortcutDef(l10n.meshRemoteShortcutDelete, const ['delete']),
    ];
    final systemItems = isMac
        ? <_ShortcutDef>[
            _ShortcutDef(l10n.meshRemoteGestureMissionControl, const ['ctrl', 'up']),
            _ShortcutDef(l10n.meshRemoteGestureAppExpose, const ['ctrl', 'down']),
            _ShortcutDef(l10n.meshRemoteShortcutSpotlight, const ['cmd', 'space']),
            _ShortcutDef(l10n.meshRemoteGestureSpaceLeft, const ['ctrl', 'left']),
            _ShortcutDef(l10n.meshRemoteGestureSpaceRight, const ['ctrl', 'right']),
            _ShortcutDef(l10n.meshRemoteShortcutRefresh, const ['cmd', 'r']),
            _ShortcutDef(l10n.meshRemoteShortcutCloseTab, const ['cmd', 'w']),
            _ShortcutDef(l10n.meshRemoteShortcutQuitApp, const ['cmd', 'q']),
            _ShortcutDef(l10n.meshRemoteShortcutLock, const ['ctrl', 'cmd', 'q']),
          ]
        : <_ShortcutDef>[
            _ShortcutDef(l10n.meshRemoteGestureTaskView, const ['win', 'tab']),
            _ShortcutDef(l10n.meshRemoteGestureShowDesktop, const ['win', 'd']),
            _ShortcutDef(l10n.meshRemoteGesturePrevWindow, const ['alt', 'shift', 'tab']),
            _ShortcutDef(l10n.meshRemoteGestureSpaceLeft, const ['win', 'ctrl', 'left']),
            _ShortcutDef(l10n.meshRemoteGestureSpaceRight, const ['win', 'ctrl', 'right']),
            _ShortcutDef(l10n.meshRemoteShortcutCloseWin, const ['alt', 'f4']),
            _ShortcutDef(l10n.meshRemoteShortcutRefresh, const ['f5']),
            _ShortcutDef(l10n.meshRemoteShortcutCloseTab, const ['ctrl', 'w']),
            _ShortcutDef(l10n.meshRemoteShortcutLock, const ['win', 'l']),
          ];
    final navItems = <_ShortcutDef>[
      const _ShortcutDef('Tab', ['tab']),
      const _ShortcutDef('Shift+Tab', ['shift', 'tab']),
      _ShortcutDef(l10n.meshRemoteShortcutSpace, const ['space']),
      const _ShortcutDef('Home', ['home']),
      const _ShortcutDef('End', ['end']),
      const _ShortcutDef('PgUp', ['pageup']),
      const _ShortcutDef('PgDn', ['pagedown']),
    ];
    final modifiers = isMac
        ? const ['cmd', 'ctrl', 'alt', 'shift']
        : const ['ctrl', 'alt', 'shift', 'win'];
    const comboTargets = <String>[
      'tab', 'space', 'enter', 'escape', 'backspace', 'delete',
      'left', 'up', 'down', 'right',
      'f1', 'f2', 'f3', 'f4', 'f5', 'f6', 'f7', 'f8', 'f9', 'f10', 'f11', 'f12',
      'a', 'c', 'd', 'f', 'l', 'n', 'o', 'p', 'q', 'r', 's', 't', 'v', 'w', 'x', 'y', 'z',
    ];

    final selectedMods = <String>{};
    String? lastSent;
    Timer? sentClearTimer;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;

          void fireCombo(List<String> keys) {
            _padHaptic(keys.length == 1 && keys.first == 'enter' ? _PadFeel.enter : _PadFeel.key);
            unawaited(_sendImmediate([
              {'type': 'key', 'keys': keys},
            ]));
            sentClearTimer?.cancel();
            final label = l10n.meshRemoteShortcutsSent(_formatCombo(keys));
            setSheetState(() => lastSent = label);
            sentClearTimer = Timer(const Duration(milliseconds: 1100), () {
              if (sheetContext.mounted) {
                setSheetState(() => lastSent = null);
              }
            });
          }

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.72,
            minChildSize: 0.45,
            maxChildSize: 0.92,
            builder: (_, scrollController) => SafeArea(
              top: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.meshRemoteMoreShortcutsTitle,
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (lastSent != null)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              lastSent!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        IconButton(
                          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                          icon: const Icon(AppIcons.close, size: 20),
                          onPressed: () => Navigator.of(sheetContext).pop(),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      children: [
                        _ShortcutSectionLabel(l10n.meshRemoteShortcutsGroupEdit),
                        const SizedBox(height: 8),
                        GridView.count(
                          crossAxisCount: 4,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 1.55,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          children: [
                            for (final item in editItems)
                              _ShortcutTile(
                                title: item.label,
                                subtitle: _formatCombo(item.keys),
                                onTap: () => fireCombo(item.keys),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        _ShortcutSectionLabel(l10n.meshRemoteShortcutsGroupSystem),
                        const SizedBox(height: 8),
                        GridView.count(
                          crossAxisCount: 3,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 2.05,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          children: [
                            for (final item in systemItems)
                              _ShortcutTile(
                                title: item.label,
                                subtitle: _formatCombo(item.keys),
                                onTap: () => fireCombo(item.keys),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        _ShortcutSectionLabel(l10n.meshRemoteShortcutsGroupNav),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final item in navItems)
                              _ShortcutChip(
                                label: item.label,
                                onTap: () => fireCombo(item.keys),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _ShortcutKey(
                                icon: AppIcons.keyLeft,
                                semanticLabel: '←',
                                onTap: () => fireCombo(const ['left']),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ShortcutKey(
                                icon: AppIcons.keyUp,
                                semanticLabel: '↑',
                                onTap: () => fireCombo(const ['up']),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ShortcutKey(
                                icon: AppIcons.keyDown,
                                semanticLabel: '↓',
                                onTap: () => fireCombo(const ['down']),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ShortcutKey(
                                icon: AppIcons.keyRight,
                                semanticLabel: '→',
                                onTap: () => fireCombo(const ['right']),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: _ShortcutSectionLabel(l10n.meshRemoteShortcutsGroupCombo),
                            ),
                            if (selectedMods.isNotEmpty)
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                ),
                                onPressed: () {
                                  _padHaptic(_PadFeel.key);
                                  setSheetState(() => selectedMods.clear());
                                },
                                child: Text(l10n.meshRemoteShortcutClearMods),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          selectedMods.isEmpty
                              ? l10n.meshRemoteShortcutsComboHint
                              : l10n.meshRemoteShortcutsComboActive(
                                  modifiers.where(selectedMods.contains).map(_formatKeyToken).join(' + '),
                                ),
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            for (var i = 0; i < modifiers.length; i++) ...[
                              if (i > 0) const SizedBox(width: 8),
                              Expanded(
                                child: _ShortcutChip(
                                  label: isMac
                                      ? '${_formatKeyToken(modifiers[i])} ${modifiers[i][0].toUpperCase()}${modifiers[i].substring(1)}'
                                      : _formatKeyToken(modifiers[i]),
                                  selected: selectedMods.contains(modifiers[i]),
                                  fillWidth: true,
                                  onTap: () {
                                    _padHaptic(_PadFeel.key);
                                    setSheetState(() {
                                      final token = modifiers[i];
                                      if (!selectedMods.remove(token)) selectedMods.add(token);
                                    });
                                  },
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final target in comboTargets)
                              _ShortcutChip(
                                label: _formatKeyToken(target),
                                compact: true,
                                onTap: () {
                                  final orderedMods = modifiers.where(selectedMods.contains).toList();
                                  fireCombo([...orderedMods, target]);
                                },
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    sentClearTimer?.cancel();
  }

  Widget _buildTouchpadUnit(L10n l10n, ThemeData theme, ColorScheme scheme) {
    final isDark = theme.brightness == Brightness.dark;
    final borderColor = scheme.outlineVariant.withValues(alpha: isDark ? 0.45 : 0.65);
    final padBg = isDark
        ? scheme.surfaceContainerLow
        : scheme.surfaceContainerLowest;
    final btnBg = scheme.surfaceContainerHigh;
    final btnActiveBg = scheme.primaryContainer.withValues(alpha: 0.75);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // ThinkBook-style hardware Left / Right mouse buttons directly above pad.
          SizedBox(
            height: 54,
            child: Row(
              children: [
                Expanded(
                  child: Listener(
                    key: const ValueKey('touchpad_left_button'),
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _onLeftBtnDown,
                    onPointerUp: _onLeftBtnUp,
                    onPointerCancel: _onLeftBtnUp,
                    child: AnimatedContainer(
                      duration: AppMotion.of(context, AppMotion.press),
                      color: _leftBtnDown ? btnActiveBg : btnBg,
                      alignment: Alignment.center,
                      child: Text(
                        l10n.meshRemoteLeftClick,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: _leftBtnDown
                              ? scheme.onPrimaryContainer
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
                Container(width: 1, color: borderColor),
                Expanded(
                  child: Listener(
                    key: const ValueKey('touchpad_right_button'),
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _onRightBtnDown,
                    onPointerUp: _onRightBtnUp,
                    onPointerCancel: _onRightBtnUp,
                    child: AnimatedContainer(
                      duration: AppMotion.of(context, AppMotion.press),
                      color: _rightBtnDown ? btnActiveBg : btnBg,
                      alignment: Alignment.center,
                      child: Text(
                        l10n.meshRemoteRightClick,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: _rightBtnDown
                              ? scheme.onPrimaryContainer
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: borderColor),
          // Main expansive touchpad surface + draggable mini desktop floating ball.
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _padSize = constraints.biggest;
                final maxLeft = math.max(_orbEdgeMargin, _padSize.width - _orbSize - _orbEdgeMargin);
                final maxTop = math.max(12.0, _padSize.height - _orbSize - 12.0);
                final orbLeft = _orbDragPos?.dx ?? (_orbOnRight ? maxLeft : _orbEdgeMargin);
                final orbTop = _orbDragPos?.dy ?? (_orbYFrac * _padSize.height - _orbSize / 2).clamp(12.0, maxTop);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Listener(
                      key: const ValueKey('touchpad_surface'),
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _onPadPointerDown,
                      onPointerMove: _onPadPointerMove,
                      onPointerUp: _onPadPointerUp,
                      onPointerCancel: _onPadPointerCancel,
                      child: Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              padBg,
                              isDark
                                  ? scheme.surfaceContainer.withValues(alpha: 0.72)
                                  : scheme.surfaceContainerLow.withValues(alpha: 0.72),
                            ],
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (_touchGlowPos != null)
                              Positioned(
                                left: _touchGlowPos!.dx - 44,
                                top: _touchGlowPos!.dy - 44,
                                child: IgnorePointer(
                                  child: Container(
                                    width: 88,
                                    height: 88,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: _longPressDragActive
                                          ? Border.all(
                                              color: scheme.primary.withValues(alpha: 0.75),
                                              width: 2.0,
                                            )
                                          : null,
                                      gradient: RadialGradient(
                                        colors: [
                                          scheme.primary.withValues(
                                            alpha: _longPressDragActive ? 0.34 : 0.2,
                                          ),
                                          scheme.primary.withValues(alpha: 0.0),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (_longPressDragActive)
                              Positioned(
                                top: 12,
                                child: IgnorePointer(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: scheme.primaryContainer.withValues(alpha: 0.92),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: scheme.primary.withValues(alpha: 0.45),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      l10n.meshRemoteDragging,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: scheme.onPrimaryContainer,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            AnimatedOpacity(
                              duration: const Duration(milliseconds: 280),
                              opacity: _padHintDismissed ? 0.0 : 0.7,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 28),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      AppIcons.phoneControl,
                                      size: 28,
                                      color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      l10n.meshRemotePadHint,
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
                                        height: 1.45,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Draggable mini floating ball (tap=pin PC orb, hold=voice to PC orb, drag=snap L/R).
                    AnimatedPositioned(
                      duration: _orbDragging ? Duration.zero : const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      left: orbLeft,
                      top: orbTop,
                      child: Listener(
                        key: const ValueKey('touchpad_mini_orb'),
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: _onOrbPointerDown,
                        onPointerMove: _onOrbPointerMove,
                        onPointerUp: _onOrbPointerUp,
                        onPointerCancel: _onOrbPointerUp,
                        child: Semantics(
                          button: true,
                          label: l10n.meshRemoteOrbLabel,
                          child: AnimatedScale(
                            scale: _orbVoiceActive ? 1.15 : (_orbDragging ? 1.06 : 1.0),
                            duration: const Duration(milliseconds: 120),
                            child: Container(
                              width: _orbSize,
                              height: _orbSize,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: _orbVoiceActive
                                      ? (_voiceCancelling
                                          ? [scheme.error, scheme.errorContainer]
                                          : [scheme.primary, scheme.tertiary])
                                      : [
                                          scheme.primaryContainer.withValues(alpha: 0.94),
                                          scheme.surfaceContainerHighest.withValues(alpha: 0.94),
                                        ],
                                ),
                                border: Border.all(
                                  color: _orbVoiceActive
                                      ? scheme.primary.withValues(alpha: 0.85)
                                      : scheme.primary.withValues(alpha: 0.42),
                                  width: _orbVoiceActive ? 1.6 : 1.1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: scheme.primary.withValues(
                                      alpha: _orbVoiceActive ? 0.35 : 0.16,
                                    ),
                                    blurRadius: _orbVoiceActive ? 16 : 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Icon(
                                _orbVoiceActive ? AppIcons.voice : AppIcons.askAi,
                                size: 22,
                                color: _orbVoiceActive
                                    ? scheme.onPrimary
                                    : scheme.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVoiceOverlay(L10n l10n, ThemeData theme, ColorScheme scheme) {
    final transcribing = _voice.phase == VoicePhase.transcribing;
    final bg = _voiceCancelling
        ? scheme.errorContainer.withValues(alpha: 0.96)
        : scheme.inverseSurface.withValues(alpha: 0.92);
    final fg = _voiceCancelling
        ? scheme.onErrorContainer
        : scheme.onInverseSurface;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 24,
      child: Center(
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!transcribing && !_voiceCancelling)
                  VoiceWaveform(level: _voice.level, active: true)
                else
                  Icon(
                    _voiceCancelling ? AppIcons.close : AppIcons.loading,
                    size: 18,
                    color: fg,
                  ),
                const SizedBox(width: 10),
                Text(
                  transcribing
                      ? l10n.meshRemoteTranscribing
                      : (_voiceCancelling
                          ? l10n.meshRemoteReleaseToCancel
                          : '${_voiceTarget == _VoiceTarget.orb ? l10n.meshRemoteOrbListening : l10n.meshRemoteListening} · ${l10n.meshRemoteSlideUpCancel}'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(L10n l10n, ThemeData theme, ColorScheme scheme) {
    final transcribing = _voice.phase == VoicePhase.transcribing;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.35),
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        children: [
          // Toggle between Voice (default) and Keyboard typing.
          Material(
            color: scheme.surfaceContainerHigh,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () {
                _padHaptic(_PadFeel.key);
                setState(() => _keyboardMode = !_keyboardMode);
                if (_keyboardMode) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _textFocusNode.requestFocus();
                  });
                } else {
                  _textFocusNode.unfocus();
                }
              },
              child: SizedBox.square(
                dimension: 42,
                child: Tooltip(
                  message: _keyboardMode
                      ? l10n.meshRemoteModeVoice
                      : l10n.meshRemoteModeKeyboard,
                  child: Icon(
                    _keyboardMode ? AppIcons.voice : AppIcons.enterPath,
                    size: 20,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (!_keyboardMode)
            Expanded(
              child: GestureDetector(
                key: const ValueKey('touchpad_voice_hold'),
                onLongPressStart: _onVoiceHoldStart,
                onLongPressMoveUpdate: _onVoiceHoldMove,
                onLongPressEnd: _onVoiceHoldEnd,
                onLongPressCancel: _onVoiceHoldCancel,
                onTap: () => _showToast(l10n.meshRemoteHoldTooShort),
                child: AnimatedContainer(
                  duration: AppMotion.of(context, AppMotion.press),
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _voiceCancelling
                        ? scheme.errorContainer
                        : (_holdingVoice
                            ? scheme.primaryContainer
                            : scheme.surfaceContainerHigh),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: _voiceCancelling
                          ? scheme.error.withValues(alpha: 0.45)
                          : (_holdingVoice
                              ? scheme.primary.withValues(alpha: 0.45)
                              : scheme.outlineVariant.withValues(alpha: 0.4)),
                      width: 0.9,
                    ),
                  ),
                  child: Text(
                    transcribing
                        ? l10n.meshRemoteTranscribing
                        : (_voiceCancelling
                            ? l10n.meshRemoteReleaseToCancel
                            : (_holdingVoice
                                ? l10n.meshRemoteReleaseToSend
                                : l10n.meshRemoteHoldToTalk)),
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: _voiceCancelling
                          ? scheme.onErrorContainer
                          : (_holdingVoice
                              ? scheme.onPrimaryContainer
                              : scheme.onSurface),
                    ),
                  ),
                ),
              ),
            )
          else ...[
            Expanded(
              child: TextField(
                key: const ValueKey('touchpad_text_input'),
                controller: _textController,
                focusNode: _textFocusNode,
                textInputAction: TextInputAction.send,
                onSubmitted: (value) {
                  if (value.trim().isEmpty) return;
                  _textController.clear();
                  unawaited(_sendText(value));
                },
                decoration: InputDecoration(
                  hintText: l10n.meshRemoteTypeHint,
                  filled: true,
                  fillColor: scheme.surfaceContainerHigh,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Material(
              color: scheme.primary,
              shape: const CircleBorder(),
              child: InkWell(
                key: const ValueKey('touchpad_text_send'),
                customBorder: const CircleBorder(),
                onTap: _sendingText
                    ? null
                    : () {
                        final text = _textController.text;
                        if (text.trim().isEmpty) return;
                        _textController.clear();
                        unawaited(_sendText(text));
                      },
                child: SizedBox.square(
                  dimension: 42,
                  child: Tooltip(
                    message: l10n.meshRemoteSend,
                    child: Icon(
                      AppIcons.send,
                      size: 19,
                      color: scheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ShortcutKey extends StatefulWidget {
  const _ShortcutKey({
    super.key,
    this.label,
    this.icon,
    this.semanticLabel,
    required this.onTap,
    this.onLongPressStart,
    this.onLongPressEnd,
  });

  final String? label;
  final IconData? icon;
  final String? semanticLabel;
  final VoidCallback onTap;
  final VoidCallback? onLongPressStart;
  final VoidCallback? onLongPressEnd;

  @override
  State<_ShortcutKey> createState() => _ShortcutKeyState();
}

class _ShortcutKeyState extends State<_ShortcutKey> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final child = widget.icon != null
        ? Icon(
            widget.icon,
            size: 16,
            color: _pressed ? scheme.onPrimaryContainer : scheme.onSurface,
          )
        : Text(
            widget.label ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: _pressed ? scheme.onPrimaryContainer : scheme.onSurface,
            ),
          );

    return Semantics(
      button: true,
      label: widget.semanticLabel ?? widget.label,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        onLongPressStart: widget.onLongPressStart == null
            ? null
            : (_) {
                setState(() => _pressed = true);
                widget.onLongPressStart!();
              },
        onLongPressEnd: widget.onLongPressEnd == null
            ? null
            : (_) {
                setState(() => _pressed = false);
                widget.onLongPressEnd!();
              },
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1.0,
          duration: const Duration(milliseconds: 90),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _pressed
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _pressed
                    ? scheme.primary.withValues(alpha: 0.45)
                    : scheme.outlineVariant.withValues(alpha: 0.45),
                width: 0.85,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _ShortcutDef {
  const _ShortcutDef(this.label, this.keys);
  final String label;
  final List<String> keys;
}

class _ShortcutSectionLabel extends StatelessWidget {
  const _ShortcutSectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.45),
              width: 0.8,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShortcutChip extends StatelessWidget {
  const _ShortcutChip({
    required this.label,
    required this.onTap,
    this.selected = false,
    this.compact = false,
    this.fillWidth = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool compact;
  final bool fillWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          width: fillWidth ? double.infinity : null,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 12,
            vertical: compact ? 7 : 9,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? scheme.primary.withValues(alpha: 0.6)
                  : scheme.outlineVariant.withValues(alpha: 0.45),
              width: selected ? 1.1 : 0.8,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
