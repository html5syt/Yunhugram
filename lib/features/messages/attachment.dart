import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/menu.dart';
import '../../ui/dialogs.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';

import 'attachment_kind.dart';
import 'gallery/panel.dart';
import '../../ui/toast.dart';

export 'attachment_kind.dart' show ChatAttachment;

extension on ChatAttachmentKind {
  List<XTypeGroup> get filters => switch (this) {
    ChatAttachmentKind.image => const [
      XTypeGroup(
        label: 'JPG, PNG, WebP',
        extensions: ['jpg', 'jpeg', 'png', 'webp'],
        mimeTypes: ['image/jpeg', 'image/png', 'image/webp'],
        uniformTypeIdentifiers: [
          'public.jpeg',
          'public.png',
          'org.webmproject.webp',
        ],
      ),
    ],
    ChatAttachmentKind.video => const [
      XTypeGroup(
        label: 'MP4',
        extensions: ['mp4'],
        mimeTypes: ['video/mp4'],
        uniformTypeIdentifiers: ['public.mpeg-4'],
      ),
    ],
    ChatAttachmentKind.file || ChatAttachmentKind.audio => const [],
  };
}

/// 竖屏/移动端使用 Telegram 底部附件面板（含实时相机格、相册、视频与文件页签）；桌面横屏使用菜单与系统选择器。
Future<List<ChatAttachment>> pickChatAttachments(
  BuildContext anchor,
  BuildContext context,
  Strings s,
  String recipient,
) async {
  if (!tgIsDesktopLayout(context)) {
    FocusManager.instance.primaryFocus?.unfocus();
    final gallery = await showChatGallery(context, s);
    if (gallery == null || !context.mounted) return const [];
    if (!gallery.browseFiles) return gallery.items;
    return _pickFile(
      context,
      s,
      recipient,
      gallery.browseKind ?? ChatAttachmentKind.file,
    );
  }
  final selected = await showTgMenu(anchor, [
    for (final kind in ChatAttachmentKind.values)
      if (kind != ChatAttachmentKind.audio)
        TgMenuItem(
          kind.name,
          s(kind.label),
          kind.icon,
          desktopIcon: '${kind.icon}.webp',
        ),
  ], label: s('attach'));
  final kind = ChatAttachmentKind.values.asNameMap()[selected];
  if (kind == null || !context.mounted) return const [];
  return _pickFile(context, s, recipient, kind);
}

Future<List<ChatAttachment>> _pickFile(
  BuildContext context,
  Strings s,
  String recipient,
  ChatAttachmentKind kind,
) async {
  final file = await openFile(acceptedTypeGroups: kind.filters);
  if (file == null || !context.mounted) return const [];
  final bytes = await file.length();
  if (!context.mounted) return const [];
  if (bytes <= 0 || bytes > maxChatAttachmentBytes) {
    showTgToast(context, s('attachmentSizeLimit'), error: true);
    return const [];
  }
  final confirmed = await showTgPanel<bool>(context, (panel) {
    final palette = TgTheme.of(panel);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          s('attachmentConfirm').replaceFirst('{name}', recipient),
          style: Tg.text(18, color: palette.panel.ink, weight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        if (kind == ChatAttachmentKind.image) ...[
          SizedBox(
            height: 160,
            child: Image.file(
              File(file.path),
              fit: BoxFit.contain,
              cacheWidth: 480,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          file.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Tg.text(15, color: palette.panel.ink),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TgTextButton(
              s('cancel'),
              onPressed: () => Navigator.pop(panel, false),
            ),
            TgTextButton(
              s('send'),
              onPressed: () => Navigator.pop(panel, true),
            ),
          ],
        ),
      ],
    );
  }, label: s('attach'));
  return confirmed == true
      ? [(kind: kind, path: file.path, duration: null)]
      : const [];
}
