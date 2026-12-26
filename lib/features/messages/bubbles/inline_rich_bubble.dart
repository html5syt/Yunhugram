import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/desktop/desktop_chat_metrics.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/theme/preferences.dart';
import '../../../ui/theme/theme.dart';
import '../a2ui/a2ui_surface_view.dart';
import '../a2ui/inline_cache.dart';
import '../controller.dart';
import '../info/group_roles.dart';
import '../message.dart';
import 'chat_html_view.dart';
import 'desktop_bubble_tail.dart';
import 'inline_rich_chrome.dart';

/// 在聊天气泡内直接完整渲染 A2UI 交互卡片与 HTML 富文本消息：
/// - 复用 Telegram 桌面端与移动端的气泡尺寸、头像留白、连组圆角、尾尖与阴影；
/// - 独立 RepaintBoundary 局部重绘隔离，交互展开或点击不触发整屏列表重绘；
/// - 绝不在卡片右上角叠加额外全屏按钮，超长内容仍可通过消息菜单「全屏查看消息」浏览。
class InlineRichMessageBubble extends StatelessWidget {
  const InlineRichMessageBubble({
    required this.message,
    required this.model,
    required this.strings,
    required this.group,
    required this.desktop,
    this.desktopTime,
    this.tail,
    this.senderRole = '',
    this.senderRoleKind = GroupRoleKind.none,
    this.senderRoleColor,
    this.joinAbove = false,
    this.joinBelow = false,
    this.forceAlignLeft = false,
    this.selected = false,
    this.selectionMode = false,
    this.onToggleSelect,
    this.onContextMenu,
    this.onQuoteTap,
    this.onRole,
    this.onTapEdited,
    super.key,
  });

  final ChatMessage message;
  final MessageController model;
  final Strings strings;
  final bool group;
  final bool desktop;
  final String? desktopTime;
  final DesktopBubbleTail? tail;
  final String senderRole;
  final GroupRoleKind senderRoleKind;
  final Color? senderRoleColor;
  final bool joinAbove;
  final bool joinBelow;
  final bool forceAlignLeft;
  final bool selected;
  final bool selectionMode;
  final VoidCallback? onToggleSelect;
  final ValueChanged<Offset>? onContextMenu;
  final VoidCallback? onQuoteTap;
  final VoidCallback? onRole;
  final VoidCallback? onTapEdited;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final prefs = TgPreferences.of(context);
    final dark = palette.brightness == Brightness.dark;
    final desktopColors = desktop
        ? palette.desktopBubbles(message.outgoing)
        : null;
    final colors =
        desktopColors?.bubble ??
        (message.outgoing ? palette.chat.outgoing : palette.chat.incoming);
    final preserveRecalled = message.recalled && prefs.antiRecall;
    final baseTime = desktopTime ?? message.time;
    final timeLabel = preserveRecalled
        ? '${strings('recalledTag')} $baseTime'
        : message.edited && !message.recalled
        ? '${strings('edited')} $baseTime'
        : baseTime;
    final showSender =
        group && !message.outgoing && !joinAbove && message.sender.isNotEmpty;
    final senderColor = desktop
        ? palette.desktopSenderColor(message.senderId)
        : palette.accentText;
    final dimmedColor = desktop ? colors.time : palette.secondaryText;
    final bodyFontSize = desktop
        ? math.max(11.0, prefs.messageTextSize - 3.0)
        : prefs.messageTextSize;
    final timeStyle = desktop
        ? tgDesktopText(13, colors.time)
        : Tg.text(12, color: colors.time);

