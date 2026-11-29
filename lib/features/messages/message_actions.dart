import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'a2ui/page.dart';
import 'attachment_kind.dart';
import 'chat_markdown.dart';
import 'controller.dart';
import 'inline_action.dart';
import 'message.dart';
import 'video/viewer.dart';

List<List<InlineAction>> messageActions(
  ChatMessage message,
  Strings s, {
  bool playing = false,
}) {
  if (message.recalled) return const [];
  final rows = parseInlineActions(message.buttons);
  final card = message.a2ui != null;
  if (message.media case final media? when media.uri != null) {
    var label = s('attachmentOpen');
    if (media.kind == ChatAttachmentKind.video) label = s('videoPlay');
    if (media.kind == ChatAttachmentKind.audio) {
      label = s(playing ? 'voiceStop' : 'voicePlay');
      if (media.seconds > 0) {
        final seconds = (media.seconds % 60).toString().padLeft(2, '0');
        label = '$label · ${media.seconds ~/ 60}:$seconds';
      }
    }
    return [
      [(label: label, kind: InlineActionKind.media, value: '')],
      ...rows,
    ];
  }
  if (!card && message.markdown == null) return rows;
  return [
    [
      (
        label: s(card ? 'openChatBotCard' : 'readChatDocument'),
        kind: card ? InlineActionKind.card : InlineActionKind.markdown,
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
        await openChatVideo(context, s, uri);
      } else if (media.kind == ChatAttachmentKind.image) {
        await showTgPanel<void>(
          context,
          (_) => Image.network(
            uri.toString(),
            fit: BoxFit.contain,
            cacheWidth: 800,
            errorBuilder: (context, _, _) => Text(
              s('attachmentOpenFailed'),
              style: Tg.text(15, color: TgTheme.of(context).primaryText),
            ),
          ),
          label: s('attachmentPhoto'),
        );
      } else if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
          context.mounted) {
        await noticeTg(context, s, s('attachmentOpenFailed'));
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
