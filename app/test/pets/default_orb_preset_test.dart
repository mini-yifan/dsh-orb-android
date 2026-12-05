import 'package:dsh_app/pets/default_orb_preset.dart';
import 'package:dsh_app/pets/orb_session.dart';
import 'package:dsh_app/pets/pet_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/empty_actions.dart' show tipStart;
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/support/composer_fakes.dart' show FakeRpcCarrier;
import '../chat/support/harness.dart';

class _FixedLocal extends LocalConnectionController {
  _FixedLocal(this._conn);
  final HostConnection _conn;

  @override
  Future<HostConnection?> build() async => _conn;
}

class _FakeLocalHost {
  _FakeLocalHost({String initialDefault = 'standard', this.includeOrb = true, this.brokenOrb = false})
    : selectedDefault = initialDefault;

  String selectedDefault;
  final bool includeOrb;
  final bool brokenOrb;
  int revision = 1;
  final List<String> updatedDefaults = [];

  late final FakeRpcCarrier carrier = FakeRpcCarrier({
    'agentPresets/list': (_) => {
      'presets': [
        {'id': 'standard', 'isDefault': selectedDefault == 'standard'},
        if (includeOrb)
          {
            'id': orbPhonePreset,
            'name': '悬浮球',
            'isDefault': selectedDefault == orbPhonePreset,
            if (brokenOrb) 'broken': 'missing plugin',
          },
      ],
    },
    'permissionPresets/catalog': (_) => {
      'options': [
        {'value': 'workspace-write', 'name': 'Workspace write'},
      ],
      'defaultPreset': 'workspace-write',
    },
    'settings/describe': (_) => {
      'writable': true,
      'namespaces': [
        {
          'ns': 'agent-preset-registry',
          'revision': revision,
          'value': {'selectedDefault': selectedDefault},
        },
      ],
    },
    'settings/update': (args) {
      if (args['ns'] == 'agent-preset-registry') {
        final patch = args['patch'] as Map?;
        final next = patch?['selectedDefault'] as String?;
        if (next != null) {
          selectedDefault = next;
          revision++;
          updatedDefaults.add(next);
        }
      }
      return {'ok': true};
    },
    'agentPresets/select': (args) => args['agentPreset'],
  });

  late final HostConnection connection = HostConnection(client: DshClient.withCarrier(carrier), isLocal: true);
}

Future<void> _pumpUntil(bool Function() condition) async {
  for (var i = 0; i < 40; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  setUpAll(() async {
    await loadTestFonts();
    tipStart = (_) => 0;
  });

  test('upgrades first launch on local engine to orb-phone once and preserves subsequent user customization', () async {
    SharedPreferences.setMockInitialValues({});
    final host = _FakeLocalHost(initialDefault: 'standard');
    final container = ProviderContainer(
      overrides: [localConnectionProvider.overrideWith(() => _FixedLocal(host.connection))],
    );
    addTearDown(container.dispose);

    await container.read(localConnectionProvider.future);
    container.read(defaultOrbPresetProvider);
    await _pumpUntil(() => container.read(defaultOrbPresetProvider) == true);

    expect(host.selectedDefault, orbPhonePreset);
    expect(host.updatedDefaults, [orbPhonePreset]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(DefaultOrbPresetController.preferenceKey), true);

    // User subsequently customizes default back to standard; next launch must preserve it.
    host.selectedDefault = 'standard';
    host.updatedDefaults.clear();

    final host2 = _FakeLocalHost(initialDefault: 'standard');
    final container2 = ProviderContainer(
      overrides: [localConnectionProvider.overrideWith(() => _FixedLocal(host2.connection))],
    );
    addTearDown(container2.dispose);
    await container2.read(localConnectionProvider.future);
    container2.read(defaultOrbPresetProvider);
    await _pumpUntil(() => container2.read(defaultOrbPresetProvider) == true);

    expect(host2.selectedDefault, 'standard');
    expect(host2.updatedDefaults, isEmpty);
  });

  test('markCustomized suppresses migration before completion', () async {
    SharedPreferences.setMockInitialValues({});
    final host = _FakeLocalHost(initialDefault: 'standard');
    final container = ProviderContainer(
      overrides: [localConnectionProvider.overrideWith(() => _FixedLocal(host.connection))],
    );
    addTearDown(container.dispose);

    await container.read(defaultOrbPresetProvider.notifier).markCustomized();
    await container.read(localConnectionProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(container.read(defaultOrbPresetProvider), true);
    expect(host.selectedDefault, 'standard');
    expect(host.updatedDefaults, isEmpty);
  });

  test('broken or missing orb-phone preset does not mark migration completed', () async {
    SharedPreferences.setMockInitialValues({});
    for (final host in [
      _FakeLocalHost(initialDefault: 'standard', brokenOrb: true),
      _FakeLocalHost(initialDefault: 'standard', includeOrb: false),
    ]) {
      final container = ProviderContainer(
        overrides: [localConnectionProvider.overrideWith(() => _FixedLocal(host.connection))],
      );

      await container.read(localConnectionProvider.future);
      container.read(defaultOrbPresetProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(container.read(defaultOrbPresetProvider), false);
      expect(host.selectedDefault, 'standard');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(DefaultOrbPresetController.preferenceKey), isNull);
      container.dispose();
    }
  });

  testWidgets('sending a new local orb-phone chat in main app binds orbSessionProvider; picking standard does not', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({DefaultOrbPresetController.preferenceKey: true});

    Future<void> pumpChat(_FakeLocalHost host, ChatHarness harness) async {
      usePhoneView(tester);
      mockClipboard(tester);
      await tester.pumpWidget(
        testApp(
          const ChatScreen(),
          overrides: [
            activeConnectionProvider.overrideWithValue(AsyncData<HostConnection?>(host.connection)),
            ...harness.overrides.skip(1),
          ],
        ),
      );
      await pumpFrames(tester, 8);
    }

    // Case 1: Host default is orb-phone -> sending remembers session in orbSessionProvider.
    final orbHost = _FakeLocalHost(initialDefault: orbPhonePreset);
    final orbHarness = ChatHarness(created: 'orb-chat-1', newChatCatalogs: true);
    await pumpChat(orbHost, orbHarness);
    expect(find.text('悬浮球'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '帮我打开设置');
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.send));
    await pumpFrames(tester, 8);

    final orbContainer = ProviderScope.containerOf(tester.element(find.byType(ChatScreen)), listen: false);
    expect(orbContainer.read(orbSessionProvider), const PetTarget(HostRef.local, 'orb-chat-1'));

    // Case 2: User switches new chat to standard -> sending leaves orbSessionProvider null.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final stdHost = _FakeLocalHost(initialDefault: orbPhonePreset);
    final stdHarness = ChatHarness(created: 'std-chat-1', newChatCatalogs: true);
    await pumpChat(stdHost, stdHarness);

    await tester.tap(find.text('悬浮球'));
    await pumpFrames(tester, 6);
    await tester.tap(find.text('标准模式').last);
    await pumpFrames(tester, 6);

    await tester.enterText(find.byType(TextField), '写一段代码');
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.send));
    await pumpFrames(tester, 8);

    final stdContainer = ProviderScope.containerOf(tester.element(find.byType(ChatScreen)), listen: false);
    expect(stdContainer.read(orbSessionProvider), isNull);
  });
}
