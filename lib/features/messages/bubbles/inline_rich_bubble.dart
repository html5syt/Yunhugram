import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/theme/preferences.dart';
import '../../../ui/theme/theme.dart';
import '../a2ui/a2ui_surface_view.dart';
import '../a2ui/inline_cache.dart';
import '../controller.dart';
import '../info/group_roles.dart';
import '../message.dart';
import 'chat_html_view.dart';

/// 在聊天气泡内直接完整渲染 A2UI 交互卡片与 HTML 富文本消息：
/// - 独立 RepaintBoundary 局部重绘隔离，交互展开/点击不触发整屏消息列表重绘；
/// - 绝不在卡片右上角叠加额外全屏按钮，保持消息内容原貌（超长内容仍可通过消息菜单「全屏查看消息」浏览）。
class InlineRichMessageBubble extends StatelessWidget {
  const InlineRichMessageBubble({
    required this.message,
    required this.model,
    required this.strings,
    required this.group,
    required this.desktop,
    this.desktopTime,
    this.senderRole = '',
    this.senderRoleKind = GroupRoleKind.none,
    this.senderRoleColor,
    this.joinAbove = false,
    this.selected = false,
    this.selectionMode = false,
    this.onToggleSelect,
    this.onContextMenu,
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
  final String senderRole;
  final GroupRoleKind senderRoleKind;
  final Color? senderRoleColor;
  final bool joinAbove;
  final bool selected;
  final bool selectionMode;
  final VoidCallback? onToggleSelect;
  final ValueChanged<Offset>? onContextMenu;
  final VoidCallback? onRole;
  final VoidCallback? onTapEdited;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final prefs = TgPreferences.of(context);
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
    final radius = prefs.bubbleRadius.clamp(6.0, 20.0);

    final isA2ui = message.a2ui != null;
    final Widget body;
    if (isA2ui) {
      final docs = A2uiInlineParseCache.resolve(message.id, message.a2ui!);
      if (docs.isEmpty) {
        body = Text(
          strings('chatBotCardUnsupported'),
          style: Tg.text(14.5, color: colors.text),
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
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final alignLeft =
            !message.outgoing ||
            (desktop && prefs.alignMessagesLeftWide && availW >= 840);
        final leftInset = (!desktop && group && !message.outgoing) ? 48.0 : 12.0;
        final rightInset = 12.0;
        final maxBubbleW = math.min(
          desktop ? 520.0 : availW - leftInset - rightInset - 28.0,
          math.max(240.0, availW - leftInset - rightInset),
        );

        final bubbleBox = RepaintBoundary(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: math.min(220.0, maxBubbleW),
              maxWidth: maxBubbleW,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.fill,
                borderRadius: BorderRadius.circular(radius),
                border: preserveRecalled
                    ? Border.all(color: palette.errorText, width: 1.4)
                    : Border.all(
                        color: palette.divider.withValues(alpha: 0.45),
                        width: 0.6,
                      ),
                boxShadow: desktopColors?.shadow == null
                    ? null
                    : [
                        BoxShadow(
                          color: desktopColors!.shadow,
                          blurRadius: 2,
                          offset: const Offset(0, 1),
                        ),
                      ],
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 7),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showSender)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                message.sender,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tg.text(
                                  13.5,
                                  color: senderColor,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (!joinAbove && senderRole.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              GestureDetector(
                                onTap: onRole,
                                child: Text(
                                  senderRole,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Tg.text(
                                    11.5,
                                    color:
                                        senderRoleColor ??
                                        (senderRoleKind == GroupRoleKind.owner ||
                                                senderRoleKind ==
                                                    GroupRoleKind.admin
                                            ? palette.accentText
                                            : palette.secondaryText),
                                    weight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    body,
                    const SizedBox(height: 6),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: GestureDetector(
                        onTap: onTapEdited,
                        child: Text(
                          timeLabel,
                          style: Tg.text(
                            11.5,
                            color: desktop ? colors.time : palette.secondaryText,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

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
                ? palette.accentText.withValues(alpha: 0.14)
                : const Color(0x00000000),
            child: Padding(
              padding: EdgeInsets.fromLTRB(leftInset, 3, rightInset, 3),
              child: Align(
                alignment: alignLeft
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                child: bubbleBox,
              ),
            ),
          ),
        );
      },
    );
  }
}
