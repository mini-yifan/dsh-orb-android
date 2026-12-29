import 'package:dsh_app/feel/feel.dart';
import 'package:dsh_app/state/mesh_state.dart';
import 'package:dsh_app/state/voice_state.dart';
import 'package:dsh_app/ui/chat/voice/voice_bridge.dart';
import 'package:dsh_app/ui/mesh/mesh_touchpad_page.dart';
import 'package:dsh_client/dsh_client.dart' show DshConnection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/support/composer_fakes.dart';
import '../chat/support/harness.dart';

class _RecordingMeshApi extends MeshApi {
  _RecordingMeshApi(this.peers) : super(DshConnection(Uri.parse('http://127.0.0.1:9')));

  final List<MeshNode> peers;
  final List<(String nodeId, List<Map<String, Object?>> events)> sent = [];
  final List<String> probed = [];
  final List<(String nodeId, bool includeAll)> listedApps = [];
  final List<String> fetchedAvatars = [];
  final Map<String, String> avatarVersions = {};
  String avatarBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

  @override
  Future<MeshRemoteOrbAvatar> remoteOrbAvatar(
    String nodeId, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    fetchedAvatars.add(nodeId);
    return MeshRemoteOrbAvatar(
      version: avatarVersions[nodeId] ?? '',
      mime: 'image/png',
      dataBase64: avatarBase64,
    );
  }

