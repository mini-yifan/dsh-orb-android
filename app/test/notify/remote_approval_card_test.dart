import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/notify/chat_alerts.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// P1-3: a cross-device approval carries a host-composed, localized card.
/// The raw arguments of `remote_fs_write` include the whole file body, so the
/// old "show the exact call, else nothing" rule dropped the overlay card
/// entirely for any real write.
const _zhCard = '''
跨设备操作确认
任务：把桌面图片传到手机
设备：Mac1
操作：写入新文件
对象：/sdcard/Download/1205.jpg''';

ApprovalRequest _request(String tool, {String? zh = _zhCard}) => ApprovalRequest(
      eventId: 'e',
      sessionId: 's',
      toolName: tool,
      callId: 'c',
      displayReason: {'zh-CN': ?zh, 'en': 'Cross-device action\nDestination: Mac1'},
    );

void main() {
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('a large cross-device write still gets an overlay card', () {
    final call = ToolCallPart(
      id: 'c',
      name: 'remote_fs_write',
      arguments: '{"path":"/sdcard/Download/1205.jpg","content":"${'A' * 5000}"}',
    );
    final text = phoneApprovalPreview(_request('remote_fs_write'), call);
    expect(text, isNotNull);
    expect(text, contains('写入新文件'));
    expect(text, contains('/sdcard/Download/1205.jpg'));
  });

  test('the pet bubble shows the same card on one line', () {
    final call = ToolCallPart(
      id: 'c',
      name: 'remote_exec',
      arguments: '{"command":"cmd /c dir"}',
    );
    final text = petApprovalText(_request('remote_exec'), call);
    expect(text, isNotNull);
    expect(text!.contains('\n'), isFalse);
    expect(text, contains('Mac1'));
    expect(text, contains('写入新文件'));
  });

  test('a plain tool keeps the exact-call path', () {
    final call = ToolCallPart(id: 'c', name: 'bash', arguments: '{"command":"echo ready"}');
    // The host card belongs to cross-device tools only; bash must not inherit it.
    expect(phoneApprovalPreview(_request('bash'), call), 'bash\n{"command":"echo ready"}');
  });

  test('a mismatched call id or missing card falls back to nothing', () {
    final call = ToolCallPart(id: 'other', name: 'remote_fs_write', arguments: '{}');
    expect(phoneApprovalPreview(_request('remote_fs_write'), call), isNull);
    expect(petApprovalText(_request('remote_fs_write'), call), isNull);
    final noCard = ApprovalRequest(eventId: 'e', sessionId: 's', toolName: 'remote_fs_write', callId: 'c');
    expect(remoteApprovalCard(noCard, const ToolCallPart(id: 'c', name: 'remote_fs_write', arguments: '{}')), isNull);
    expect(phoneApprovalPreview(noCard, const ToolCallPart(id: 'c', name: 'remote_fs_write', arguments: '{}')), isNull);
  });

  test('an oversized card is refused rather than truncated', () {
    final call = ToolCallPart(id: 'c', name: 'remote_fs_write', arguments: '{}');
    final huge = _request('remote_fs_write', zh: 'x' * 5000);
    expect(phoneApprovalPreview(huge, call), isNull);
  });

  test('English UI reads the en card', () {
    AppLocale.use(AppLocale.en);
    final call = ToolCallPart(id: 'c', name: 'remote_fs_copy', arguments: '{}');
    expect(phoneApprovalPreview(_request('remote_fs_copy'), call), 'Cross-device action\nDestination: Mac1');
  });
}
