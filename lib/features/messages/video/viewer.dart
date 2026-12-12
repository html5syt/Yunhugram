import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../../../l10n/strings.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../../../ui/motion.dart';
import '../../../ui/platform.dart';
import '../media/desktop_media_window.dart';
import '../media/page.dart';
import '../media/viewer_chrome.dart';
import 'controls.dart';

/// 在应用内全屏播放；没有可用播放器的平台提供下载。
Future<void> openChatVideo(
  BuildContext context,
  Strings s,
  ChatMedia media,
) async {
  final uri = media.uri!;
  final duration = TgMotion.of(context, TgMotion.modal);
  final navigator = Navigator.of(context, rootNavigator: true);
  final theme = InheritedTheme.capture(from: context, to: navigator.context);
  if (tgIsDesktopLayout(context)) {
    final opened = await openNativeMediaViewer(
      media: media,
      strings: s,
      isVideo: true,
    );
    if (opened || !context.mounted) return;
  }
  if (!(Platform.isAndroid ||
      Platform.isIOS ||
      Platform.isWindows ||
      Platform.isMacOS)) {
    await openChatMedia(context, s, media);
    return;
  }
  await navigator.push<void>(
    PageRouteBuilder(
      transitionDuration: duration,
      reverseTransitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) => theme.wrap(_VideoPage(uri, s)),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

/// 为桌面独立查看器窗口构建视频播放页。
Widget buildChatVideoViewerPage(Strings s, ChatMedia media) => _VideoPage(media.uri!, s);

class _VideoPage extends StatefulWidget {
  const _VideoPage(this.uri, this.s);
  final Uri uri;
  final Strings s;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  late final _player = VideoPlayerController.networkUrl(
    widget.uri,
    httpHeaders: chatMediaHeaders,
  );
  bool _ready = false, _failed = false, _controls = true;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await _player.initialize();
      if (!mounted) return;
      setState(() => _ready = true);
      await _player.play();
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _toggleControls() => setState(() => _controls = !_controls);

  @override
  void dispose() {
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const white = Color(0xffffffff);
    final s = widget.s;
    return ChatMediaViewer(
      strings: s,
      title: s('attachmentVideo'),
      controlsVisible: _controls,
      footer: _ready && !_failed
          ? IgnorePointer(
              ignoring: !_controls,
              child: ExcludeSemantics(
                excluding: !_controls,
                child: AnimatedOpacity(
                  opacity: _controls ? 1 : 0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  child: VideoControls(player: _player, strings: s),
                ),
              ),
            )
          : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: _ready && !_failed ? _toggleControls : null,
        child: Center(
          child: switch ((_ready, _failed)) {
            (_, true) => Text(
              s('attachmentOpenFailed'),
              style: Tg.text(16, color: white),
            ),
            (false, _) => const TgProgress(color: white),
            _ => AspectRatio(
              aspectRatio: _player.value.aspectRatio,
              child: VideoPlayer(_player),
            ),
          },
        ),
      ),
    );
  }
}
