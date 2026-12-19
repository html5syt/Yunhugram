import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/desktop/desktop_chat_metrics.dart';
import '../../ui/theme/preferences.dart';
import '../../ui/theme/theme.dart';
import '../messages/bubbles/bubble_outline.dart';
import '../messages/message.dart';
import 'live_models.dart';

/// 信息流中语音/视频通话消息（contentType == 13）的 Telegram 样式气泡卡片，
/// 对齐桌面宽栏左对齐、常规气泡边距以及 Telegram 原版气泡尾尖轮廓。
class CallMessageBubble extends StatelessWidget {
  const CallMessageBubble({
    required this.message,
    required this.call,
    required this.strings,
    required this.desktop,
    required this.onJoin,
    this.group = false,
    super.key,
  });

  final ChatMessage message;
  final ChatCallInfo call;
  final Strings strings;
  final bool desktop;
  final bool group;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final prefs = TgPreferences.of(context);
    final alignLeftWide = prefs.alignMessagesLeftWide;
    final desktopColors = desktop
        ? palette.desktopBubbles(message.outgoing)
        : null;
    final colors =
        desktopColors?.bubble ??
        (message.outgoing ? palette.chat.outgoing : palette.chat.incoming);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 480.0;
        final wide =
            desktop && alignLeftWide && width >= TgDesktopChatMetrics.wideThreshold;
        final right = message.outgoing && !wide;
        final hasAvatar = desktop
            ? TgDesktopChatMetrics.usesAvatar(
                width,
                group: group,
                outgoing: message.outgoing,
                alignLeftWide: alignLeftWide,
              )
            : (group && !message.outgoing);
        final startInset = desktop
            ? TgDesktopChatMetrics.messageLeft +
                  (hasAvatar ? TgDesktopChatMetrics.avatarSkip : 0)
            : (hasAvatar ? 50.0 : 12.0);
        final endInset = desktop ? TgDesktopChatMetrics.messageLeft : 12.0;

        return Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            right ? endInset : startInset,
            4,
            right ? endInset : endInset,
            4,
          ),
          child: Align(
            alignment: right
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 204, maxWidth: 280),
              child: CustomPaint(
                painter: _CallBubbleTailPainter(
                  fill: colors.fill,
                  shadow: desktop
                      ? (desktopColors?.shadow ?? const Color(0x14000000))
                      : null,
                  outgoing: right,
                  cornerRadius: prefs.bubbleRadius.clamp(8.0, 17.0),
                ),
                child: TgButton(
                  label: '${call.title} ${call.statusText}',
                  radius: 14,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  onPressed: onJoin,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.accentText.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                        ),
                        child: SizedBox.square(
                          dimension: 40,
                          child: Center(
                            child: TgIcon(
                              call.isVideo ? 'msg_video' : 'input_mic',
                              size: 20,
                              color: palette.accentText,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              call.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tg.text(
                                14.5,
                                color: colors.text,
                                weight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    call.statusText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Tg.text(12.5, color: colors.time),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  message.time,
                                  style: Tg.text(11.5, color: colors.time),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 复用 Telegram 标准消息气泡轮廓 `bubbleOutline` 绘制带尾尖的通话气泡背景与底缘阴影。
class _CallBubbleTailPainter extends CustomPainter {
  const _CallBubbleTailPainter({
    required this.fill,
    required this.shadow,
    required this.outgoing,
    required this.cornerRadius,
  });

  final Color fill;
  final Color? shadow;
  final bool outgoing;
  final double cornerRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final path = bubbleOutline(
      rect,
      outgoing: outgoing,
      joinedAbove: false,
      joinedBelow: false,
      cornerRadius: cornerRadius,
    );
    if (shadow != null && shadow!.a > 0) {
      canvas.drawPath(
        path.shift(const Offset(0, 1.5)),
        Paint()
          ..color = shadow!
          ..isAntiAlias = true,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = fill
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_CallBubbleTailPainter old) =>
      old.fill != fill ||
      old.shadow != shadow ||
      old.outgoing != outgoing ||
      old.cornerRadius != cornerRadius;
}
