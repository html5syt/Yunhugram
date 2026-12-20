import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../../../core/system_ui.dart';
import '../../../l10n/calendar.dart';
import '../../../l10n/strings.dart';
import '../../../ui/platform.dart';
import '../../../ui/controls/media_zoom.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../media/bubble_content.dart';
import '../media/desktop_media_window.dart';
import '../media/export.dart';
import '../media/photo.dart';
import '../media/page.dart';
import '../media/transfer.dart';
import '../media/viewer_chrome.dart';
import 'controls.dart';

/// 与图片查看器共用同一套 Telegram 风格全屏半透明预览（桌面端半透明遮罩、点击外部关闭、自动隐藏悬浮控制条）。
Future<void> openChatVideo(
  BuildContext context,
  Strings s,
  ChatMedia media, {
  ({String sender, DateTime sentAt})? details,
}) async {
  if (!(Platform.isAndroid ||
      Platform.isIOS ||
      Platform.isWindows ||
      Platform.isMacOS)) {
    await openChatMedia(context, s, media, details: details);
    return;
  }
  final uri = media.uri;
  if (uri == null) return;
  if (!MediaViewerGuard.tryAcquire()) return;
  var openedNative = false;
  try {
    final desktop = tgIsDesktopLayout(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = Duration(milliseconds: reduced ? 0 : 140);
    final navigator = Navigator.of(context, rootNavigator: true);
    final theme = InheritedTheme.capture(from: context, to: navigator.context);
    if (desktop) {
      openedNative = await openNativeMediaViewer(
        media: media,
        strings: s,
        details: details,
        isVideo: true,
      );
      if (openedNative || !context.mounted) return;
    }
    await navigator.push<void>(
      PageRouteBuilder(
        opaque: !desktop,
        transitionDuration: duration,
        reverseTransitionDuration: Duration(milliseconds: reduced ? 0 : 140),
        pageBuilder: (_, _, _) =>
            theme.wrap(_VideoPage(media, uri, s, details: details)),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  } finally {
    MediaViewerGuard.release(clearCooldown: !openedNative);
  }
}

/// 为桌面独立查看器窗口构建视频播放页。
Widget buildChatVideoViewerPage(
  Strings s,
  ChatMedia media, {
  ({String sender, DateTime sentAt})? details,
  VoidCallback? onRequestClose,
}) => _VideoPage(
  media,
  media.uri!,
  s,
  details: details,
  onRequestClose: onRequestClose,
);

class _VideoPage extends StatefulWidget {
  const _VideoPage(
    this.media,
    this.uri,
    this.s, {
    this.details,
    this.onRequestClose,
  });
  final ChatMedia media;
  final Uri uri;
  final Strings s;
  final ({String sender, DateTime sentAt})? details;
  final VoidCallback? onRequestClose;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  static const _autoHideDelay = Duration(milliseconds: 1100);

  late final _player = widget.uri.scheme == 'file'
      ? VideoPlayerController.file(File.fromUri(widget.uri))
      : VideoPlayerController.networkUrl(
          widget.uri,
          httpHeaders: chatMediaHeaders,
        );
  bool _ready = false, _failed = false, _controls = true, _saving = false;
  Timer? _hideTimer;
  ChatMediaTransfer? _transfer;

  @override
  void initState() {
    super.initState();
    _player.addListener(_onPlayerUpdate);
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await _player.initialize();
      if (!mounted) return;
      setState(() => _ready = true);
      if (Platform.isAndroid || Platform.isIOS) {
        final ratio = _player.value.aspectRatio > 0
            ? _player.value.aspectRatio
            : widget.media.aspect;
        unawaited(TgSystemUi.enterFullscreenMedia(aspectRatio: ratio));
      }
      await _player.play();
      _scheduleAutoHide();
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _onPlayerUpdate() {
    if (!mounted || !_ready) return;
    if (!_player.value.isPlaying && !_controls) {
      _hideTimer?.cancel();
      setState(() => _controls = true);
    }
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    if (!mounted || !_ready || !_player.value.isPlaying) return;
    if (!tgIsDesktopLayout(context)) return;
    _hideTimer = Timer(_autoHideDelay, () {
      if (mounted && _player.value.isPlaying && _controls) {
        setState(() => _controls = false);
      }
    });
  }

  void _revealControls() {
    if (!_controls) setState(() => _controls = true);
    _scheduleAutoHide();
  }

  Future<void> _togglePlay() async {
    if (!_ready || _failed) return;
    if (_player.value.isPlaying) {
      await _player.pause();
      _hideTimer?.cancel();
      if (mounted && !_controls) setState(() => _controls = true);
    } else {
      if (_player.value.isCompleted) await _player.seekTo(Duration.zero);
      await _player.play();
      _scheduleAutoHide();
    }
  }

  Future<void> _seekBy(int seconds) async {
    if (!_ready || _failed) return;
    final total = _player.value.duration;
    if (total <= Duration.zero) return;
    final target = _player.value.position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > total ? total : target);
    await _player.seekTo(clamped);
    _revealControls();
  }

  Future<void> _toggleMute() async {
    if (!_ready || _failed) return;
    final muted = _player.value.volume <= 0.01;
    await _player.setVolume(muted ? 1.0 : 0.0);
    _revealControls();
  }

  Future<void> _download() async {
    if (_saving) return;
    setState(() => _saving = true);
    final transfer = _transfer ??= ChatMediaTransfer();
    try {
      await exportChatMedia(
        transfer,
        widget.media,
        const Rect.fromLTWH(0, 0, 1, 1),
        (_) {},
        toGallery: true,
      );
    } catch (_) {
      // 忽略取消或保存失败，维持当前播放状态。
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid || Platform.isIOS) {
      unawaited(TgSystemUi.exitFullscreenMedia());
    }
    _hideTimer?.cancel();
    _transfer?.close();
    _player.removeListener(_onPlayerUpdate);
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const white = Color(0xffffffff);
    final s = widget.s;
    final desktop = tgIsDesktopLayout(context);
    final details = widget.details;
    final title = details != null && details.sender.isNotEmpty
        ? details.sender
        : s('attachmentVideo');
    final subtitle = details == null
        ? null
        : chatMediaDateLabel(
            s,
            details.sentAt,
            DateTime.now(),
            use24h: MediaQuery.alwaysUse24HourFormatOf(context),
          );
    final fadeDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Duration(milliseconds: desktop && !_controls ? 600 : 200);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _togglePlay,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seekBy(-5),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seekBy(5),
        const SingleActivator(LogicalKeyboardKey.keyM): _toggleMute,
      },
      child: MouseRegion(
        onHover: desktop ? (_) => _revealControls() : null,
        child: ChatMediaViewer(
          strings: s,
          title: title,
          subtitle: subtitle,
          controlsVisible: _controls,
          onDownload: _saving ? null : _download,
          onClose: widget.onRequestClose,
          onBackdropTap: desktop
              ? (widget.onRequestClose ?? () => Navigator.pop(context))
              : null,
          footer: _ready && !_failed
              ? IgnorePointer(
                  ignoring: !_controls,
                  child: ExcludeSemantics(
                    excluding: !_controls,
                    child: AnimatedOpacity(
                      opacity: _controls ? 1 : 0,
                      duration: fadeDuration,
                      child: Padding(
                        padding: desktop
                            ? const EdgeInsets.fromLTRB(24, 0, 24, 42)
                            : EdgeInsets.zero,
                        child: VideoControls(
                          player: _player,
                          strings: s,
                          desktop: desktop,
                          onInteraction: _revealControls,
                        ),
                      ),
                    ),
                  ),
                )
              : null,
          child: Center(
            child: switch ((_ready, _failed)) {
              (_, true) => Text(
                s('attachmentOpenFailed'),
                style: Tg.text(16, color: white),
              ),
              (false, _) => Padding(
                padding: desktop
                    ? const EdgeInsets.symmetric(horizontal: 64, vertical: 56)
                    : EdgeInsets.zero,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Image(
                      image: ChatPhoto(chatVideoPosterUri(widget.uri)),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0x88000000),
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(10),
                        child: TgProgress(color: white),
                      ),
                    ),
                  ],
                ),
              ),
              _ => TgMediaZoom(
                onTap: desktop
                    ? _togglePlay
                    : () => setState(() => _controls = !_controls),
                child: Padding(
                  padding: desktop
                      ? const EdgeInsets.symmetric(horizontal: 64, vertical: 56)
                      : EdgeInsets.zero,
                  child: AspectRatio(
                    aspectRatio: _player.value.aspectRatio > 0
                        ? _player.value.aspectRatio
                        : 16 / 9,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(desktop ? 6 : 0),
                      child: ColoredBox(
                        color: const Color(0xff000000),
                        child: VideoPlayer(_player),
                      ),
                    ),
                  ),
                ),
              ),
            },
          ),
        ),
      ),
    );
  }
}
