import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import 'selection_mark.dart';

typedef LocalMediaEntry = ({
  String path,
  String name,
  ChatAttachmentKind kind,
  int bytes,
  DateTime modified,
});

const _imageExts = {'.jpg', '.jpeg', '.png', '.webp'};
const _videoExts = {'.mp4'};

String _extOf(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) return '';
  return path.substring(dot).toLowerCase();
}

List<Directory> _candidateMediaDirs() {
  final home = Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      '';
  if (home.isEmpty) return const [];
  final sep = Platform.pathSeparator;
  final names = ['Pictures', 'Videos', 'Downloads', 'Desktop'];
  final dirs = <Directory>[];
  for (final name in names) {
    final d = Directory('$home$sep$name');
    if (d.existsSync()) dirs.add(d);
    final shots = Directory('$home${sep}Pictures${sep}Screenshots');
    if (name == 'Pictures' && shots.existsSync()) dirs.add(shots);
  }
  return dirs;
}

List<Directory> _candidateFileDirs() {
  final home = Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      '';
  if (home.isEmpty) return const [];
  final sep = Platform.pathSeparator;
  final names = ['Downloads', 'Documents', 'Desktop'];
  return [
    for (final name in names)
      if (Directory('$home$sep$name').existsSync()) Directory('$home$sep$name'),
  ];
}

/// 扫描桌面端竖屏本机常见目录中的近期照片与视频，供移动端样式相册网格展示。
Future<List<LocalMediaEntry>> loadDesktopRecentMedia({int limit = 60}) async {
  final seen = <String>{};
  final entries = <LocalMediaEntry>[];
  for (final dir in _candidateMediaDirs()) {
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final path = entity.path;
        if (!seen.add(path)) continue;
        final ext = _extOf(path);
        final ChatAttachmentKind kind;
        if (_imageExts.contains(ext)) {
          kind = ChatAttachmentKind.image;
        } else if (_videoExts.contains(ext)) {
          kind = ChatAttachmentKind.video;
        } else {
          continue;
        }
        try {
          final stat = await entity.stat();
          if (stat.size <= 0 || stat.size > maxChatAttachmentBytes) continue;
          final name = path.split(Platform.pathSeparator).last;
          entries.add((
            path: path,
            name: name,
            kind: kind,
            bytes: stat.size,
            modified: stat.modified,
          ));
        } catch (_) {}
      }
    } catch (_) {}
  }
  entries.sort((a, b) => b.modified.compareTo(a.modified));
  return entries.length > limit ? entries.sublist(0, limit) : entries;
}

/// 扫描桌面端竖屏本机近期文件，供 Telegram 样式文件页快速发送。
Future<List<LocalMediaEntry>> loadDesktopRecentFiles({int limit = 30}) async {
  final seen = <String>{};
  final entries = <LocalMediaEntry>[];
  for (final dir in _candidateFileDirs()) {
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final path = entity.path;
        if (!seen.add(path)) continue;
        final name = path.split(Platform.pathSeparator).last;
        if (name.startsWith('.') || name.toLowerCase() == 'desktop.ini') {
          continue;
        }
        try {
          final stat = await entity.stat();
          if (stat.size <= 0 || stat.size > maxChatAttachmentBytes) continue;
          entries.add((
            path: path,
            name: name,
            kind: ChatAttachmentKind.file,
            bytes: stat.size,
            modified: stat.modified,
          ));
        } catch (_) {}
      }
    } catch (_) {}
  }
  entries.sort((a, b) => b.modified.compareTo(a.modified));
  return entries.length > limit ? entries.sublist(0, limit) : entries;
}

String formatAttachFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// 桌面竖屏本地照片/视频网格单元格，带 Telegram 样式右上角多选序号圆圈。
class LocalMediaTile extends StatelessWidget {
  const LocalMediaTile({
    required this.entry,
    required this.order,
    required this.onToggle,
    this.topRightRadius = 0,
    super.key,
  });

  final LocalMediaEntry entry;
  final int order;
  final VoidCallback onToggle;
  final double topRightRadius;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final selected = order > 0;
    return ClipRRect(
      borderRadius: BorderRadius.only(
        topRight: Radius.circular(topRightRadius),
      ),
      child: GestureDetector(
        onTap: onToggle,
        child: ColoredBox(
          color: palette.brightness == Brightness.dark
              ? const Color(0xff1b2430)
              : const Color(0xffe5e9ef),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (entry.kind == ChatAttachmentKind.image)
                AnimatedPadding(
                  duration: const Duration(milliseconds: 140),
                  padding: EdgeInsets.all(selected ? 6 : 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(selected ? 6 : 0),
                    child: Image.file(
                      File(entry.path),
                      fit: BoxFit.cover,
                      cacheWidth: 320,
                      errorBuilder: (_, _, _) => Center(
                        child: TgIcon(
                          'msg_gallery',
                          size: 28,
                          color: palette.secondaryText,
                        ),
                      ),
                    ),
                  ),
                )
              else
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TgIcon(
                        'msg_video',
                        size: 32,
                        color: palette.secondaryText,
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          entry.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: Tg.text(11, color: palette.secondaryText),
                        ),
                      ),
                    ],
                  ),
                ),
              if (entry.kind == ChatAttachmentKind.video)
                PositionedDirectional(
                  start: 6,
                  bottom: 6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0x99000000),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        'MP4',
                        style: Tg.text(
                          10.5,
                          color: const Color(0xffffffff),
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              PositionedDirectional(
                top: 6,
                end: 6,
                child: SizedBox.square(
                  dimension: 24,
                  child: CustomPaint(
                    painter: GallerySelectionMark(
                      order,
                      selected ? 1.0 : 0.0,
                      palette.accentText,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
