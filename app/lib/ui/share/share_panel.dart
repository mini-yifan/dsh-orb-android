// 「分享」: local-only share panel for a conversation or a delivered file —
// a picture card, plain text / Markdown, or the delivered file itself.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../feel/feel.dart';
import '../../l10n/l10n.dart';
import '../../state/artifact_files.dart';
import '../../state/artifacts.dart';
import '../../state/chat_state.dart';
import '../../state/sessions_state.dart';
import '../../usage/usage_stats.dart';
import '../chat/dsh_ui/dsh_ui.dart' show dshUiPlainText;
import '../common/app_sheet.dart';
import '../common/sheet_navigator.dart';
import 'conversation_redact.dart' show markdownWithoutImages, redactText;
import 'share_content.dart';
import 'share_image_page.dart';
import 'share_panel_pages.dart';

/// How much of a conversation goes out.
enum ShareScope {
  /// The reply the panel was opened from, and the question above it.
  reply,

  /// Messages picked one by one (or a stretch at once).
  picked,

  /// All of it.
  whole;

  String get label => switch (this) {
    ShareScope.reply => appL10n.viewShareScopeReply,
    ShareScope.picked => appL10n.viewShareScopePicked,
    ShareScope.whole => appL10n.viewShareWhole,
  };
}

/// What a shared conversation carries besides its messages.
/// Redaction (keys, personal paths) always applies.
@immutable
class SharePrivacy {
  const SharePrivacy({this.thinking = true, this.tools = true, this.images = true});

  /// The reasoning behind replies (when exported as text).
  final bool thinking;

  /// Tool calls with their results, todos and goals; on a card, what the
  /// agent did.
  final bool tools;

  /// Pictures attached to prompts; on a card, a reply's pictures too.
  final bool images;

  SharePrivacy copyWith({bool? thinking, bool? tools, bool? images}) =>
      SharePrivacy(thinking: thinking ?? this.thinking, tools: tools ?? this.tools, images: images ?? this.images);

  @override
  bool operator ==(Object other) =>
      other is SharePrivacy && other.thinking == thinking && other.tools == tools && other.images == images;

  @override
  int get hashCode => Object.hash(thinking, tools, images);
}

/// What the panel shares.
@immutable
sealed class ShareSubject {
  const ShareSubject();
}

/// A conversation in the chat ([sessionId]). [reply] is the reply the panel
/// was opened from (「这条回复」); without it the panel starts at the whole
/// conversation.
final class ConversationSubject extends ShareSubject {
  const ConversationSubject({required this.sessionId, this.reply});

  final String sessionId;
  final AssistantChatItem? reply;
}

/// A delivered file: its card ([card], [refine] once the picture or first
/// lines are in) and the file itself.
final class ArtifactSubject extends ShareSubject {
  const ArtifactSubject({required this.sessionId, required this.artifact, required this.card, this.refine});

  final String sessionId;
  final Artifact artifact;
  final ShareContent card;
  final Future<ShareContent?>? refine;
}

/// Opens the share panel for [subject], at [scope] (default: the reply when
/// there is one, otherwise the whole conversation).
Future<void> showSharePanel(BuildContext context, ShareSubject subject, {ShareScope? scope}) {
  Feel.tick();
  return showAppSheet<void>(
    context,
    dismissal: SheetDismissal.drag,
    heightFactor: 0.92,
    builder: (_) => SharePanel(subject: subject, scope: scope),
  );
}

/// The panel: its model, then its own page stack starting at the first page.
class SharePanel extends ConsumerStatefulWidget {
  const SharePanel({super.key, required this.subject, this.scope, this.clock});

  final ShareSubject subject;
  final ShareScope? scope;

  /// Export time (tests).
  final DateTime Function()? clock;

  @override
  ConsumerState<SharePanel> createState() => _SharePanelState();
}

class _SharePanelState extends ConsumerState<SharePanel> {
  late final SharePanelModel _model;
  ProviderSubscription<ChatState>? _chat;

  @override
  void initState() {
    super.initState();
    _model = SharePanelModel(
      subject: widget.subject,
      ref: ref,
      scope: widget.scope,
      clock: widget.clock ?? DateTime.now,
    );
    if (widget.subject case ConversationSubject(:final sessionId)) {
      _chat = ref.listenManual(chatProvider(sessionId), (_, _) => _model.chatChanged());
    }
    _model.start();
  }

  @override
  void dispose() {
    _chat?.close();
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SharePanelScope(
    model: _model,
    child: SheetNavigator(root: (_) => const SharePanelHome()),
  );
}

/// The panel's model for the pages under it.
class SharePanelScope extends InheritedNotifier<SharePanelModel> {
  const SharePanelScope({super.key, required SharePanelModel model, required super.child}) : super(notifier: model);

