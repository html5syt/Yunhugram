import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/menu_glyphs.dart';
import '../../ui/motion.dart';
import '../../ui/theme/theme.dart';
import 'bubbles/bubble_markdown.dart';
import 'message.dart';
import 'message_menu.dart';

/// 复刻 Telegram 输入栏上方的回复与编辑预览条，支持平滑展开、点击关闭。
class ComposerContextBanner extends StatelessWidget {
  const ComposerContextBanner({
    required this.strings,
    required this.desktop,
    required this.onCancel,
    this.replyTo,
    this.editing,
    super.key,
  });

  final Strings strings;
  final bool desktop;
  final ChatMessage? replyTo;
  final ChatMessage? editing;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final target = editing ?? replyTo;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TgMotion.control;
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: TgMotion.easeOutQuint,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.bottomCenter,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: target == null
          ? const SizedBox.shrink(key: ValueKey('no_banner'))
          : _BannerBody(
              key: ValueKey('${editing != null ? 'edit' : 'reply'}_${target.id}'),
              isEdit: editing != null,
              title: editing != null
                  ? strings('editMessage')
                  : target.sender.isEmpty
                  ? strings('reply')
                  : strings('replyTo').replaceFirst('{name}', target.sender),
              snippet: messagePreviewText(target, strings),
              closeLabel: strings('cancel'),
              desktop: desktop,
              onCancel: onCancel,
            ),
    );
  }
}

class _BannerBody extends StatelessWidget {
  const _BannerBody({
    required this.isEdit,
    required this.title,
    required this.snippet,
    required this.closeLabel,
    required this.desktop,
    required this.onCancel,
    super.key,
  });

  final bool isEdit, desktop;
  final String title, snippet, closeLabel;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final surface = desktop
        ? palette.desktopComposer.surface
        : palette.chat.composer.glass.solid;
    final accent = palette.accentText;
    final content = SizedBox(
      height: 48,
      child: Row(
        children: [
          const SizedBox(width: 12),
          if (isEdit)
            TgIcon('msg_edit', size: 20, color: accent)
          else
            TgMenuGlyphIcon(TgMenuGlyph.reply, size: 20, color: accent),
          const SizedBox(width: 12),
          Container(
            width: 2,
            height: 30,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tg.text(13, color: accent, weight: FontWeight.w600),
                ),
                const SizedBox(height: 1),
                Text.rich(
                  buildInlineMarkdownSpan(
                    snippet,
                    Tg.text(13, color: palette.secondaryText),
                    linkColor: accent,
                    codeBackground: palette.secondaryText.withValues(alpha: 0.12),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(
            width: 44,
            height: 48,
            child: TgButton(
              label: closeLabel,
              padding: EdgeInsets.zero,
              onPressed: onCancel,
              child: Center(
                child: TgIcon(
                  'miniplayer_close',
                  size: 20,
                  color: palette.secondaryText,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (desktop) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: surface,
          border: Border(top: BorderSide(color: palette.divider, width: 0.5)),
        ),
        child: content,
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surface.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(
              color: Color(0x18000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: content,
      ),
    );
  }
}