  @override
  Future<MeshRemoteAppsResult> listRemoteApps(
    String nodeId, {
    bool includeAll = false,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    listedApps.add((nodeId, includeAll));
    const ai = [
      MeshRemoteApp(id: 'deepseek-harness', name: 'DeepSeek Harness', target: '/Applications/DeepSeek Harness.app', isAi: true, isDefault: true),
      MeshRemoteApp(id: 'cursor', name: 'Cursor', target: '/Applications/Cursor.app', isAi: true),
      MeshRemoteApp(id: 'antigravity', name: 'Antigravity', target: '/Applications/Antigravity.app', isAi: true),
    ];
    const extras = [
      MeshRemoteApp(id: 'app-safari', name: 'Safari', target: '/Applications/Safari.app', isAi: false),
      MeshRemoteApp(id: 'app-notes', name: 'Notes', target: '/Applications/Notes.app', isAi: false),
    ];
    return MeshRemoteAppsResult(
      platform: nodeId.startsWith('mac') ? 'darwin' : 'win32',
      apps: includeAll ? [...ai, ...extras] : ai,
    );
  }

  @override
  Future<MeshTree> tree() async => MeshTree(nodes: peers, cursor: 1);

  @override
  Future<List<MeshNode>> nodes() async => peers;

  @override
  Future<MeshRemoteInputStatus> remoteInputStatus(String nodeId) async {
    probed.add(nodeId);
    final peer = peers.firstWhere((p) => p.nodeId == nodeId);
    return MeshRemoteInputStatus(
      supported: true,
      platform: peer.platform,
      accessibilityGranted: true,
      transport: nodeId == 'mac-1' ? 'P2P' : 'Relay',
      orbAvatarVersion: avatarVersions[nodeId] ?? '',
    );
  }

  @override
  Future<Map<String, Object?>> sendRemoteInput(
    String nodeId,
    List<Map<String, Object?>> events, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    sent.add((nodeId, events));
    return {
      'ok': true,
      'applied': events.length,
      'transport': nodeId == 'mac-1' ? 'P2P' : 'Relay',
    };
  }
}

void main() {
  const macPeer = MeshNode(
    nodeId: 'mac-1',
    name: 'MacBook Pro',
    platform: 'darwin',
    online: true,
    self: false,
  );
  const winPeer = MeshNode(
    nodeId: 'win-1',
    name: 'Office PC',
    platform: 'win32',
    online: true,
    self: false,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('switches active desktop peer and adapts shortcuts per platform', (tester) async {
    usePhoneView(tester);
    final api = _RecordingMeshApi([macPeer, winPeer]);
    await tester.pumpWidget(
      testApp(
        const MeshTouchpadPage(initialNodeId: 'mac-1', initialPeers: [macPeer, winPeer]),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('MacBook Pro'), findsOneWidget);
    expect(find.text('Office PC'), findsOneWidget);
    expect(find.text('直连'), findsOneWidget);

    // On macOS, Undo sends cmd+z and Switch sends cmd+tab.
    await tester.tap(find.text('撤销'));
    await tester.pump();
    await tester.tap(find.text('切窗'));
    await tester.pump();
    expect(
      api.sent.any((e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'key' && '${ev['keys']}' == '[cmd, z]')),
      isTrue,
    );
    expect(
      api.sent.any((e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'key' && '${ev['keys']}' == '[cmd, tab]')),
      isTrue,
    );

    // Switching to Windows releases held buttons on mac-1 and probes win-1.
    api.sent.clear();
    await tester.tap(find.text('Office PC'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      api.sent.any((e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'releaseAll')),
      isTrue,
    );
    expect(api.probed, contains('win-1'));
    expect(find.text('中转'), findsOneWidget);

    // On Windows, Undo sends ctrl+z and Switch sends alt+tab.
    await tester.tap(find.text('撤销'));
    await tester.pump();
    await tester.tap(find.text('切窗'));
    await tester.pump();
    expect(
      api.sent.any((e) => e.$1 == 'win-1' && e.$2.any((ev) => ev['type'] == 'key' && '${ev['keys']}' == '[ctrl, z]')),
      isTrue,
    );
    expect(
      api.sent.any((e) => e.$1 == 'win-1' && e.$2.any((ev) => ev['type'] == 'key' && '${ev['keys']}' == '[alt, tab]')),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('ThinkBook buttons, touchpad tap, drag move, and two-finger scroll send events', (tester) async {
    usePhoneView(tester);
    final api = _RecordingMeshApi([macPeer]);
    await tester.pumpWidget(
      testApp(
        const MeshTouchpadPage(initialNodeId: 'mac-1', initialPeers: [macPeer]),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Left / Right ThinkBook buttons.
    await tester.tap(find.byKey(const ValueKey('touchpad_left_button')));
    await tester.pump();
    expect(api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'mouseDown' && ev['button'] == 'left')), isTrue);
    expect(api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'mouseUp' && ev['button'] == 'left')), isTrue);

    await tester.tap(find.byKey(const ValueKey('touchpad_right_button')));
    await tester.pump();
    expect(api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'mouseDown' && ev['button'] == 'right')), isTrue);
    expect(api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'mouseUp' && ev['button'] == 'right')), isTrue);

    // Quick tap on touchpad sends left click.
    api.sent.clear();
    final padCenter = tester.getCenter(find.byKey(const ValueKey('touchpad_surface')));
    await tester.tapAt(padCenter);
    await tester.pump();
    expect(api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'click' && ev['button'] == 'left')), isTrue);

    // Single-finger drag sends move events.
    api.sent.clear();
    final g1 = await tester.startGesture(padCenter, pointer: 1);
    await g1.moveBy(const Offset(30, -15));
    await tester.pump(const Duration(milliseconds: 30));
    await g1.moveBy(const Offset(20, 10));
    await tester.pump(const Duration(milliseconds: 30));
    await g1.up();
    await tester.pump(const Duration(milliseconds: 30));
    expect(api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'move')), isTrue);

    // Two-finger drag sends scroll events.
    api.sent.clear();
    final f1 = await tester.startGesture(padCenter + const Offset(-20, 0), pointer: 10);
    final f2 = await tester.startGesture(padCenter + const Offset(20, 0), pointer: 11);
    await f1.moveBy(const Offset(0, 35));
    await f2.moveBy(const Offset(0, 35));
    await tester.pump(const Duration(milliseconds: 40));
    await f1.up();
    await f2.up();
    await tester.pump(const Duration(milliseconds: 40));
    expect(api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'scroll')), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('keyboard mode sends text and clears input; voice sends straight to PC without showing in input box', (tester) async {
    usePhoneView(tester);
    final api = _RecordingMeshApi([macPeer]);
    final voice = FakeVoiceBridge();
    await tester.pumpWidget(
      testApp(
        const MeshTouchpadPage(initialNodeId: 'mac-1', initialPeers: [macPeer]),
        overrides: [
          meshApiProvider.overrideWithValue(api),
          voiceBridgeProvider.overrideWithValue(voice),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Keyboard mode is default: TextField is visible, voice hold button is hidden.
    expect(find.byKey(const ValueKey('touchpad_text_input')), findsOneWidget);
    expect(find.byKey(const ValueKey('touchpad_voice_hold')), findsNothing);

    // Type and send in default keyboard mode, verify field clears.
    await tester.enterText(find.byKey(const ValueKey('touchpad_text_input')), 'hello pc');
    await tester.tap(find.byKey(const ValueKey('touchpad_text_send')));
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      api.sent.any((e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'text' && ev['text'] == 'hello pc')),
      isTrue,
    );
    final field = tester.widget<TextField>(find.byKey(const ValueKey('touchpad_text_input')));
    expect(field.controller?.text, isEmpty);

    // Switch to voice mode: clear destination copy is shown.
    await tester.tap(find.byTooltip('切换到语音输入'));
    await tester.pump();
    expect(find.byKey(const ValueKey('touchpad_voice_hold')), findsOneWidget);
    expect(find.text('按住说话，发送到电脑光标处'), findsOneWidget);

    // Hold voice button, wait >300ms, emit final recognized text, and release.
    final voiceCenter = tester.getCenter(find.byKey(const ValueKey('touchpad_voice_hold')));
    final hold = await tester.startGesture(voiceCenter, pointer: 21);
    await tester.pump(const Duration(milliseconds: 600));
    expect(voice.calls, contains('recognizer'));
    voice.emit(const VoiceFinal('你好电脑'));
    await tester.pump(const Duration(milliseconds: 50));
    await hold.up();
    await tester.pump(const Duration(milliseconds: 100));

    // Voice result went straight to the remote PC, never shown in a phone TextField.
    expect(find.byKey(const ValueKey('touchpad_text_input')), findsNothing);
    expect(
      api.sent.any((e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'text' && ev['text'] == '你好电脑')),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('mini floating ball taps to pin PC orb, holds for voice draft, and drags left/right', (tester) async {
    usePhoneView(tester);
    final api = _RecordingMeshApi([macPeer]);
    final voice = FakeVoiceBridge();
    await tester.pumpWidget(
      testApp(
        const MeshTouchpadPage(initialNodeId: 'mac-1', initialPeers: [macPeer]),
        overrides: [
          meshApiProvider.overrideWithValue(api),
          voiceBridgeProvider.overrideWithValue(voice),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final orbFinder = find.byKey(const ValueKey('touchpad_mini_orb'));
    expect(orbFinder, findsOneWidget);

    // Single tap expands & pins desktop floating ball.
    await tester.tap(orbFinder);
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      api.sent.any((e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'orb' && ev['action'] == 'pin')),
      isTrue,
    );

    // Long press sends recognized voice directly to the desktop floating ball Agent for execution.
    api.sent.clear();
    final orbCenter = tester.getCenter(orbFinder);
    final hold = await tester.startGesture(orbCenter, pointer: 50);
    await tester.pump(const Duration(milliseconds: 420));
    voice.emit(const VoiceFinal('帮我整理桌面'));
    await tester.pump(const Duration(milliseconds: 50));
    await hold.up();
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      api.sent.any(
        (e) =>
            e.$1 == 'mac-1' &&
            e.$2.any((ev) => ev['type'] == 'orb' && ev['action'] == 'send' && ev['text'] == '帮我整理桌面'),
      ),
      isTrue,
    );

    // Drag mini orb from right side to left edge and verify it snaps left.
    final beforeX = tester.getCenter(orbFinder).dx;
    final drag = await tester.startGesture(tester.getCenter(orbFinder), pointer: 51);
    await drag.moveBy(const Offset(-280, -30));
    await tester.pump(const Duration(milliseconds: 50));
    await drag.up();
    await tester.pumpAndSettle();
    final afterX = tester.getCenter(orbFinder).dx;
    expect(afterX, lessThan(beforeX - 100));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('supports long-press drag, double-tap, and 3-finger swipe gestures on Win & Mac', (tester) async {
    usePhoneView(tester);
    final api = _RecordingMeshApi([winPeer, macPeer]);
    await tester.pumpWidget(
      testApp(
        const MeshTouchpadPage(initialNodeId: 'win-1', initialPeers: [winPeer, macPeer]),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final padCenter = tester.getCenter(find.byKey(const ValueKey('touchpad_surface')));

    // Long-press drag: hold still >= 350ms -> mouseDown(left), move -> move, up -> mouseUp(left).
    api.sent.clear();
    final hold = await tester.startGesture(padCenter, pointer: 60);
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.text('拖拽中'), findsOneWidget);
    expect(api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'mouseDown' && ev['button'] == 'left')), isTrue);
    await hold.moveBy(const Offset(45, 20));
    await tester.pump(const Duration(milliseconds: 40));
    expect(api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'move')), isTrue);
    await hold.up();
    await tester.pump(const Duration(milliseconds: 40));
    expect(api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'mouseUp' && ev['button'] == 'left')), isTrue);

    // Three-finger swipe up on Windows -> win+tab (Task View).
    api.sent.clear();
    final w1 = await tester.startGesture(padCenter + const Offset(-30, 0), pointer: 70);
    final w2 = await tester.startGesture(padCenter, pointer: 71);
    final w3 = await tester.startGesture(padCenter + const Offset(30, 0), pointer: 72);
    await w1.moveBy(const Offset(0, -80));
    await w2.moveBy(const Offset(0, -80));
    await w3.moveBy(const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 40));
    await w1.up();
    await w2.up();
    await w3.up();
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      api.sent.any((e) => e.$1 == 'win-1' && e.$2.any((ev) => ev['type'] == 'key' && '${ev['keys']}' == '[win, tab]')),
      isTrue,
    );

    // Three-finger swipe down on Windows -> win+d (Show Desktop).
    api.sent.clear();
    final d1 = await tester.startGesture(padCenter + const Offset(-30, 0), pointer: 73);
    final d2 = await tester.startGesture(padCenter, pointer: 74);
    final d3 = await tester.startGesture(padCenter + const Offset(30, 0), pointer: 75);
    await d1.moveBy(const Offset(0, 80));
    await d2.moveBy(const Offset(0, 80));
    await d3.moveBy(const Offset(0, 80));
    await tester.pump(const Duration(milliseconds: 40));
    await d1.up();
    await d2.up();
    await d3.up();
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      api.sent.any((e) => e.$1 == 'win-1' && e.$2.any((ev) => ev['type'] == 'key' && '${ev['keys']}' == '[win, d]')),
      isTrue,
    );

    // Switch to macOS: 3-finger swipe up -> ctrl+up (Mission Control).
    await tester.tap(find.text('MacBook Pro'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    api.sent.clear();
    final m1 = await tester.startGesture(padCenter + const Offset(-30, 0), pointer: 80);
    final m2 = await tester.startGesture(padCenter, pointer: 81);
    final m3 = await tester.startGesture(padCenter + const Offset(30, 0), pointer: 82);
    await m1.moveBy(const Offset(0, -80));
    await m2.moveBy(const Offset(0, -80));
    await m3.moveBy(const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 40));
    await m1.up();
    await m2.up();
    await m3.up();
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      api.sent.any((e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'key' && '${ev['keys']}' == '[ctrl, up]')),
      isTrue,
    );

    // Double-tap sends explicit count=2 left click.
    api.sent.clear();
    await tester.tapAt(padCenter);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(padCenter);
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      api.sent.any((e) => e.$2.any((ev) => ev['type'] == 'click' && ev['button'] == 'left' && ev['count'] == 2)),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('emits differentiated native haptics even when OrbFeatures.feel is false', (tester) async {
    usePhoneView(tester);
    final haptics = <String>[];
    const channel = MethodChannel('dsh/feel');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        if (call.method == 'haptic' && call.arguments is String) {
          haptics.add(call.arguments as String);
        }
        return null;
      },
    );
    Feel.debugReset(native: true);
    addTearDown(() {
      Feel.debugReset();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    final api = _RecordingMeshApi([macPeer]);
    await tester.pumpWidget(
      testApp(
        const MeshTouchpadPage(initialNodeId: 'mac-1', initialPeers: [macPeer]),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final padCenter = tester.getCenter(find.byKey(const ValueKey('touchpad_surface')));
    // Double-tap (wall-clock _doubleClickWindow is 320ms; two immediate taps trigger tap + toolDone).
    await tester.tapAt(padCenter);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(padCenter);
    await tester.pump(const Duration(milliseconds: 40));

    final hold = await tester.startGesture(padCenter, pointer: 90);
    await tester.pump(const Duration(milliseconds: 420));
    await hold.up();
    await tester.pump(const Duration(milliseconds: 40));

    await tester.tap(find.byKey(const ValueKey('touchpad_mini_orb')));
    await tester.pump(const Duration(milliseconds: 40));

    await tester.tap(find.byKey(const ValueKey('touchpad_left_button')));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.byKey(const ValueKey('touchpad_right_button')));
    await tester.pump(const Duration(milliseconds: 40));

    expect(haptics, containsAllInOrder(['tap', 'toolDone', 'press', 'off', 'on', 'tap', 'off', 'on', 'off']));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('more shortcuts sheet sends preset and custom modifier combos', (tester) async {
    usePhoneView(tester);
    final api = _RecordingMeshApi([macPeer]);
    await tester.pumpWidget(
      testApp(
        const MeshTouchpadPage(initialNodeId: 'mac-1', initialPeers: [macPeer]),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Open More shortcuts bottom sheet.
    await tester.tap(find.byKey(const ValueKey('touchpad_more_shortcuts')));
    await tester.pumpAndSettle();
    expect(find.text('更多快捷键与组合键'), findsOneWidget);

    // Preset Edit key (Copy on macOS -> cmd+c).
    api.sent.clear();
    await tester.tap(find.text('复制'));
    await tester.pump();
    expect(
      api.sent.any((e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'key' && '${ev['keys']}' == '[cmd, c]')),
      isTrue,
    );
    expect(find.text('已发送 ⌘C'), findsOneWidget);

    // Scroll to custom combo builder, toggle Cmd + Shift, tap T -> cmd+shift+t.
    final scrollView = find.descendant(
      of: find.byType(DraggableScrollableSheet),
      matching: find.byType(ListView),
    ).first;
    await tester.scrollUntilVisible(find.text('自定义组合键'), 240, scrollable: find.descendant(of: scrollView, matching: find.byType(Scrollable)).first);
    await tester.scrollUntilVisible(find.text('T'), 200, scrollable: find.descendant(of: scrollView, matching: find.byType(Scrollable)).first);
    api.sent.clear();
    await tester.tap(find.text('⌘ Cmd'));
    await tester.pump();
    await tester.tap(find.text('⇧ Shift'));
    await tester.pump();
    await tester.tap(find.text('T'));
    await tester.pump();
    expect(
      api.sent.any((e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'key' && '${ev['keys']}' == '[cmd, shift, t]')),
      isTrue,
    );
    expect(find.text('已发送 ⌘⇧T'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1200));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('quick-launch button defaults to DeepSeek Harness, supports per-device AI scan, search all, and 4 corners', (tester) async {
    usePhoneView(tester);
    final api = _RecordingMeshApi([macPeer, winPeer]);
    await tester.pumpWidget(
      testApp(
        const MeshTouchpadPage(initialNodeId: 'mac-1', initialPeers: [macPeer, winPeer]),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Default quick-launch button sits in bottom-left and launches DeepSeek Harness.
    final quickBtn = find.byKey(const ValueKey('touchpad_quick_app_button'));
    final padRect = tester.getRect(find.byKey(const ValueKey('touchpad_surface')));
    final initBtnRect = tester.getRect(quickBtn);
    expect(initBtnRect.left, lessThan(padRect.center.dx));
    expect(initBtnRect.bottom, greaterThan(padRect.center.dy));

    await tester.tap(quickBtn);
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      api.sent.any(
        (e) =>
            e.$1 == 'mac-1' &&
            e.$2.any((ev) => ev['type'] == 'app' && ev['action'] == 'launch' && ev['appId'] == 'deepseek-harness'),
      ),
      isTrue,
    );

    // Open Settings -> move button to top-right -> scan AI apps & pick Cursor for mac-1.
    await tester.tap(find.byTooltip('触控板设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick_app_corner_topRight')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('settings_quick_app_tile')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('picker_app_cursor')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quick_app_show_all')));
    await tester.pumpAndSettle();
    expect(api.listedApps.any((call) => call.$1 == 'mac-1' && call.$2 == true), isTrue);
    await tester.enterText(find.byKey(const ValueKey('quick_app_search')), 'saf');
    await tester.pump();
    expect(find.byKey(const ValueKey('picker_app_app-safari')), findsOneWidget);
    expect(find.byKey(const ValueKey('picker_app_cursor')), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('quick_app_search')), '');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('picker_app_cursor')));
    await tester.pumpAndSettle();

    // Dismiss settings sheet.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // Verify button moved to top-right.
    final movedRect = tester.getRect(quickBtn);
    expect(movedRect.right, greaterThan(padRect.center.dx));
    expect(movedRect.top, lessThan(padRect.center.dy));

    // Tap launches Cursor on mac-1.
    api.sent.clear();
    await tester.tap(quickBtn);
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      api.sent.any(
        (e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'app' && ev['appId'] == 'cursor'),
      ),
      isTrue,
    );

    // Switch to win-1: stays independent (default DeepSeek Harness).
    api.sent.clear();
    await tester.tap(find.text('Office PC'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(quickBtn);
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      api.sent.any(
        (e) => e.$1 == 'win-1' && e.$2.any((ev) => ev['type'] == 'app' && ev['appId'] == 'deepseek-harness'),
      ),
      isTrue,
    );

    // Switch back to mac-1: restores Cursor.
    api.sent.clear();
    await tester.tap(find.text('MacBook Pro'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(quickBtn);
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      api.sent.any(
        (e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'app' && ev['appId'] == 'cursor'),
      ),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('syncs, caches, and updates mini orb avatar image from desktop', (tester) async {
    usePhoneView(tester);
    final api = _RecordingMeshApi([macPeer, winPeer]);
    api.avatarVersions['mac-1'] = 'preset:heart:100';
    api.avatarVersions['win-1'] = 'preset:smile:200';
    await tester.pumpWidget(
      testApp(
        const MeshTouchpadPage(initialNodeId: 'mac-1', initialPeers: [macPeer, winPeer]),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Fetches and renders mini orb image for mac-1.
    expect(api.fetchedAvatars, ['mac-1']);
    expect(find.byKey(const ValueKey('touchpad_mini_orb_image')), findsOneWidget);

    // Switching to win-1 fetches win-1's avatar.
    await tester.tap(find.text('Office PC'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(api.fetchedAvatars, ['mac-1', 'win-1']);
    expect(find.byKey(const ValueKey('touchpad_mini_orb_image')), findsOneWidget);

    // Switching back to mac-1 with unchanged version uses cache (no duplicate fetch).
    await tester.tap(find.text('MacBook Pro'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(api.fetchedAvatars, ['mac-1', 'win-1']);

    // When desktop avatar version changes, the periodic poll automatically re-fetches.
    const updatedPng =
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEklEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
    api.avatarVersions['mac-1'] = 'preset:cheer:300';
    api.avatarBase64 = updatedPng;
    await tester.pump(const Duration(seconds: 9));
    await tester.pump(const Duration(milliseconds: 50));
    expect(api.fetchedAvatars, ['mac-1', 'win-1', 'mac-1']);
    expect(find.byKey(const ValueKey('touchpad_mini_orb_image')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('falls back to icon when desktop does not advertise orbAvatarVersion', (tester) async {
    usePhoneView(tester);
    final api = _RecordingMeshApi([macPeer]);
    await tester.pumpWidget(
      testApp(
        const MeshTouchpadPage(initialNodeId: 'mac-1', initialPeers: [macPeer]),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(api.fetchedAvatars, isEmpty);
    expect(find.byKey(const ValueKey('touchpad_mini_orb_image')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('touchpad_mini_orb')),
        matching: find.byType(Icon),
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('keeps shortcut strip visible and tappable when soft keyboard is open', (tester) async {
    usePhoneView(tester);
    final api = _RecordingMeshApi([macPeer]);
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              viewInsets: const EdgeInsets.only(bottom: 320),
            ),
            child: const MeshTouchpadPage(
              initialNodeId: 'mac-1',
              initialPeers: [macPeer],
            ),
          ),
        ),
        overrides: [meshApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    expect(find.text('Esc'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);
    expect(find.text('切窗'), findsOneWidget);
    expect(find.byKey(const ValueKey('touchpad_more_shortcuts')), findsOneWidget);
    expect(find.byKey(const ValueKey('touchpad_text_input')), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await tester.pump();
    expect(
      api.sent.any((e) => e.$1 == 'mac-1' && e.$2.any((ev) => ev['type'] == 'key' && '${ev['keys']}' == '[cmd, z]')),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
