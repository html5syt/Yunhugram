import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';

import '../../../l10n/strings.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../video/viewer.dart';
import 'page.dart';
import 'photo.dart';
import 'transfer.dart';

const _windowChannel = MethodChannel('yunhugram/window');

/// 防止用户短时间内连续点击图片/视频导致重复弹出多个查看器窗口或路由；
/// 内置超时自动恢复机制，避免异常中断时永久锁死查看器入口。
class MediaViewerGuard {
  static bool _launching = false;
  static DateTime? _lockedAt;
  static DateTime? _lastLaunchAt;
  static const _cooldown = Duration(milliseconds: 450);
  static const _maxLaunchHold = Duration(seconds: 6);

  /// 若当前正处于启动防抖窗口内则返回 false。
  static bool tryAcquire() {
    final now = DateTime.now();
    if (_launching &&
        _lockedAt != null &&
        now.difference(_lockedAt!) < _maxLaunchHold) {
      return false;
    }
    if (_lastLaunchAt != null && now.difference(_lastLaunchAt!) < _cooldown) {
      return false;
    }
    _launching = true;
    _lockedAt = now;
    _lastLaunchAt = now;
    return true;
  }

  static void release({bool clearCooldown = false}) {
    _launching = false;
    _lockedAt = null;
    if (clearCooldown) _lastLaunchAt = null;
  }
}

File? _existingCachedImageFile(Uri uri) => chatMediaCachedFileSync(uri);

/// 独立媒体查看器窗口的跨进程启动数据。
class DesktopMediaWindowPayload {
  const DesktopMediaWindowPayload({
    required this.media,
    required this.localeCode,
    this.sender = '',
    this.sentAtMs = 0,
    this.gallery = const [],
    this.initialIndex = 0,
    this.isVideo = false,
    this.readySignalPath = '',
  });

  final ChatMedia media;
  final String localeCode;
  final String sender;
  final int sentAtMs;
  final List<ChatMediaItem> gallery;
  final int initialIndex;
  final bool isVideo;
  final String readySignalPath;

  static Map<String, dynamic> _encodeMedia(ChatMedia m) => {
    'kind': m.kind.name,
    'uri': m.uri?.toString() ?? '',
    'name': m.name,
    'seconds': m.seconds,
    'bytes': m.bytes,
    'aspect': m.aspect,
  };

