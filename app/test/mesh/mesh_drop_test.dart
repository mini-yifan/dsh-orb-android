import 'package:dsh_app/state/mesh_drop_inbox.dart';
import 'package:dsh_app/state/mesh_state.dart';
import 'package:dsh_app/state/notify_state.dart';
import 'package:dsh_app/ui/notify/chat_alert_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('MeshNode parses supportsDrop flag', () {
    final yes = MeshNode.fromJson({
      'nodeId': 'win-1',
      'name': 'Win11云电脑',
      'platform': 'win32',
      'online': true,
      'supportsDrop': true,
    });
    final no = MeshNode.fromJson({
      'nodeId': 'old-1',
      'name': 'Old Mac',
      'platform': 'darwin',
      'online': true,
    });
    expect(yes.supportsDrop, isTrue);
    expect(no.supportsDrop, isFalse);
  });

  test('MeshPrefs parses dropEnabled default and receiveDir fallback', () {
    final defaults = MeshPrefs.fromJson({});
    expect(defaults.dropEnabled, isTrue);
    expect(defaults.receiveDir, '');
    expect(defaults.defaultReceiveDir, '/sdcard/Download/DSH-Go/mesh');
    expect(defaults.effectiveReceiveDir, '/sdcard/Download/DSH-Go/mesh');

    final custom = MeshPrefs.fromJson({
      'dropEnabled': false,
      'receiveDir': '/sdcard/Download/CustomDrop',
      'defaultReceiveDir': '/sdcard/Download/DSH-Go/mesh',
      'effectiveReceiveDir': '/sdcard/Download/CustomDrop',
    });
    expect(custom.dropEnabled, isFalse);
    expect(custom.receiveDir, '/sdcard/Download/CustomDrop');
    expect(custom.effectiveReceiveDir, '/sdcard/Download/CustomDrop');

    final fallback = MeshPrefs.fromJson({
      'dropEnabled': true,
      'receiveDir': '',
      'defaultReceiveDir': '/sdcard/Download/Default',
    });
    expect(fallback.effectiveReceiveDir, '/sdcard/Download/Default');
  });

  test('MeshDropEvent parses payload and picks primaryPath', () {
    final page = MeshDropEventsPage.fromJson({
      'cursor': 4,
      'items': [
        {
          'seq': 4,
          'eventId': 'ev-1',
          'batchId': 'batch-1',
          'senderNodeId': 'mac-1',
          'senderDeviceName': '书房Mac',
          'receiveDir': '/sdcard/Download/DSH-Go/mesh',
          'savedPaths': ['/sdcard/Download/DSH-Go/mesh/plan.docx'],
          'itemCount': 1,
          'totalBytes': 1234,
          'label': 'plan.docx',
          'receivedAt': 1700000000000,
        },
      ],
    });
    expect(page.cursor, 4);
    expect(page.items, hasLength(1));
    expect(page.items.first.primaryPath, '/sdcard/Download/DSH-Go/mesh/plan.docx');
  });

  test('MeshDropInboxController skips history on first poll and notifies on new batches', () async {
    final shown = <NotifyPost>[];
    var call = 0;
    final inbox = MeshDropInboxController(
      fetchEvents: (since) async {
        call += 1;
        if (call == 1) {
          return MeshDropEventsPage(
            cursor: 2,
            items: [
              const MeshDropEvent(
                seq: 2,
                eventId: 'old',
                batchId: 'b-old',
                senderNodeId: 'mac-1',
                senderDeviceName: '书房Mac',
                receiveDir: '/sdcard/Download/DSH-Go/mesh',
                savedPaths: ['/sdcard/Download/DSH-Go/mesh/old.txt'],
                itemCount: 1,
                totalBytes: 10,
                label: 'old.txt',
                receivedAt: 1,
              ),
            ],
          );
        }
        expect(since, 2);
        return const MeshDropEventsPage(
          cursor: 3,
          items: [
            MeshDropEvent(
              seq: 3,
              eventId: 'new-1',
              batchId: 'b-new',
              senderNodeId: 'mac-1',
              senderDeviceName: '书房Mac',
              receiveDir: '/sdcard/Download/DSH-Go/mesh',
              savedPaths: ['/sdcard/Download/DSH-Go/mesh/report.pdf'],
              itemCount: 1,
              totalBytes: 2048,
              label: 'report.pdf',
              receivedAt: 2,
            ),
          ],
        );
      },
      showNotification: (post) async {
        shown.add(post);
        return true;
      },
    );

    await inbox.pollOnce();
    expect(inbox.cursor, 2);
    expect(shown, isEmpty);

    await inbox.pollOnce();
    expect(inbox.cursor, 3);
    expect(shown, hasLength(1));
    expect(shown.first.kind, 'mesh-drop');
    expect(shown.first.title, contains('书房Mac'));
    expect(shown.first.text, 'report.pdf');
    expect(shown.first.eventId, '/sdcard/Download/DSH-Go/mesh/report.pdf');
    inbox.dispose();
  });

  testWidgets('openMeshDropTap resolves guest path and opens file via dsh/files', (tester) async {
    const channel = MethodChannel('dsh/files_test_drop');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        calls.add(call);
        if (call.method == 'resolveGuest') return '/storage/emulated/0/Download/DSH-Go/mesh/a.pdf';
        return null;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) { ctx = c; return const SizedBox(); })));
    final ok = await openMeshDropTap(ctx, '/sdcard/Download/DSH-Go/mesh/a.pdf', channel: channel);
    expect(ok, isTrue);
    expect(calls.map((c) => c.method).toList(), ['resolveGuest', 'open']);
    expect((calls.last.arguments as Map)['path'], '/storage/emulated/0/Download/DSH-Go/mesh/a.pdf');
  });
}
