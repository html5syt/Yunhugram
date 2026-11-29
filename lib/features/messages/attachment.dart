import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/menu.dart';
import '../../ui/theme.dart';

import 'attachment_kind.dart';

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

typedef ChatAttachment = ({ChatAttachmentKind kind, XFile file});

/// 选择并确认后才上传。自绘相册尚未接入，目前使用系统文件选择器。
Future<ChatAttachment?> pickChatAttachment(
  BuildContext anchor,
  BuildContext context,
  Strings s,
  String recipient,
) async {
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
  if (kind == null || !context.mounted) return null;
  final file = await openFile(acceptedTypeGroups: kind.filters);
  if (file == null || !context.mounted) return null;
  final bytes = await file.length();
  if (!context.mounted) return null;
  if (bytes <= 0 || bytes > 40 * 1024 * 1024) {
    await noticeTg(context, s, s('attachmentSizeLimit'));
    return null;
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
  return confirmed == true ? (kind: kind, file: file) : null;
}
