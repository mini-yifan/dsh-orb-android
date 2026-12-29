// The share panel's pages (local-only): the first page (what to share, then
// image / file / text), and 「文件」 for delivered artifacts. 「图片」 is
// share_image_page.dart; 「选中消息」 is share_picker.dart.

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../common/app_sheet.dart';
import '../common/list_page_row.dart';
import '../common/pressable.dart';
import '../common/segmented_pill.dart';
import '../common/sheet_navigator.dart';
import '../session/workspace_files.dart' show formatBytes;
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'share_image_page.dart';
import 'share_panel.dart';
import 'share_picker.dart';

/// A row of round icon-and-label actions at the bottom of a share page.
class ShareActionRow extends StatelessWidget {
  const ShareActionRow({super.key, required this.actions});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final action in actions) Expanded(child: action)],
  );
}

/// One round action button inside [ShareActionRow].
class ShareAction extends StatelessWidget {
  const ShareAction({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.busy = false,
    this.done = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool busy;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final enabled = onTap != null && !busy;
    final Color foreground = enabled || busy
        ? (done ? theme.colorScheme.primary : theme.colorScheme.onSurface)
        : colors.textTertiary.withValues(alpha: 0.5);
    return Pressable(
      enabled: enabled,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.colorScheme.onSurface.withValues(alpha: enabled || busy ? 0.08 : 0.04),
              ),
              alignment: Alignment.center,
              child: busy
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, strokeCap: StrokeCap.round, color: foreground),
                    )
                  : Icon(done ? AppIcons.done : icon, size: 22, color: foreground),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(color: foreground),
            ),
          ],
        ),
      ),
    );
  }
}

/// The first page: scope, what it includes, the card, then the ways out.
class SharePanelHome extends StatelessWidget {
  const SharePanelHome({super.key});

  void _pick(BuildContext context, SharePanelModel model) {
    final navigator = SheetNavigator.of(context);
    navigator.push(
      (_) => MessagePicker(
        items: model.shareable,
        selected: model.pickStart,
        onDone: (keys) {
          model.pick(keys);
          navigator.pop();
        },
      ),
    );
  }

