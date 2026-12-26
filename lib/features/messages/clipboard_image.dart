import 'dart:io';
import '../../ui/controls/editable_text.dart';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme/theme.dart';

const _channel = MethodChannel('yunhugram/window');

/// 读取系统剪贴板中的图片并返回本地临时文件路径；无图片时返回空。
Future<String?> readClipboardImage() async {
  if (!Platform.isWindows) return null;
  try {
    final path = await _channel.invokeMethod<String>('readClipboardImage');
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      return path;
    }
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
  return null;
}

/// 弹出 Telegram Desktop 风格的剪贴板图片发送预览确认框（支持附加纯文字说明及回车直接发送）。
Future<({bool confirmed, String caption})> showPasteImageDialog(
  BuildContext context,
  String path,
  Strings strings,
) async {
  final captionCtrl = TextEditingController();
  final captionFocus = FocusNode();
  final ok = await showTgPanel<bool>(
    context,
    (panel) {
      final palette = TgTheme.of(panel);
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter): () =>
              Navigator.pop(panel, true),
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              strings('sendClipboardImage'),
              style: Tg.text(
                18,
                color: palette.panel.ink,
                weight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  File(path),
                  fit: BoxFit.contain,
                ),
              ),
            ),
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.groupedSurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: palette.divider, width: 0.7),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: captionCtrl,
                  builder: (_, val, _) => Stack(
                    alignment: AlignmentDirectional.centerStart,
                    children: [
                      if (val.text.isEmpty)
                        IgnorePointer(
                          child: Text(
                            strings('addCaption'),
                            style: Tg.text(14, color: palette.secondaryText),
                          ),
                        ),
                      TgEditableText(
                        controller: captionCtrl,
                        focusNode: captionFocus,
                        autofocus: true,
                        maxLines: 3,
                        minLines: 1,
                        style: Tg.text(14, color: palette.primaryText),
                        cursorColor: palette.accentText,
                        backgroundCursorColor: palette.divider,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TgTextButton(
                  strings('cancel'),
                  onPressed: () => Navigator.pop(panel, false),
                ),
                TgTextButton(
                  strings('send'),
                  onPressed: () => Navigator.pop(panel, true),
                ),
              ],
            ),
          ],
        ),
      );
    },
    label: strings('sendClipboardImage'),
  );
  final caption = captionCtrl.text.trim();
  captionCtrl.dispose();
  captionFocus.dispose();
  return (confirmed: ok == true, caption: caption);
}
