import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../../l10n/strings.dart';
import '../../../ui/desktop/window_title_bar.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../video/viewer.dart';
import 'page.dart';

const _windowChannel = MethodChannel('yunhugram/window');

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
  });

  final ChatMedia media;
  final String localeCode;
  final String sender;
  final int sentAtMs;
  final List<ChatMediaItem> gallery;
  final int initialIndex;
  final bool isVideo;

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

/// 在 Windows 桌面端将图片、文件或视频查看器作为独立系统窗口打开；若当前环境不支持则返回 false 供调用方平滑回退。
Future<bool> openNativeMediaViewer({
  required ChatMedia media,
  required Strings strings,
  ({String sender, DateTime sentAt})? details,
  List<ChatMediaItem>? gallery,
  int initialIndex = 0,
  bool isVideo = false,
}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows || !Platform.isWindows) {
    return false;
  }
  // 单元测试绑定下保持应用内查看，确保控件测试可验证查看器内容。
  if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
    return false;
  }
  try {
    final payload = DesktopMediaWindowPayload(
      media: media,
      localeCode: strings.locale.languageCode,
      sender: details?.sender ?? '',
      sentAtMs: details?.sentAt.millisecondsSinceEpoch ?? 0,
      gallery: gallery ?? const [],
      initialIndex: initialIndex,
      isVideo: isVideo,
    );
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'yunhugram_viewer_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    await file.writeAsString(jsonEncode(payload.toJson()), encoding: utf8);
    final ok =
        await _windowChannel.invokeMethod<bool>('openMediaViewer', file.path) ??
        false;
    if (!ok) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    return ok;
  } catch (_) {
    return false;
  }
}

/// 独立桌面媒体查看器窗口应用根组件：拥有独立标题栏与画廊/缩放/视频播放能力，按 Esc 或关闭直接结束窗口。
class DesktopMediaViewerApp extends StatelessWidget {
  const DesktopMediaViewerApp({required this.payload, super.key});

  final DesktopMediaWindowPayload payload;

  Future<void> _closeWindow() async {
    try {
      await _windowChannel.invokeMethod<void>('close');
    } catch (_) {
      exit(0);
    }
  }

  @override
  Widget build(BuildContext context) {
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
      color: const Color(0xff000000),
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
          child: ColoredBox(
            color: const Color(0xff000000),
            child: Column(
              children: [
                DesktopWindowTitleBar(
                  title: payload.media.name.isNotEmpty
                      ? payload.media.name
                      : 'Yunhugram',
                ),
                Expanded(child: child ?? const SizedBox.shrink()),
              ],
            ),
          ),
        ),
      ),
      onGenerateRoute: (settings) => PageRouteBuilder<void>(
        settings: settings,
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
                  ? buildChatVideoViewerPage(s, payload.media)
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
