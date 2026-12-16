import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../ui/controls/list_cell.dart';
import 'models.dart';

/// 会话列表和搜索结果共用头像、群聊标记和未读状态的绘制。
TgListCell homeConversationCell(
  Conversation conversation, {
  required String time,
  required VoidCallback onTap,
  bool selected = false,
  bool pinned = false,
  String draftPrefix = '',
  String? draftPreview,
  ValueListenable<String?>? keyboardSelection,
  VoidCallback? onLongPress,
  void Function(BuildContext anchor, Offset? position)? onContextMenu,
}) => TgListCell(
  key: ValueKey(conversation.peer.key),
  id: conversation.peer.key,
  title: conversation.peer.title,
  subtitle: draftPreview ?? conversation.preview,
  draftPrefix: draftPrefix,
  avatar: conversation.peer.avatar,
  time: time,
  unread: conversation.unread,
  muted: conversation.muted,
  mentioned: conversation.mentioned,
  pinned: pinned,
  desktopKind: desktopKindOf(conversation.peer),
  selected: selected,
  keyboardSelection: keyboardSelection,
  onTap: onTap,
  onLongPress: onLongPress,
  onContextMenu: onContextMenu,
);

DesktopDialogKind desktopKindOf(Peer peer) => switch (peer.type) {
  2 => DesktopDialogKind.group,
  3 => DesktopDialogKind.bot,
  _ => DesktopDialogKind.person,
};