    final isA2ui = message.a2ui != null;
    final Widget body;
    if (isA2ui) {
      final docs = A2uiInlineParseCache.resolve(message.id, message.a2ui!);
      if (docs.isEmpty) {
        body = Text(
          strings('chatBotCardUnsupported'),
          style: Tg.text(bodyFontSize, color: colors.text),
        );
      } else {
        body = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < docs.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              A2uiSurfaceView(
                key: ValueKey('inline_a2ui_${message.id}_${docs[i].id}'),
                surface: docs[i].surface,
                s: strings,
                submit: (name, componentId, values) => model.submitA2ui(
                  message,
                  docs[i].id,
                  name,
                  componentId,
                  values,
                ),
              ),
            ],
          ],
        );
      }
    } else {
      body = ChatHtmlRichView(
        key: ValueKey('inline_html_${message.id}'),
        source: message.html ?? '',
        strings: strings,
        inline: true,
        baseFontSize: bodyFontSize,
        baseTextColor: colors.text,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        final bool right;
        final double leftInset;
        final double rightInset;
        final double topMargin;
        final double bottomMargin;
        final double maxBubbleW;

        if (desktop) {
          const left = TgDesktopChatMetrics.messageLeft;
          const avatarSkip = TgDesktopChatMetrics.avatarSkip;
          final wide =
              forceAlignLeft ||
              (prefs.alignMessagesLeftWide &&
                  availW >= TgDesktopChatMetrics.wideThreshold);
          right = message.outgoing && !wide;
          final hasAvatar =
              wide ||
              TgDesktopChatMetrics.usesAvatar(
                availW,
                group: group,
                outgoing: message.outgoing,
                alignLeftWide: prefs.alignMessagesLeftWide,
              );
          final available = math.max(0.0, availW - left - (left + avatarSkip));
          maxBubbleW = math.min(
            available,
            TgDesktopChatMetrics.messageMaxWidth,
          );
          leftInset = right ? left : left + (hasAvatar ? avatarSkip : 0.0);
          rightInset = left;
          topMargin = TgDesktopChatMetrics.messageTop(joinAbove);
          bottomMargin = TgDesktopChatMetrics.messageBottom;
        } else {
          final groupAvatarInset = group && !message.outgoing ? 42.0 : 0.0;
          final maxText = math.max(
            0.0,
            math.min(
              availW - 40.0 - groupAvatarInset,
              availW * 0.84 - 22.0 - groupAvatarInset,
            ),
          );
          maxBubbleW = math.min(availW, maxText + 22.0);
          right = message.outgoing;
          leftInset = right
              ? 12.0
              : (groupAvatarInset > 0 ? 8.0 + groupAvatarInset : 12.0);
          rightInset = 12.0;
          topMargin = joinAbove ? 1.0 : 3.0;
          bottomMargin = joinBelow ? 1.0 : 3.0;
        }

        final bubbleBox = RepaintBoundary(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: math.min(140.0, maxBubbleW),
              maxWidth: maxBubbleW,
            ),
            child: CustomPaint(
              painter: InlineBubbleBackgroundPainter(
                desktop: desktop,
                outgoing: message.outgoing,
                right: right,
                joinAbove: joinAbove,
                joinBelow: joinBelow,
                cornerRadius: prefs.bubbleRadius,
                colors: colors,
                dark: dark,
                recalled: preserveRecalled,
                recalledBorder: palette.errorText,
                desktopShadow: desktopColors?.shadow,
                tail: desktop ? tail : null,
              ),
              child: Padding(
                padding: desktop
                    ? const EdgeInsets.fromLTRB(11, 8, 11, 5)
                    : const EdgeInsets.fromLTRB(11, 7, 11, 5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showSender)
                      InlineBubbleHeader(
                        sender: message.sender,
                        senderColor: senderColor,
                        desktop: desktop,
                        role: joinAbove ? '' : senderRole,
                        roleKind: joinAbove
                            ? GroupRoleKind.none
                            : senderRoleKind,
                        dimmedColor: dimmedColor,
                        roleColor: senderRoleColor,
                        onRole: onRole,
                      ),
                    if (message.quoteText.isNotEmpty)
                      InlineBubbleQuote(
                        quoteText: message.quoteText,
                        outgoing: message.outgoing,
                        accentColor: senderColor,
                        textColor: colors.text,
                        onTap: onQuoteTap,
                      ),
                    body,
                    const SizedBox(height: 2),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: GestureDetector(
                        onTap: onTapEdited,
                        child: Text(timeLabel, style: timeStyle),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        Widget rowContent = Padding(
          padding: EdgeInsets.fromLTRB(
            leftInset,
            topMargin,
            rightInset,
            bottomMargin,
          ),
          child: Align(
            alignment: right
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: bubbleBox,
          ),
        );

        if (selectionMode) {
          rowContent = Stack(
            alignment: Alignment.center,
            children: [
              rowContent,
              Positioned(
                left: message.outgoing ? 9.5 : null,
                right: message.outgoing ? null : 9.5,
                child: InlineBubbleSelectionCheck(
                  selected: selected,
                  accentColor: senderColor,
                  dimmedColor: dimmedColor,
                ),
              ),
            ],
          );
        }

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: selectionMode ? onToggleSelect : null,
          onSecondaryTapUp: onContextMenu == null
              ? null
              : (d) => onContextMenu!(d.globalPosition),
          onLongPressStart: onContextMenu == null
              ? null
              : (d) => onContextMenu!(d.globalPosition),
          child: ColoredBox(
            color: selected
                ? senderColor.withValues(alpha: 0.16)
                : const Color(0x00000000),
            child: rowContent,
          ),
        );
      },
    );
  }
}
