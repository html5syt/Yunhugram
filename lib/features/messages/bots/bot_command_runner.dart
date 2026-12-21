import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../controller.dart';
import 'bot_command.dart';
import 'bot_command_sheet.dart';
import 'bot_form.dart';
import '../../../ui/toast.dart';

/// 弹出机器人指令列表，并在选择直发或表单指令后直接发送，普通指令交回输入栏。
Future<ChatBotCommand?> pickAndRunBotCommand({
  required BuildContext context,
  required Strings strings,
  required MessageController model,
  required List<ChatBotCommand>? commands,
  required FocusNode inputFocus,
  required VoidCallback? onSent,
  GlobalKey? composerAnchorKey,
}) async {
  if (commands == null) {
    showTgToast(context, strings('botCommandsLoadFailed'), error: true);
    return null;
  }
  if (commands.isEmpty) {
    showTgToast(context, strings('noBotCommands'), error: true);
    return null;
  }
  inputFocus.unfocus();
  final command = await showBotCommands(
    context,
    commands,
    strings('botCommands'),
    anchorKey: composerAnchorKey,
  );
  if (!context.mounted || command == null || model.sending.value) return null;
  if (command.kind == 1) return command;
  final form = command.kind == 5
      ? await showBotForm(context, strings, command)
      : null;
  if (!context.mounted || (command.kind == 5 && form == null)) return null;
  final text = command.defaultText.isEmpty
      ? command.label
      : command.defaultText;
  if (await model.send(text, commandId: command.id, commandForm: form) &&
      context.mounted) {
    onSent?.call();
  }
  return null;
}

/// 直接执行已选中的机器人指令（直发或表单指令立即发送，普通指令交回输入栏）。
Future<ChatBotCommand?> runSelectedBotCommand({
  required BuildContext context,
  required Strings strings,
  required MessageController model,
  required ChatBotCommand command,
  required VoidCallback? onSent,
}) async {
  if (model.sending.value) return null;
  if (command.kind == 1) return command;
  final form = command.kind == 5
      ? await showBotForm(context, strings, command)
      : null;
  if (!context.mounted || (command.kind == 5 && form == null)) return null;
  final text = command.defaultText.isEmpty
      ? command.label
      : command.defaultText;
  if (await model.send(text, commandId: command.id, commandForm: form) &&
      context.mounted) {
    onSent?.call();
  }
  return null;
}
