import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/controls/detail_row.dart';
import '../../ui/dialogs.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';
import 'info/chat_board.dart';

/// 复刻 Telegram Desktop 宽屏右侧 306 像素可滑出聊天资料侧栏（`Info::Wrap::Side`）。
class DesktopChatInfoSidebar extends StatelessWidget {
  const DesktopChatInfoSidebar({
    required this.peer,
    required this.subtitle,
    required this.strings,
    required this.onClose,
    required this.onOpenFullInfo,
    this.board,
    super.key,
  });

  static const double width = 306;

  final Peer peer;
  final String subtitle;
  final Strings strings;
  final VoidCallback onClose, onOpenFullInfo;
  final ChatBoard? board;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final surface = palette.desktopHeader.surface;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surface,
        border: BorderDirectional(
          start: BorderSide(color: palette.divider, width: 1),
        ),
      ),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 54,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        strings(peer.type == 2 ? 'groupInfo' : 'chatProfile'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tgDesktopText(
                          15,
                          palette.desktopHeader.title,
                          semibold: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: TgButton(
                        label: strings('cancel'),
                        radius: 18,
                        padding: EdgeInsets.zero,
                        onPressed: onClose,
                        child: Center(
                          child: TgIcon(
                            'miniplayer_close',
                            size: 18,
                            color: palette.secondaryText,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ColoredBox(
              color: palette.divider,
              child: const SizedBox(height: 0.5),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                    child: Row(
                      children: [
                        TgAvatar(
                          id: peer.key,
                          name: peer.title,
                          url: peer.avatar,
                          size: 62,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                peer.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: tgDesktopText(
                                  15,
                                  palette.primaryText,
                                  semibold: true,
                                ),
                              ),
                              if (subtitle.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tgDesktopText(
                                    13,
                                    palette.secondaryText,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  ColoredBox(
                    color: palette.groupedSurface,
                    child: const SizedBox(height: 8),
                  ),
                  TgDetailRow(
                    title: peer.id,
                    subtitle: strings('cloudId'),
                    divider: true,
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: peer.id));
                      if (context.mounted) {
                        await noticeTg(context, strings, strings('copied'));
                      }
                    },
                  ),
                  if (board != null)
                    ValueListenableBuilder<Map<String, dynamic>?>(
                      valueListenable: board!,
                      builder: (context, value, _) {
                        if (value == null) return const SizedBox.shrink();
                        return TgDetailRow(
                          title: strings('chatBoard'),
                          subtitle: (value['content'] as String?) ?? '',
                          divider: true,
                          onTap: () => openChatBoard(context, strings, value),
                        );
                      },
                    ),
                  TgDetailRow(
                    title: strings(
                      peer.type == 2 ? 'groupSettings' : 'chatProfile',
                    ),
                    trailing: TgIcon(
                      'msg_arrowright',
                      size: 20,
                      color: palette.secondaryText,
                    ),
                    onTap: onOpenFullInfo,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