  static ChatMedia _decodeMedia(Map<String, dynamic> map) {
    final kindName = map['kind'] as String? ?? 'image';
    final kind = ChatAttachmentKind.values.firstWhere(
      (k) => k.name == kindName,
      orElse: () => ChatAttachmentKind.image,
    );
    final rawUri = map['uri'] as String? ?? '';
    return (
      kind: kind,
      uri: rawUri.isEmpty ? null : Uri.tryParse(rawUri),
      name: map['name'] as String? ?? '',
      seconds: (map['seconds'] as num?)?.toInt() ?? 0,
      bytes: (map['bytes'] as num?)?.toInt() ?? 0,
      aspect: (map['aspect'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
    'media': _encodeMedia(media),
    'locale': localeCode,
    'sender': sender,
    'sentAtMs': sentAtMs,
    'initialIndex': initialIndex,
    'isVideo': isVideo,
    'readySignalPath': readySignalPath,
    'gallery': [
      for (final item in gallery)
        {
          'media': _encodeMedia(item.media),
          'sender': item.sender,
          'sentAtMs': item.sentAt.millisecondsSinceEpoch,
        },
    ],
  };

  static DesktopMediaWindowPayload? fromJson(Map<String, dynamic> map) {
    final mediaMap = map['media'];
    if (mediaMap is! Map<String, dynamic>) return null;
    final rawGallery = map['gallery'] as List? ?? const [];
    final gallery = <ChatMediaItem>[
      for (final entry in rawGallery)
        if (entry is Map<String, dynamic> && entry['media'] is Map<String, dynamic>)
          (
            media: _decodeMedia(entry['media'] as Map<String, dynamic>),
            sender: entry['sender'] as String? ?? '',
            sentAt: DateTime.fromMillisecondsSinceEpoch(
              (entry['sentAtMs'] as num?)?.toInt() ?? 0,
            ),
          ),
    ];
    return DesktopMediaWindowPayload(
      media: _decodeMedia(mediaMap),
      localeCode: map['locale'] as String? ?? 'zh',
      sender: map['sender'] as String? ?? '',
      sentAtMs: (map['sentAtMs'] as num?)?.toInt() ?? 0,
      gallery: gallery,
      initialIndex: (map['initialIndex'] as num?)?.toInt() ?? 0,
      isVideo: map['isVideo'] as bool? ?? false,
      readySignalPath: map['readySignalPath'] as String? ?? '',
    );
  }
}

/// 解析独立媒体查看器启动参数 `--media-viewer=<临时 JSON 文件路径>` 并自动清理临时文件。
DesktopMediaWindowPayload? parseMediaViewerArg(List<String> args) {
  for (final arg in args) {
    const prefix = '--media-viewer=';
    if (!arg.startsWith(prefix)) continue;
    final path = arg.substring(prefix.length).trim();
    if (path.isEmpty) continue;
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      final raw = file.readAsStringSync(encoding: utf8);
      try {
        file.deleteSync();
      } catch (_) {}
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return DesktopMediaWindowPayload.fromJson(decoded);
      }
    } catch (_) {
      return null;
    }
  }
  return null;
}

Future<String?> _cacheImageFile(Uri uri) async {
  if (uri.scheme == 'file') return uri.toFilePath();
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  try {
    final hit = chatMediaCachedFileSync(uri);
    if (hit != null) return hit.path;
    final dir = await chatMediaCacheDirectory();
    final hash = uri.toString().hashCode.toUnsigned(32).toRadixString(16);
    final file = File('${dir.path}${Platform.pathSeparator}media_$hash.img');
    if (await file.exists() && await file.length() > 0) return file.path;
    final transfer = ChatMediaTransfer();
    try {
      await transfer.save(uri, file, (_) {});
    } finally {
      transfer.close();
    }
    return (await file.exists() && await file.length() > 0) ? file.path : null;
  } catch (_) {
    return null;
  }
}

Future<void> _waitForStandaloneViewerReady(
  String readyPath, {
  Duration timeout = const Duration(milliseconds: 3200),
}) async {
  if (readyPath.isEmpty) return;
  final readyFile = File(readyPath);
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    try {
      if (readyFile.existsSync()) {
        try {
          readyFile.deleteSync();
        } catch (_) {}
        return;
      }
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  try {
    if (readyFile.existsSync()) readyFile.deleteSync();
  } catch (_) {}
}

Future<bool> _launchStandaloneMediaViewer(
  DesktopMediaWindowPayload payload,
) async {
  final root = await getTemporaryDirectory();
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final file = File(
    '${root.path}${Platform.pathSeparator}yh_media_$stamp.json',
  );
  final readyPath =
      '${root.path}${Platform.pathSeparator}yh_media_$stamp.ready';
  final withSignal = DesktopMediaWindowPayload(
    media: payload.media,
    localeCode: payload.localeCode,
    sender: payload.sender,
    sentAtMs: payload.sentAtMs,
    gallery: payload.gallery,
    initialIndex: payload.initialIndex,
    isVideo: payload.isVideo,
    readySignalPath: readyPath,
  );
  await file.writeAsString(jsonEncode(withSignal.toJson()), encoding: utf8);
  final ok =
      await _windowChannel.invokeMethod<bool>('openMediaViewer', file.path) ??
      false;
  if (!ok) {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
    return false;
  }
  await _waitForStandaloneViewerReady(readyPath);
  return true;
}

bool _isAnimatedWebpOrApng(String path) {
  try {
    final file = File(path);
    if (!file.existsSync()) return false;
    final raf = file.openSync();
    try {
      final len = raf.lengthSync();
      final bytes = raf.readSync(len < 4096 ? len : 4096);
      if (bytes.length >= 12 &&
          bytes[0] == 0x52 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x46 &&
          bytes[8] == 0x57 &&
          bytes[9] == 0x45 &&
          bytes[10] == 0x42 &&
          bytes[11] == 0x50) {
        for (var i = 12; i + 3 < bytes.length; i++) {
          if (bytes[i] == 0x41 &&
              bytes[i + 1] == 0x4e &&
              bytes[i + 2] == 0x49 &&
              bytes[i + 3] == 0x4d) {
            return true;
          }
        }
      }
      if (bytes.length >= 8 &&
          bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4e &&
          bytes[3] == 0x47) {
        for (var i = 8; i + 3 < bytes.length; i++) {
          if (bytes[i] == 0x61 &&
              bytes[i + 1] == 0x63 &&
              bytes[i + 2] == 0x54 &&
              bytes[i + 3] == 0x4c) {
            return true;
          }
        }
      }
    } finally {
      raf.closeSync();
    }
  } catch (_) {}
  return false;
}

String _formatMediaTime(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}

/// 判断媒体在 Windows 桌面端应使用独立全屏置顶窗口（视频与动态 WebP/APNG）还是进程内全屏半透明覆盖层（静态图与 GIF）。
bool shouldUseStandaloneFullscreenViewer({
  required bool isVideo,
  required ChatAttachmentKind kind,
  bool animatedWebpOrApng = false,
}) => isVideo || kind == ChatAttachmentKind.video || animatedWebpOrApng;

/// 在 Windows 桌面端统一以全屏覆盖整个显示器的方式打开图片与视频查看器：
/// - 静态图与 GIF 使用进程内原生半透明全屏覆盖层（毫秒级响应）；
/// - 视频与动态 WebP/APNG 使用同尺寸无边框置顶全屏窗口（首帧就绪后再展示，杜绝白屏闪烁）。
Future<bool> openNativeMediaViewer({
  required ChatMedia media,
  required Strings strings,
  ({String sender, DateTime sentAt})? details,
  List<ChatMediaItem>? gallery,
  int initialIndex = 0,
  bool isVideo = false,
}) async {
  if (kIsWeb ||
      defaultTargetPlatform != TargetPlatform.windows ||
      !Platform.isWindows) {
    return false;
  }
  if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
    return false;
  }
  final videoMode = isVideo || media.kind == ChatAttachmentKind.video;
  if (!videoMode && media.kind != ChatAttachmentKind.image) {
    return false;
  }
  try {
    if (videoMode) {
      return await _launchStandaloneMediaViewer(
        DesktopMediaWindowPayload(
          media: media,
          localeCode: strings.locale.languageCode,
          sender: details?.sender ?? '',
          sentAtMs: details?.sentAt.millisecondsSinceEpoch ?? 0,
          isVideo: true,
        ),
      );
    }
    final entries = gallery != null && gallery.isNotEmpty
        ? gallery
        : [
            (
              media: media,
              sender: details?.sender ?? '',
              sentAt: details?.sentAt ?? DateTime.now(),
            ),
          ];
    final safeIndex = initialIndex.clamp(0, entries.length - 1);
    final targetUri = entries[safeIndex].media.uri;
    if (targetUri == null) return false;
    // 优先命中缩略图阶段写入的本地共享缓存；若未命中仅下载当前点击图片，不批量阻塞整个画廊。
    var targetFile = _existingCachedImageFile(targetUri);
    if (targetFile == null) {
      final downloadedPath = await _cacheImageFile(targetUri);
      if (downloadedPath != null) {
        targetFile = File(downloadedPath);
      }
    }
    if (targetFile == null || !targetFile.existsSync()) {
      return false;
    }
    if (_isAnimatedWebpOrApng(targetFile.path)) {
      return await _launchStandaloneMediaViewer(
        DesktopMediaWindowPayload(
          media: media,
          localeCode: strings.locale.languageCode,
          sender: details?.sender ?? '',
          sentAtMs: details?.sentAt.millisecondsSinceEpoch ?? 0,
          gallery: entries,
          initialIndex: safeIndex,
          isVideo: false,
        ),
      );
    }
    final payloadItems = <Map<String, String>>[];
    var mappedIndex = 0;
    for (var i = 0; i < entries.length; i++) {
      final uri = entries[i].media.uri;
      if (uri == null) continue;
      final cached = i == safeIndex ? targetFile : _existingCachedImageFile(uri);
      if (cached == null) continue;
      if (i == safeIndex) mappedIndex = payloadItems.length;
      payloadItems.add({
        'path': cached.path,
        'sender': entries[i].sender,
        'subtitle': _formatMediaTime(entries[i].sentAt),
      });
    }
    if (payloadItems.isEmpty) return false;
    for (final delta in const [-1, 1]) {
      final neighborIdx = safeIndex + delta;
      if (neighborIdx >= 0 && neighborIdx < entries.length) {
        final neighborUri = entries[neighborIdx].media.uri;
        if (neighborUri != null && _existingCachedImageFile(neighborUri) == null) {
          // ignore: unawaited_futures
          _cacheImageFile(neighborUri);
        }
      }
    }
    return await _windowChannel.invokeMethod<bool>('openMediaOverlay', {
          'items': payloadItems,
          'initialIndex': mappedIndex,
        }) ??
        false;
  } catch (_) {
    return false;
  }
}

/// 独立桌面媒体查看器窗口应用根组件：拥有独立标题栏与画廊/缩放/视频播放能力，按 Esc 或关闭直接结束窗口。
/// 在 Windows 桌面端启动无边框置顶全屏视频悬浮窗，与原生图片查看器保持一致的全屏悬浮体验。
Future<bool> openDesktopVideoOverlay({
  required ChatMedia media,
  required String localeCode,
  ({String sender, DateTime sentAt})? details,
}) async {
  if (kIsWeb ||
      defaultTargetPlatform != TargetPlatform.windows ||
      !Platform.isWindows) {
    return false;
  }
  if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
    return false;
  }
  if (media.uri == null) return false;
  try {
    final payload = DesktopMediaWindowPayload(
      media: media,
      isVideo: true,
      localeCode: localeCode,
      sender: details?.sender ?? '',
      sentAtMs: details?.sentAt.millisecondsSinceEpoch ?? 0,
    );
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}${Platform.pathSeparator}yunhugram_media_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    await file.writeAsString(jsonEncode(payload.toJson()));
    return await _windowChannel.invokeMethod<bool>(
          'openMediaViewer',
          file.path,
        ) ??
        false;
  } catch (_) {
    return false;
  }
}

