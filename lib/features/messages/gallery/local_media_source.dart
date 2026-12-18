import 'dart:io';
import 'dart:isolate';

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
const _cacheTtl = Duration(seconds: 30);

List<LocalMediaEntry>? _mediaCache;
DateTime? _mediaCacheAt;
List<LocalMediaEntry>? _fileCache;
DateTime? _fileCacheAt;

List<LocalMediaEntry>? cachedDesktopRecentMedia() {
  final at = _mediaCacheAt;
  if (_mediaCache == null || at == null) return null;
  if (DateTime.now().difference(at) > _cacheTtl) return null;
  return _mediaCache;
}

List<LocalMediaEntry>? cachedDesktopRecentFiles() {
  final at = _fileCacheAt;
  if (_fileCache == null || at == null) return null;
  if (DateTime.now().difference(at) > _cacheTtl) return null;
  return _fileCache;
}

String _extOf(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) return '';
  return path.substring(dot).toLowerCase();
}

List<LocalMediaEntry> _scanMediaSync(String home, String sep, int limit) {
  if (home.isEmpty) return const [];
  final dirs = <Directory>[];
  for (final name in const ['Pictures', 'Videos', 'Downloads', 'Desktop']) {
    final d = Directory('$home$sep$name');
    if (d.existsSync()) dirs.add(d);
    if (name == 'Pictures') {
      final shots = Directory('$home${sep}Pictures${sep}Screenshots');
      if (shots.existsSync()) dirs.add(shots);
    }
  }
  final seen = <String>{};
  final entries = <LocalMediaEntry>[];
  for (final dir in dirs) {
    try {
      for (final entity in dir.listSync(followLinks: false)) {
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
          final stat = entity.statSync();
          if (stat.size <= 0 || stat.size > maxChatAttachmentBytes) continue;
          final name = path.split(sep).last;
          entries.add((
            path: path,
            name: name,
            kind: kind,
            bytes: stat.size,
            modified: stat.modified,
          ));
        } catch (_) {
          // 跳过无权限或已删除的文件。
        }
      }
    } catch (_) {
      // 跳过无法访问的目录。
    }
  }
  entries.sort((a, b) => b.modified.compareTo(a.modified));
  return entries.length > limit ? entries.sublist(0, limit) : entries;
}

List<LocalMediaEntry> _scanFilesSync(String home, String sep, int limit) {
  if (home.isEmpty) return const [];
  final dirs = [
    for (final name in const ['Downloads', 'Documents', 'Desktop'])
      if (Directory('$home$sep$name').existsSync()) Directory('$home$sep$name'),
  ];
  final seen = <String>{};
  final entries = <LocalMediaEntry>[];
  for (final dir in dirs) {
    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final path = entity.path;
        if (!seen.add(path)) continue;
        final name = path.split(sep).last;
        if (name.startsWith('.') || name.toLowerCase() == 'desktop.ini') {
          continue;
        }
        try {
          final stat = entity.statSync();
          if (stat.size <= 0 || stat.size > maxChatAttachmentBytes) continue;
          entries.add((
            path: path,
            name: name,
            kind: ChatAttachmentKind.file,
            bytes: stat.size,
            modified: stat.modified,
          ));
        } catch (_) {
          // 跳过无权限或已删除的文件。
        }
      }
    } catch (_) {
      // 跳过无法访问的目录。
    }
  }
  entries.sort((a, b) => b.modified.compareTo(a.modified));
  return entries.length > limit ? entries.sublist(0, limit) : entries;
}

/// 在后台线程扫描桌面端竖屏本机近期照片与视频，并缓存结果以消除面板弹出卡顿。
Future<List<LocalMediaEntry>> loadDesktopRecentMedia({
  int limit = 60,
  bool force = false,
}) async {
  if (!force) {
    final cached = cachedDesktopRecentMedia();
    if (cached != null) return cached;
  }
  final home = Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      '';
  final sep = Platform.pathSeparator;
  final items = await Isolate.run(() => _scanMediaSync(home, sep, limit));
  _mediaCache = items;
  _mediaCacheAt = DateTime.now();
  return items;
}

/// 在后台线程扫描桌面端竖屏本机近期文件，供 Telegram 样式文件页快速发送。
Future<List<LocalMediaEntry>> loadDesktopRecentFiles({
  int limit = 30,
  bool force = false,
}) async {
  if (!force) {
    final cached = cachedDesktopRecentFiles();
    if (cached != null) return cached;
  }
  final home = Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      '';
  final sep = Platform.pathSeparator;
  final items = await Isolate.run(() => _scanFilesSync(home, sep, limit));
  _fileCache = items;
  _fileCacheAt = DateTime.now();
  return items;
}

String formatAttachFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// 桌面竖屏本地照片/视频网格单元格，使用低开销缩略图解码与隔离重绘边界保证顺滑滚动。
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
    return RepaintBoundary(
      child: ClipRRect(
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
                    duration: const Duration(milliseconds: 120),
                    padding: EdgeInsets.all(selected ? 6 : 0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(selected ? 6 : 0),
                      child: Image.file(
                        File(entry.path),
                        fit: BoxFit.cover,
                        cacheWidth: 220,
                        filterQuality: FilterQuality.low,
                        gaplessPlayback: true,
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
      ),
    );
  }
}