  void _open(BuildContext context, WidgetBuilder page) {
    final model = SharePanelScope.of(context);
    model.clearError();
    SheetNavigator.of(context).push(page);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final model = SharePanelScope.of(context);
    final conversation = model.conversation != null;
    final card = model.card;
    final ready = card != null;
    final privacy = model.privacy;
    final top = <Widget>[
      if (conversation && model.scopes.length > 1)
        SegmentedPill<ShareScope>(
          key: const ValueKey('share-scope'),
          segments: [for (final s in model.scopes) PillSegment(s, s.label)],
          selected: model.scope,
          onChanged: (scope) => scope == ShareScope.picked ? _pick(context, model) : model.setScope(scope),
        ),
      if (conversation) ...[
        const SizedBox(height: 12),
        Wrap(
          key: const ValueKey('share-privacy'),
          spacing: 8,
          runSpacing: 8,
          children: [
            ShareToggle(
              label: l10n.viewShareThinking,
              selected: privacy.thinking,
              onSelected: () => model.setPrivacy(privacy.copyWith(thinking: !privacy.thinking)),
            ),
            ShareToggle(
              label: l10n.viewShareIncludeTools,
              selected: privacy.tools,
              onSelected: () => model.setPrivacy(privacy.copyWith(tools: !privacy.tools)),
            ),
            ShareToggle(
              label: l10n.viewShareImages,
              selected: privacy.images,
              onSelected: () => model.setPrivacy(privacy.copyWith(images: !privacy.images)),
            ),
          ],
        ),
      ],
    ];
    final Widget preview;
    if (card != null) {
      preview = ListenableBuilder(
        listenable: model.style,
        builder: (context, _) => ShareCardPreview(card: model.style.card(context, card)),
      );
    } else {
      preview = _Placeholder(empty: model.isEmpty);
    }
    final destinations = ShareActionRow(
      key: const ValueKey('share-destinations'),
      actions: [
        ShareAction(
          key: const ValueKey('share-to-image'),
          icon: AppIcons.shareImage,
          label: l10n.viewShareAsImage,
          onTap: ready
              ? () => _open(
                  context,
                  (_) => ShareImagePage(content: model.card!, style: model.style, refine: model.artifact?.refine),
                )
              : null,
        ),
        if (model.artifact != null)
          ShareAction(
            key: const ValueKey('share-to-file'),
            icon: AppIcons.shareFile,
            label: l10n.viewShareAsFile,
            onTap: ready ? () => _open(context, (_) => const ShareFilePage()) : null,
          ),
        if (conversation)
          ShareAction(
            key: const ValueKey('share-to-text'),
            icon: AppIcons.shareText,
            label: l10n.viewShareAsText,
            busy: model.work == ShareWork.text,
            onTap: ready ? model.shareText : null,
          ),
      ],
    );
    return SharePageLayout(
      title: l10n.commonShare,
      top: top,
      preview: preview,
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ready) _Summary(onAdjust: model.scope == ShareScope.picked ? () => _pick(context, model) : null),
          if (model.error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                error,
                key: const ValueKey('share-status'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: DshColors.of(context).danger),
              ),
            ),
          const SizedBox(height: 12),
          destinations,
        ],
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.empty});

  final bool empty;

  @override
  Widget build(BuildContext context) {
    final colors = DshColors.of(context);
    return SizedBox(
      height: 240,
      child: Center(
        child: empty
            ? Text(
                context.l10n.viewShareEmpty,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.textTertiary),
              )
            : SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2, strokeCap: StrokeCap.round, color: colors.textTertiary),
              ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({this.onAdjust});

  final VoidCallback? onAdjust;
  static const height = 40.0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final model = SharePanelScope.of(context);
    final style = AppType.tabular(theme.textTheme.bodySmall!.copyWith(color: colors.textTertiary));
    final String text;
    final IconData icon;
    if (model.artifact case final a?) {
      icon = AppIcons.shareFile;
      text = [a.artifact.typeLabel, if (a.artifact.bytes case final b?) formatBytes(b)].join(' · ');
    } else {
      final counts = model.counts;
      icon = AppIcons.redacted;
      text = [
        l10n.viewShareMessageCount(counts.messages),
        if (counts.tools > 0) l10n.viewShareToolCount(counts.tools),
        if (counts.images > 0) l10n.viewImageCount(counts.images),
        l10n.viewShareRedacted,
      ].join(' · ');
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: height),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 16,
            child: model.historyLoading
                ? Padding(
                    padding: const EdgeInsets.all(2),
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      strokeCap: StrokeCap.round,
                      color: colors.textTertiary,
                    ),
                  )
                : Icon(icon, size: 16, color: colors.textTertiary),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, key: const ValueKey('share-summary'), style: style),
          ),
          if (onAdjust case final onAdjust?)
            TextButton(
              key: const ValueKey('share-adjust'),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, height),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onAdjust,
              child: Text(l10n.viewShareAdjust),
            ),
        ],
      ),
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({required this.name, this.size});

  final String name;
  final String? size;

  @override
  Widget build(BuildContext context) => SheetGroup(
    margin: EdgeInsets.zero,
    children: [
      ListPageRow(
        key: const ValueKey('share-file-row'),
        icon: AppIcons.shareFile,
        title: name,
        titleMaxLines: 2,
        subtitle: size,
      ),
    ],
  );
}

/// 「文件」: a delivered file saved to Downloads or handed to the share sheet.
class ShareFilePage extends StatelessWidget {
  const ShareFilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final model = SharePanelScope.of(context);
    final artifact = model.artifact;
    if (artifact == null) return const SizedBox.shrink();
    final name = artifact.artifact.name;
    final size = [artifact.artifact.typeLabel, if (artifact.artifact.bytes case final b?) formatBytes(b)].join(' · ');
    final progress = model.progress;
    return SharePageLayout(
      title: l10n.viewShareAsFile,
      top: [_FileTile(name: name, size: size)],
      bottom: ShareStatusBar(
        error: model.error,
        status: progress == null || model.work == null ? null : l10n.chatDownloadingPercent((progress * 100).round()),
        child: ShareActionBar(
          saveKey: const ValueKey('share-file-save'),
          shareKey: const ValueKey('share-file-send'),
          saveLabel: l10n.commonSave,
          saved: model.fileSaved,
          busy: switch (model.work) {
            ShareWork.saving => ShareActionBusy.saving,
            ShareWork.sharing => ShareActionBusy.sharing,
            _ => null,
          },
          onSave: model.saveFile,
          onShare: model.shareFile,
        ),
      ),
    );
  }
}