  static SharePanelModel of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SharePanelScope>()!.notifier!;
}

/// Busy states of the panel's actions.
enum ShareWork { text, saving, sharing }

/// Everything the panel's pages show and do.
class SharePanelModel extends ChangeNotifier {
  SharePanelModel({
    required this.subject,
    required this._ref,
    ShareScope? scope,
    required this._clock,
  }) {
    final conversation = this.conversation;
    _scope = conversation == null
        ? ShareScope.whole
        : (scope ?? (conversation.reply != null ? ShareScope.reply : ShareScope.whole));
    if (!scopes.contains(_scope)) _scope = scopes.last;
  }

  final ShareSubject subject;
  final WidgetRef _ref;
  final DateTime Function() _clock;

  /// The card's look, shared by the preview and 「图片」.
  final style = ShareCardStyle();

  DateTime now() => _clock();

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _doneTimer?.cancel();
    style.dispose();
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Starts what the first page needs.
  void start() {
    if (_scope == ShareScope.whole) unawaited(_loadHistory());
    artifact?.refine?.then((card) {
      if (card == null || _disposed) return;
      _artifactCard = card;
      _notify();
    }, onError: (Object _) {});
  }

  ShareContent? _artifactCard;

  // ── The subject ──────────────────────────────────────────────────────────

  ConversationSubject? get conversation => switch (subject) {
    final ConversationSubject c => c,
    _ => null,
  };

  ArtifactSubject? get artifact => switch (subject) {
    final ArtifactSubject a => a,
    _ => null,
  };

  String? get _sessionId => conversation?.sessionId;

  /// The conversation as it is now.
  ChatState get chat => _ref.read(chatProvider(_sessionId!));

  /// The reply the panel was opened from, as the chat holds it now.
  AssistantChatItem? get anchor {
    final reply = conversation?.reply;
    if (reply == null) return null;
    return chat.items.whereType<AssistantChatItem>().where((i) => i.key == reply.key).firstOrNull ?? reply;
  }

  /// The conversation is still arriving (opened from the drawer).
  bool get loading => conversation != null && chat.loading && chat.items.isEmpty;

  List<ChatItem> get shareable => shareableItems(chat.items);

  /// Nothing to share yet.
  bool get isEmpty => conversation != null && !loading && shareable.isEmpty;

  void chatChanged() {
    _card = null;
    _notify();
  }

  // ── Scope and privacy ────────────────────────────────────────────────────

  late ShareScope _scope;
  Set<String>? _picked;
  SharePrivacy _privacy = const SharePrivacy();

  ShareScope get scope => _scope;
  SharePrivacy get privacy => _privacy;

  /// The scopes this conversation offers: 「这条回复」 only with a reply.
  List<ShareScope> get scopes => [
    if (conversation?.reply != null) ShareScope.reply,
    ShareScope.picked,
    ShareScope.whole,
  ];

  /// What 「选中消息」 starts with: the picks so far, else the reply and its
  /// question, else the last exchange.
  Set<String> get pickStart {
    if (_picked case final picked?) return picked;
    final reply = anchor ?? shareable.whereType<AssistantChatItem>().lastOrNull;
    return reply == null ? const {} : initialSelection(chat.items, reply);
  }

  /// `ChatItem.key`s of the messages in scope.
  Set<String> get keys => switch (_scope) {
    ShareScope.reply => initialSelection(chat.items, anchor!),
    ShareScope.picked => _picked ?? pickStart,
    ShareScope.whole => {for (final item in shareable) item.key},
  };

  void setScope(ShareScope scope) {
    if (scope == _scope) return;
    _scope = scope;
    _changed();
    if (scope == ShareScope.whole) unawaited(_loadHistory());
  }

  /// 「选中消息」 with [keys].
  void pick(Set<String> keys) {
    if (keys.isEmpty) return;
    _picked = {...keys};
    _scope = ShareScope.picked;
    _changed();
  }

  void setPrivacy(SharePrivacy privacy) {
    if (privacy == _privacy) return;
    _privacy = privacy;
    _changed();
  }

  void _changed() {
    _card = null;
    _error = null;
    _fileSaved = false;
    _notify();
  }

  // ── The card ─────────────────────────────────────────────────────────────

  ShareContent? _card;

  ShareContent? get card {
    if (artifact case final a?) return _artifactCard ?? a.card;
    if (loading || isEmpty) return null;
    return _card ??= _makeCard();
  }

  ShareContent _makeCard() {
    final state = chat;
    final reply = anchor;
    if (_scope == ShareScope.reply && reply != null) {
      return shareContentForReply(state, reply, sessionId: _sessionId, images: _privacy.images, tools: _privacy.tools);
    }
    return shareContentForItems(state, keys, sessionId: _sessionId, images: _privacy.images, tools: _privacy.tools);
  }

  ({int messages, int tools, int images}) get counts {
    final state = chat;
    final keys = this.keys;
    final picked = [
      for (final item in shareable)
        if (keys.contains(item.key)) item,
    ];
    final whole = _scope == ShareScope.whole;
    late final turns = {for (final reply in picked.whereType<AssistantChatItem>()) ?turnOf(state.turns, reply.seq)};
    var tools = 0;
    if (_privacy.tools) {
      for (final item in state.items) {
        if (item is ToolChatItem && (whole || turns.contains(turnOf(state.turns, item.seq)))) tools++;
      }
    }
    var images = 0;
    if (_privacy.images) {
      for (final prompt in picked.whereType<UserChatItem>()) {
        images += prompt.images.length;
      }
    }
    return (messages: picked.length, tools: tools, images: images);
  }

