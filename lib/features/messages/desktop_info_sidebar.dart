import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/controls/detail_row.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';
import 'info/chat_board.dart';
import 'info/shared_media_section.dart';
import 'message.dart';
import '../../ui/toast.dart';

/// 复刻 Telegram Desktop 宽屏右侧 324 像素可滑出聊天资料侧栏（`Info::Wrap::Side`）。
class DesktopChatInfoSidebar extends StatelessWidget {
  const DesktopChatInfoSidebar({
    required this.peer,
    required this.subtitle,
    required this.strings,
    required this.onClose,
    required this.onOpenFullInfo,
    this.description = '',
    this.board,
    this.client,
    this.messages = const [],
    this.onOpenMembers,
    this.onInvite,
    this.onOpenBots,
    this.onOpenTags,
    this.onOpenBoards,
    this.onOpenGroupSettings,
    super.key,
  });

  static const double width = 324;

  final Peer peer;
  final String subtitle, description;
  final Strings strings;
  final VoidCallback onClose, onOpenFullInfo;
  final VoidCallback? onOpenMembers, onInvite, onOpenBots, onOpenTags, onOpenBoards, onOpenGroupSettings;
  final ChatBoard? board;
  final CoreClient? client;
  final List<ChatMessage> messages;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final surface = palette.desktopHeader.surface;
    final isGroup = peer.type == 2;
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
                        strings(isGroup ? 'groupInfo' : 'chatProfile'),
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
              color: palette.desktopHeader.shadow,
              child: const SizedBox(height: 1),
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
                  if (description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                      child: Text(
                        description,
                        style: tgDesktopText(
                          13.5,
                          palette.primaryText,
                          height: 1.45,
                        ),
                        strutStyle: const StrutStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          forceStrutHeight: true,
                        ),
                      ),
                    ),
                  ColoredBox(
                    color: palette.groupedSurface,
                    child: const SizedBox(height: 8),
                  ),
                  TgDetailRow(
                    title: peer.id,
                    subtitle: strings(
                      peer.type == 2
                          ? 'groupId'
                          : (peer.type == 3 ? 'botId' : 'accountId'),
                    ),
                    divider: true,
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: peer.id));
                      if (context.mounted) {
                        showTgToast(context, strings('copied'));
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
                          leading: TgIcon(
                            'msg_pin',
                            size: 20,
                            color: palette.secondaryText,
                          ),
                          divider: true,
                          onTap: () {
                            if (onOpenBoards != null) {
                              onOpenBoards!();
                            } else {
                              openChatBoardsPage(
                                context,
                                strings,
                                board!.boards.isNotEmpty ? board!.boards : [value],
                                groupTitle: peer.title,
                                onSelectBoard: board!.selectBoard,
                              );
                            }
                          },
                        );
                      },
                    ),
                  if (isGroup && onOpenMembers != null)
                    TgDetailRow(
                      title: strings('groupMembers'),
                      leading: TgIcon(
                        'msg_groups',
                        size: 20,
                        color: palette.secondaryText,
                      ),
                      divider: true,
                      onTap: onOpenMembers,
                    ),
                  if (isGroup && onInvite != null)
                    TgDetailRow(
                      title: strings('inviteToGroup'),
                      leading: TgIcon(
                        'msg_contact_add',
                        size: 20,
                        color: palette.secondaryText,
                      ),
                      divider: true,
                      onTap: onInvite,
                    ),
                  if (isGroup && onOpenBots != null)
                    TgDetailRow(
                      title: strings('groupBots'),
                      leading: TgIcon(
                        'msg_addbot',
                        size: 20,
                        color: palette.secondaryText,
                      ),
                      divider: true,
                      onTap: onOpenBots,
                    ),
                  if (isGroup && onOpenTags != null)
                    TgDetailRow(
                      title: strings('manageGroupTags'),
                      leading: CustomPaint(
                        size: const Size.square(20),
                        painter: _TagIconPainter(palette.secondaryText),
                      ),
                      divider: true,
                      onTap: onOpenTags,
                    ),
                  TgDetailRow(
                    title: strings(
                      isGroup && onOpenGroupSettings != null
                          ? 'groupSettings'
                          : (isGroup ? 'groupInfo' : 'chatProfile'),
                    ),
                    leading: TgIcon(
                      isGroup && onOpenGroupSettings != null
                          ? 'msg_settings'
                          : 'msg_openprofile',
                      size: 20,
                      color: palette.secondaryText,
                    ),
                    trailing: TgIcon(
                      'msg_arrowright',
                      size: 20,
                      color: palette.secondaryText,
                    ),
                    onTap: (isGroup && onOpenGroupSettings != null)
                        ? onOpenGroupSettings!
                        : onOpenFullInfo,
                  ),
                  if (messages.isNotEmpty || client != null) ...[
                    ColoredBox(
                      color: palette.groupedSurface,
                      child: const SizedBox(height: 8),
                    ),
                    SharedMediaSection(
                      messages: messages,
                      strings: strings,
                      client: client,
                      peer: peer,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TagIconPainter extends CustomPainter {
  const _TagIconPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(4.5, 4.5)
      ..lineTo(11.8, 4.5)
      ..lineTo(19.5, 12.2)
      ..lineTo(12.2, 19.5)
      ..lineTo(4.5, 11.8)
      ..close();
    canvas.drawPath(path, stroke);
    canvas.drawCircle(
      const Offset(8.5, 8.5),
      1.4,
      Paint()
        ..isAntiAlias = true
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_TagIconPainter old) => old.color != color;
}
