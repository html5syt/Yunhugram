import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import 'controller.dart';
import 'edit_history_page.dart';
import 'message.dart';

/// 跳转至聊天式编辑历史独立页面，以真实聊天记录气泡展示当前与全部历史版本。
Future<void> showEditHistorySheet({
  required BuildContext context,
  required Strings strings,
  required MessageController model,
  required ChatMessage message,
}) => openEditHistoryPage(
  context: context,
  strings: strings,
  model: model,
  message: message,
);
