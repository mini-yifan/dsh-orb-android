import 'dart:io';

import 'package:dsh_app/runtime/guest_fs.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/settings/personalization_page.dart';
import 'package:dsh_app/ui/settings/reply_prefs_page.dart';
import 'package:dsh_app/ui/settings/settings_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../phone/support.dart' show FixedActiveHost;
import '../shell/golden_harness.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('个性化 › 个人偏好 edits local AGENTS.md', (tester) async {
    final parent = Directory.systemTemp.createTempSync('dsh_reply_prefs_');
    addTearDown(() => parent.deleteSync(recursive: true));
    final root = Directory('${parent.path}/rootfs')..createSync(recursive: true);
    final fs = GuestFs(root);
    final agents = File('${root.path}/${GuestFs.importedAgentsMd}');
    agents.parent.createSync(recursive: true);
    agents.writeAsStringSync('用中文回答。\n保留格式。');
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const PersonalizationPage(),
        brightness: Brightness.light,
        overrides: [
          activeHostProvider.overrideWith(() => FixedActiveHost(HostRef.local)),
          localRuntimeProvider.overrideWith(
            () => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus)),
          ),
          settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
          guestFsProvider.overrideWith((ref) async => fs),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final entry = find.widgetWithText(SettingsTile, '个人偏好');
    expect(entry, findsOneWidget);
    expect(tester.widget<SettingsTile>(entry).subtitle, '用中文回答。');
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    expect(entry.hitTestable(), findsOneWidget);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyPrefsPage), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('reply-prefs-input')), '回答简短。');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('reply-prefs-save')));
    await tester.pumpAndSettle();
    expect(find.byType(ReplyPrefsPage), findsNothing);
    expect(tester.widget<SettingsTile>(find.widgetWithText(SettingsTile, '个人偏好')).subtitle, '回答简短。');
  });
}
