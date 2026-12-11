import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/menu.dart';
import '../../ui/dialogs.dart';
import 'attachment_kind.dart';
import 'controller.dart';
import 'edit_history_sheet.dart';
import 'forward_sheet.dart';
import 'media/export.dart';
import 'media/page.dart';
import 'media/transfer.dart';
import 'message.dart';
import 'video/viewer.dart';

final _urlPattern = RegExp(r'https?://[^\s<>()\[\]"]+');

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
  final trimmed = snippet.length > 120
      ? '${snippet.substring(0, 120)}…'
      : snippet;
  return message.sender.isEmpty ? trimmed : '${message.sender}: $trimmed';
}

/// 在长按或桌面右键位置弹出 Telegram 风格消息操作菜单（回复、转发、复制、链接、另存为、编辑、选择、撤回、删除）。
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
  final firstLink = _urlPattern.firstMatch(copyable)?.group(0);
  final media = message.media;
  final hasMediaUri = media?.uri != null;
  final editable =
      message.outgoing &&
      media == null &&
      message.a2ui == null &&
      message.markdown == null &&
      message.text.trim().isNotEmpty;
  final items = <TgMenuItem>[
    TgMenuItem('reply', strings('reply'), 'msg_arrow_forward'),
    TgMenuItem('forward', strings('forward'), 'msg_arrow_forward'),
    if (editable) TgMenuItem('edit', strings('edit'), 'msg_edit'),
    if (message.edited)
      TgMenuItem('editHistory', strings('editHistory'), 'msg_edit'),
    if (copyable.isNotEmpty)
      TgMenuItem('copy', strings('copy'), 'menu_copy_s'),
    if (firstLink != null)
      TgMenuItem('copyLink', strings('copyLink'), 'bot_link'),
    if (hasMediaUri) ...[
      TgMenuItem('openMedia', strings('openMedia'), 'msg_gallery'),
      TgMenuItem(
        'saveAs',
        strings('saveAs'),
        'msg_download',
        desktopIcon: 'desktop_media_download',
      ),
    ],
    if (onSelect != null)
      TgMenuItem(
        'select',
        strings('selectMessage'),
        'ic_ab_done',
        groupStart: true,
      ),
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
    case 'copyLink':
      if (firstLink != null) {
        await Clipboard.setData(ClipboardData(text: firstLink));
        if (context.mounted) await noticeTg(context, strings, strings('copied'));
      }
    case 'openMedia':
      if (media != null && media.uri != null) {
        if (media.kind == ChatAttachmentKind.video) {
          await openChatVideo(context, strings, media);
        } else {
          await openChatMedia(
            context,
            strings,
            media,
            details: (sender: message.sender, sentAt: message.sentAt),
          );
        }
      }
    case 'saveAs':
      if (media != null && media.uri != null) {
        final transfer = ChatMediaTransfer();
        try {
          final saved = await exportChatMedia(
            transfer,
            media,
            Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
            (_) {},
            toGallery:
                media.kind == ChatAttachmentKind.image ||
                media.kind == ChatAttachmentKind.video,
          );
          if (saved != null && context.mounted) {
            await noticeTg(context, strings, strings('saved'));
          }
        } catch (_) {
          if (context.mounted) {
            await noticeTg(context, strings, strings('failed'));
          }
        } finally {
          transfer.close();
        }
      }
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