  // ── History (a whole conversation) ───────────────────────────────────────

  Future<void>? _history;
  bool get historyLoading => _historyLoading;
  bool _historyLoading = false;

  Future<void> _loadHistory() => _history ??= _readHistory();

  Future<void> _readHistory() async {
    final sessionId = _sessionId;
    if (sessionId == null) return;
    _historyLoading = true;
    _notify();
    try {
      final provider = chatProvider(sessionId);
      for (var i = 0; i < 40 && _ref.read(provider).loading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (_disposed) return;
      }
      final notifier = _ref.read(provider.notifier);
      for (var page = 0; page < 60 && _ref.read(provider).hasMoreHistory; page++) {
        final before = _ref.read(provider).items.length;
        await notifier.loadOlder();
        if (_disposed) return;
        if (_ref.read(provider).items.length == before) break;
      }
    } catch (_) {
      // Whatever arrived is shared.
    } finally {
      _historyLoading = false;
      _card = null;
      _notify();
    }
  }

  // ── Errors and busy keys ─────────────────────────────────────────────────

  ShareWork? _work;
  String? _error;
  double? _progress;

  ShareWork? get work => _work;
  String? get error => _error;
  double? get progress => _progress;

  void clearError() {
    if (_error == null) return;
    _error = null;
    _notify();
  }

  Future<void> _busy(ShareWork work, Future<void> Function() body) async {
    if (_work != null) return;
    _work = work;
    _error = null;
    _progress = null;
    _notify();
    try {
      await body();
    } finally {
      _work = null;
      _progress = null;
      _notify();
    }
  }

  // ── 文字 ─────────────────────────────────────────────────────────────────

  Future<String> shareTextContent() async {
    final reply = anchor;
    if (_scope == ShareScope.reply && reply != null) {
      final text = redactText(dshUiPlainText(reply.text).trim());
      return _privacy.images ? text : markdownWithoutImages(text);
    }
    if (_scope == ShareScope.whole) await _loadHistory();
    final state = chat;
    final sessionId = _sessionId!;
    final listed = _ref.exists(sessionsProvider) ? _ref.read(sessionsProvider).value : null;
    final title =
        state.title ??
        listed?.where((s) => s.sessionId == sessionId).firstOrNull?.projections.title ??
        appL10n.viewShareChat;
    final selectedKeys = keys;
    final buf = StringBuffer('# ${redactText(title)}\n');
    for (final item in state.items) {
      if (item is UserChatItem && selectedKeys.contains(item.key)) {
        final text = redactText(item.text.trim());
        if (text.isNotEmpty) buf.writeln('\n## User\n\n$text');
      } else if (item is AssistantChatItem && selectedKeys.contains(item.key)) {
        final raw = redactText(dshUiPlainText(item.text).trim());
        final text = _privacy.images ? raw : markdownWithoutImages(raw);
        if (text.isNotEmpty) buf.writeln('\n## Assistant\n\n$text');
      }
    }
    return buf.toString().trim();
  }

  void _shared() {
    if (!_disposed) _ref.read(usageStatsProvider.notifier).count(UsageCount.share);
  }

  Future<void> shareText() => _busy(ShareWork.text, () async {
    try {
      final text = await shareTextContent();
      await SharePlus.instance.share(ShareParams(text: text));
      _shared();
    } catch (_) {
      _error = appL10n.viewShareOpenFailed;
    }
  });

  // ── 文件 (delivered artifacts only) ──────────────────────────────────────

  bool _fileSaved = false;
  Timer? _doneTimer;

  bool get fileSaved => _fileSaved;

  Future<void> saveFile() => _busy(ShareWork.saving, () async {
    final a = artifact;
    if (a == null) return;
    try {
      await _ref.read(artifactFilesProvider).saveToDownloads(a.sessionId, a.artifact, onProgress: _onProgress);
      _shared();
      Feel.tap();
      _fileSaved = true;
      _doneTimer?.cancel();
      _doneTimer = Timer(const Duration(milliseconds: 2400), () {
        _fileSaved = false;
        _notify();
      });
    } on PlatformException catch (e) {
      if (saveWindowDismissed(e)) return;
      _error = e.code == 'permission' ? appL10n.viewShareNoPermission : appL10n.commonSaveFailedRetry;
    } catch (e) {
      _error = artifactErrorText(e);
    }
  });

  Future<void> shareFile() => _busy(ShareWork.sharing, () async {
    final a = artifact;
    if (a == null) return;
    try {
      await _ref.read(artifactFilesProvider).share(a.sessionId, a.artifact, onProgress: _onProgress);
      _shared();
    } catch (e) {
      _error = e is! PlatformException ? artifactErrorText(e) : appL10n.viewShareOpenFailed;
    }
  });

  void _onProgress(double? progress) {
    _progress = progress;
    _notify();
  }
}
