import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/dialogs.dart';
import 'a2ui/page.dart';
import 'chat_markdown.dart';
import 'controller.dart';
import 'inline_action.dart';
import 'message.dart';

List<List<InlineAction>> messageActions(ChatMessage message, Strings s) {
  if (message.recalled) return const [];
  final rows = parseInlineActions(message.buttons);
  final card = message.a2ui != null;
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
    case InlineActionKind.card:
      await openA2ui(context, s, model, message);
      return;
    case InlineActionKind.markdown:
      await openChatDocument(
        context,
        s,
        action.label,
        message.markdown!,
        markdown: true,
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
