import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import '../../l10n/calendar.dart';
import '../../l10n/strings.dart';
import '../../ui/list_cell.dart';
import '../../ui/load_state.dart';
import 'controller.dart';
import 'models.dart';
import 'navigation.dart';

/// 按滚动位置创建所需的对话行。`PageStorageKey` 用于恢复滚动位置。
class ChatsView extends StatelessWidget {
  const ChatsView({
    required this.controller,
    required this.strings,
    required this.onOpen,
    this.bottomPadding = HomeNavigation.clearance,
    this.selected,
    this.onDelete,
    super.key,
  });
  final HomeController controller;
  final Strings strings;
  final ValueChanged<Peer> onOpen;
  final ValueChanged<Conversation>? onDelete;
  final String? selected;
  final double bottomPadding;

  // 桌面和其他平台暂保留当天时刻、其他日期月日的格式。
  String _otherPlatformTime(DateTime d, DateTime now) {
    if (d.millisecondsSinceEpoch <= 0) return '';
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }
    return '${d.month}/${d.day}';
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      controller.conversations,
      controller.chatLoading,
      controller.chatError,
    ]),
    builder: (context, _) {
      final rows = controller.conversations.value;
      final android = defaultTargetPlatform == TargetPlatform.android;
      final use24h = android && MediaQuery.alwaysUse24HourFormatOf(context);
      final now = DateTime.now();
      return LoadState(
        strings: strings,
        loading: controller.chatLoading.value,
        error: controller.chatError.value,
        emptyLabel: 'emptyChats',
        isEmpty: rows.isEmpty,
        onRetry: () => controller.refresh(force: true),
        child: ListView.builder(
          key: const PageStorageKey('chats'),
          padding: EdgeInsets.only(bottom: bottomPadding),
          itemExtent: TgListCell.extent(context),
          findChildIndexCallback: controller.conversationIndex,
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final c = rows[i];
            return TgListCell(
              key: ValueKey(c.peer.key),
              id: c.peer.key,
              title: c.peer.title,
              subtitle: c.preview,
              avatar: c.peer.avatar,
              time: android
                  ? androidDialogDateLabel(
                      strings,
                      c.sentAt,
                      now,
                      use24h: use24h,
                    )
                  : _otherPlatformTime(c.sentAt, now),
              unread: c.unread,
              muted: c.muted,
              mentioned: c.mentioned,
              desktopKind: switch (c.peer.type) {
                2 => DesktopDialogKind.group,
                3 => DesktopDialogKind.bot,
                _ => DesktopDialogKind.person,
              },
              selected: selected == c.peer.key,
              onTap: () => onOpen(c.peer),
              onLongPress: onDelete == null ? null : () => onDelete!(c),
            );
          },
        ),
      );
    },
  );
}
