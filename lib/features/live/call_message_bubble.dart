import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import '../messages/message.dart';
import 'live_models.dart';

/// 信息流中语音/视频通话消息（contentType == 13）的 Telegram 样式气泡卡片，点击直接跳转对应通话界面。
class CallMessageBubble extends StatelessWidget {
  const CallMessageBubble({
    required this.message,
    required this.call,
    required this.strings,
    required this.desktop,
    required this.onJoin,
    super.key,
  });

  final ChatMessage message;
  final ChatCallInfo call;
  final Strings strings;
  final bool desktop;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final desktopColors = desktop
        ? palette.desktopBubbles(message.outgoing)
        : null;
    final colors =
        desktopColors?.bubble ??
        (message.outgoing ? palette.chat.outgoing : palette.chat.incoming);
    final align = message.outgoing
        ? AlignmentDirectional.centerEnd
        : AlignmentDirectional.centerStart;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: desktop ? 16 : 10,
        vertical: 4,
      ),
      child: Align(
        alignment: align,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 204, maxWidth: 280),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.fill,
              borderRadius: BorderRadius.circular(14),
              boxShadow: desktop
                  ? [
                      BoxShadow(
                        color: desktopColors?.shadow ?? const Color(0x14000000),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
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
                                style: Tg.text(12, color: colors.time),
                              ),
                            ),
                            const SizedBox(width: 10),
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
  }
}