class DesktopMediaViewerApp extends StatefulWidget {
  const DesktopMediaViewerApp({required this.payload, super.key});

  final DesktopMediaWindowPayload payload;

  @override
  State<DesktopMediaViewerApp> createState() => _DesktopMediaViewerAppState();
}

class _DesktopMediaViewerAppState extends State<DesktopMediaViewerApp> {
  @override
  void initState() {
    super.initState();
    final signalPath = widget.payload.readySignalPath;
    if (signalPath.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          File(signalPath).writeAsStringSync('1', flush: true);
        } catch (_) {}
      });
    }
  }

  Future<void> _closeWindow() async {
    try {
      await _windowChannel.invokeMethod<void>('close');
    } catch (_) {
      exit(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final payload = widget.payload;
    final locale = Locale(payload.localeCode == 'en' ? 'en' : 'zh');
    final s = Strings(locale);
    final palette = tgAccentPalette(
      Brightness.dark,
      TgAccent.classic,
      style: TgThemeStyle.tinted,
      desktop: true,
    );
    final details = payload.sender.isNotEmpty || payload.sentAtMs > 0
        ? (
            sender: payload.sender,
            sentAt: DateTime.fromMillisecondsSinceEpoch(payload.sentAtMs),
          )
        : null;

    return WidgetsApp(
      title: payload.media.name.isNotEmpty ? payload.media.name : 'Yunhugram',
      color: const Color(0x00000000),
      locale: locale,
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: const [
        GlobalWidgetsLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => TgTheme(
        palette: palette,
        child: DefaultTextStyle(
          style: Tg.text(14, color: palette.primaryText),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      onGenerateRoute: (settings) => PageRouteBuilder<void>(
        settings: settings,
        opaque: false,
        pageBuilder: (_, _, _) => PopScope<Object?>(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _closeWindow();
          },
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _closeWindow,
            },
            child: Focus(
              autofocus: true,
              child: payload.isVideo
                  ? buildChatVideoViewerPage(
                      s,
                      payload.media,
                      details: details,
                      onRequestClose: _closeWindow,
                    )
                  : ChatMediaViewerPage(
                      s,
                      payload.media,
                      details,
                      gallery: payload.gallery.isEmpty ? null : payload.gallery,
                      initialIndex: payload.initialIndex,
                      onRequestClose: _closeWindow,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
