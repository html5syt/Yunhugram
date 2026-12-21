import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/menu.dart';
import '../../ui/dialogs.dart';
import '../../ui/toast.dart';
import 'a2ui/page.dart';
import 'emoji/sticker_pack_sheet.dart';
import 'attachment_kind.dart';
import 'bubbles/chat_markdown.dart';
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

/// 全屏查看任意一条消息：媒体消息进入全屏媒体查看器，表单卡片进入卡片页，文本/Markdown/HTML 进入全屏阅读页。
Future<void> openMessageFullscreen({
  required BuildContext context,
  required Strings strings,
  required ChatMessage message,
  MessageController? model,
}) async {
  final media = message.media;
  if (media != null && media.uri != null) {
    if (media.kind == ChatAttachmentKind.video) {
      await openChatVideo(context, strings, media, details: (sender: message.sender, sentAt: message.sentAt));
      return;
    }
    if (media.kind == ChatAttachmentKind.image ||
        media.kind == ChatAttachmentKind.file) {
      await openChatMedia(
        context,
        strings,
        media,
        details: (sender: message.sender, sentAt: message.sentAt),
      );
      return;
    }
  }
  if (message.a2ui != null && model != null) {
    await openA2ui(context, strings, model, message);
    return;
  }
  final ChatDocumentFormat format;
  final String source;
  if (message.markdown != null) {
    format = ChatDocumentFormat.markdown;
    source = message.markdown!;
  } else if (message.html != null) {
    format = ChatDocumentFormat.html;
    source = message.html!;
  } else {
    format = ChatDocumentFormat.text;
    source = message.text.isNotEmpty
        ? message.text
        : messagePreviewText(message, strings);
  }
  final stamp =
      '${message.sentAt.year}-${message.sentAt.month.toString().padLeft(2, '0')}-${message.sentAt.day.toString().padLeft(2, '0')} ${message.time}';
  await openChatDocument(
    context,
    strings,
    strings(
      message.a2ui != null
          ? 'fullScreenViewA2ui'
          : (message.html != null ? 'fullScreenViewHtml' : 'fullScreenView'),
    ),
    source,
    format: format,
    author: message.sender,
    subtitle: stamp,
  );
}

/// 在长按或桌面右键位置弹出 Telegram 风格消息操作菜单（回复、转发、全屏查看、复制、链接、另存为、编辑、选择、撤回、删除）。
Future<void> showMessageContextMenu({
  required BuildContext context,
  required Offset globalPosition,
  required Strings strings,
  required MessageController model,
  required ChatMessage message,
  required ValueChanged<ChatMessage> onReply,
  required ValueChanged<ChatMessage> onEdit,
  ValueChanged<ChatMessage>? onSelect,
  ValueChanged<ChatMessage>? onSelectRange,
  bool canRecall = false,
}) async {
  if (message.recalled) return;
  final copyable = (message.markdown ?? message.html ?? message.text).trim();
  final firstLink = _urlPattern.firstMatch(copyable)?.group(0);
  final media = message.media;
  final hasMediaUri = media?.uri != null;
  final editable =
      message.outgoing &&
      media == null &&
      message.a2ui == null &&
      message.markdown == null &&
      message.html == null &&
      message.text.trim().isNotEmpty;
  final items = <TgMenuItem>[
    TgMenuItem(
      'reply',
      strings('reply'),
      'msg_arrow_forward',
      glyph: TgMenuGlyph.reply,
    ),
    TgMenuItem(
      'forward',
      strings('forward'),
      'msg_arrow_forward',
      glyph: TgMenuGlyph.forward,
    ),
    TgMenuItem(
      'fullScreenView',
      strings(
        message.a2ui != null
            ? 'fullScreenViewA2ui'
            : (message.html != null ? 'fullScreenViewHtml' : 'fullScreenView'),
      ),
      'msg_viewchats',
      glyph: TgMenuGlyph.fullscreen,
    ),
    if (editable) TgMenuItem('edit', strings('edit'), 'msg_edit'),
    if (message.edited)
      TgMenuItem('editHistory', strings('editHistory'), 'msg_edit'),
    if (copyable.isNotEmpty)
      TgMenuItem('copy', strings('copy'), 'menu_copy_s'),
    if (firstLink != null)
      TgMenuItem('copyLink', strings('copyLink'), 'bot_link'),
    if (hasMediaUri) ...[
      TgMenuItem('openMedia', strings('openMedia'), 'msg_gallery'),
      if (message.sticker != null && message.sticker!.packId > 0)
        TgMenuItem(
          'viewStickerPack',
          strings('stickerPackView'),
          'msg_search',
        ),
      if (media?.kind == ChatAttachmentKind.image)
        TgMenuItem(
          'addExpression',
          strings('addToExpressions'),
          'msg_premium_prolfilestar',
        ),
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
        glyph: TgMenuGlyph.select,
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
    case 'fullScreenView':
      await openMessageFullscreen(
        context: context,
        strings: strings,
        message: message,
        model: model,
      );
    case 'select':
      onSelect?.call(message);
    case 'selectRange':
      onSelectRange?.call(message);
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
        if (context.mounted) showTgToast(context, strings('copied'));
      }
    case 'openMedia':
      if (media != null && media.uri != null) {
        if (media.kind == ChatAttachmentKind.video) {
          await openChatVideo(context, strings, media, details: (sender: message.sender, sentAt: message.sentAt));
        } else {
          await openChatMedia(
            context,
            strings,
            media,
            details: (sender: message.sender, sentAt: message.sentAt),
          );
        }
      }
    case 'viewStickerPack':
      if (message.sticker != null && message.sticker!.packId > 0) {
        await showStickerPackSheet(
          context,
          client: model.client,
          strings: strings,
          packId: message.sticker!.packId,
          onPickSticker: (pick) => model.sendSticker(
            image: pick.key,
            expressionId: pick.expressionId,
            stickerItemId: pick.itemId,
            stickerPackId: pick.packId,
          ),
        );
      }
    case 'addExpression':
      if (media != null && media.uri != null) {
        try {
          await model.client.request('addExpression', {
            'url': media.uri!.toString(),
          });
          if (context.mounted) {
            showTgToast(context, strings('addedToExpressions'));
          }
        } on ClientError catch (e) {
          if (context.mounted) showTgToast(context, e.message, error: true);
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
            showTgToast(context, strings('saved'));
          }
        } catch (_) {
          if (context.mounted) {
            showTgToast(context, strings('failed'), error: true);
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
        if (context.mounted) showTgToast(context, e.message, error: true);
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
        if (context.mounted) showTgToast(context, e.message, error: true);
      }
  }
}
