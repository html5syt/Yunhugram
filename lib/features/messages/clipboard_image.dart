import 'dart:io';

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

/// 弹出 Telegram Desktop 风格的剪贴板图片发送预览确认框（支持回车直接发送）。
Future<bool> showPasteImageDialog(
  BuildContext context,
  String path,
  Strings strings,
) async {
  final ok = await showTgPanel<bool>(
    context,
    (panel) {
      final palette = TgTheme.of(panel);
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter): () =>
              Navigator.pop(panel, true),
        },
        child: Focus(
          autofocus: true,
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
                constraints: const BoxConstraints(maxHeight: 280),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(
                    File(path),
                    fit: BoxFit.contain,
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
        ),
      );
    },
    label: strings('sendClipboardImage'),
  );
  return ok == true;
}
