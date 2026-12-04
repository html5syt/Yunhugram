import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/menu.dart';
import '../../ui/dialogs.dart';
import 'controller.dart';
import 'edit_history_sheet.dart';
import 'forward_sheet.dart';
import 'message.dart';

/// 返回消息的单行摘要，供引用回复、编辑预览与复制文本共用。
String messagePreviewText(ChatMessage message, Strings s) {
  if (message.recalled) return s('recalled');
  if (message.media case final media?) {
    return media.name.isNotEmpty ? media.name : s(media.kind.label);
  }
  if (message.a2ui != null) return s('chatBotCard');
  final raw = message.markdown ?? message.text;
  return raw.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 组装云湖协议要求的引用摘要字符串（格式：`发送者: 摘要`）。
String buildQuotePayload(ChatMessage message, Strings s) {
  final snippet = messagePreviewText(message, s);
  final trimmed = snippet.length > 120 ? '${snippet.substring(0, 120)}…' : snippet;
  return message.sender.isEmpty ? trimmed : '${message.sender}: $trimmed';
}

/// 在长按或桌面右键位置弹出 Telegram 风格消息操作菜单（回复、复制、编辑、撤回、删除）。
Future<void> showMessageContextMenu({
  required BuildContext context,
  required Offset globalPosition,
  required Strings strings,
  required MessageController model,
  required ChatMessage message,
  required ValueChanged<ChatMessage> onReply,
  required ValueChanged<ChatMessage> onEdit,
  ValueChanged<ChatMessage>? onSelect,
  bool canRecall = false,
}) async {
  if (message.recalled) return;
  final copyable = (message.markdown ?? message.text).trim();
  final editable =
      message.outgoing &&
      message.media == null &&
      message.a2ui == null &&
      message.markdown == null &&
      message.text.trim().isNotEmpty;
  final items = <TgMenuItem>[
    TgMenuItem('reply', strings('reply'), 'msg_arrow_forward'),
    TgMenuItem('forward', strings('forward'), 'msg_arrow_forward'),
    if (onSelect != null)
      TgMenuItem('select', strings('selectMessage'), 'ic_ab_done'),
    if (copyable.isNotEmpty)
      TgMenuItem('copy', strings('copy'), 'menu_copy_s'),
    if (editable) TgMenuItem('edit', strings('edit'), 'msg_edit'),
    if (message.edited)
      TgMenuItem('editHistory', strings('editHistory'), 'msg_edit'),
    if (canRecall || message.outgoing)
      TgMenuItem(
        'recall',
        strings('recall'),
        'msg_delete',
        destructive: true,
        groupStart: true,
      ),
    TgMenuItem(
      'delete',
      strings('delete'),
      'msg_delete',
      destructive: true,
      groupStart: !(canRecall || message.outgoing),
    ),
  ];
  final action = await showTgMenu(
    context,
    items,
    label: strings('more'),
    position: globalPosition,
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'reply':
      onReply(message);
    case 'select':
      onSelect?.call(message);
    case 'forward':
      await showForwardSheet(
        context: context,
        strings: strings,
        model: model,
        message: message,
      );
    case 'copy':
      await Clipboard.setData(ClipboardData(text: copyable));
    case 'edit':
      onEdit(message);
    case 'editHistory':
      await showEditHistorySheet(
        context: context,
        strings: strings,
        model: model,
        message: message,
      );
    case 'recall':
      if (!await confirmTg(
            context,
            strings,
            strings('recall'),
            strings('recallConfirm'),
            action: 'recall',
          ) ||
          !context.mounted) {
        return;
      }
      try {
        await model.recall(message);
      } on ClientError catch (e) {
        if (context.mounted) await noticeTg(context, strings, e.message);
      }
    case 'delete':
      if (!await confirmTg(
            context,
            strings,
            strings('delete'),
            strings('deleteMessageConfirm'),
            action: 'delete',
          ) ||
          !context.mounted) {
        return;
      }
      try {
        await model.deleteForMe(message);
      } on ClientError catch (e) {
        if (context.mounted) await noticeTg(context, strings, e.message);
      }
  }
}
