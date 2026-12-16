import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/dialogs.dart';
import 'a2ui/page.dart';
import 'attachment_kind.dart';
import 'bubbles/bubble_markdown.dart';
import 'bubbles/chat_markdown.dart';
import 'controller.dart';
import 'bubbles/inline_action.dart';
import 'message.dart';
import 'media/page.dart';
import 'video/viewer.dart';

/// 汇总单条消息下方展示的内联按钮行，包含机器人按钮、媒体与文档操作。
List<List<InlineAction>> messageActions(
  ChatMessage message,
  Strings s, {
  bool playing = false,
}) {
  if (message.recalled) return const [];
  final rows = parseInlineActions(message.buttons);
  final card = message.a2ui != null;
  if (message.media?.uri != null) {
    return rows;
  }
  final isHtml = message.html != null;
  final longMarkdown =
      message.markdown != null && isLongMarkdownDocument(message.markdown!);
  if (!card && !isHtml && !longMarkdown) return rows;
  return [
    [
      (
        label: s(
          card || isHtml ? 'fullScreenView' : 'readChatDocument',
        ),
        kind: card
            ? InlineActionKind.card
            : isHtml
            ? InlineActionKind.html
            : InlineActionKind.markdown,
        value: '',
      ),
    ],
    ...rows,
  ];
}

Future<void> activateMessageAction(
  BuildContext context,
  Strings s,
  MessageController model,
  ChatMessage message,
  InlineAction action,
) async {
  switch (action.kind) {
    case InlineActionKind.media:
      final media = message.media;
      final uri = media?.uri;
      if (media == null || uri == null) return;
      if (media.kind == ChatAttachmentKind.audio) {
        try {
          await model.voice.toggle(message.id, uri);
        } on Exception {
          if (context.mounted) await noticeTg(context, s, s('voicePlayFailed'));
        }
      } else if (media.kind == ChatAttachmentKind.video) {
        await openChatVideo(
          context,
          s,
          media,
          details: (sender: message.sender, sentAt: message.sentAt),
        );
      } else {
        await openChatMedia(
          context,
          s,
          media,
          details: (sender: message.sender, sentAt: message.sentAt),
        );
      }
      return;
    case InlineActionKind.card:
      await openA2ui(context, s, model, message);
      return;
    case InlineActionKind.markdown:
      await openChatDocument(
        context,
        s,
        action.label,
        message.markdown!,
        format: ChatDocumentFormat.markdown,
      );
      return;
    case InlineActionKind.html:
      await openChatDocument(
        context,
        s,
        action.label,
        message.html!,
        author: message.sender,
        format: ChatDocumentFormat.html,
      );
      return;
    case InlineActionKind.report:
      try {
        await model.reportButton(message, action.value);
      } on ClientError catch (e) {
        if (context.mounted) await noticeTg(context, s, e.message);
      }
      return;
    case InlineActionKind.copy:
      if (model.hasCurrentButtons(message)) {
        await Clipboard.setData(ClipboardData(text: action.value));
      }
      return;
    case InlineActionKind.link:
      final uri = chatLink(action.value);
      if (uri == null || !model.hasCurrentButtons(message)) return;
      if (!await confirmTg(
            context,
            s,
            s('openChatLink'),
            uri.toString(),
            action: 'openChatLink',
          ) ||
          !context.mounted ||
          !model.hasCurrentButtons(message)) {
        return;
      }
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
          context.mounted) {
        await noticeTg(context, s, s('openChatLinkFailed'));
      }
  }
}
