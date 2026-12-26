import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../../../core/system_ui.dart';
import '../../../l10n/calendar.dart';
import '../../../l10n/strings.dart';
import '../../../ui/controls/media_zoom.dart';
import '../../../ui/platform.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../media/bubble_content.dart';
import '../media/desktop_media_window.dart';
import '../media/export.dart';
import '../media/photo.dart';
import '../media/transfer.dart';
import '../media/viewer_chrome.dart';
import 'controls.dart';

/// 桌面端点击视频时在主窗口居中显示转圈加载遮罩并屏蔽后续点击，
/// 待独立视频查看器或内置播放器实际打开后自动移除，防止快速连点拉起多个视频窗口。
@visibleForTesting
VoidCallback showDesktopVideoLaunchOverlay(BuildContext context) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return () {};
  late final OverlayEntry entry;
  var removed = false;
  entry = OverlayEntry(
    builder: (_) => Positioned.fill(
      child: AbsorbPointer(
        absorbing: true,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) {},
          child: Center(
            child: Container(
              key: const ValueKey('desktop-video-launch-spinner'),
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: const Color(0xBF000000),
                borderRadius: BorderRadius.circular(18),
              ),
              alignment: Alignment.center,
              child: const TgProgress(size: 30, color: Color(0xFFFFFFFF)),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  return () {
    if (removed) return;
    removed = true;
    try {
      entry.remove();
    } catch (_) {}
  };
}

/// 与图片查看器共用同一套 Telegram 风格全屏半透明预览（全平台统一硬件加速解码渲染）。
Future<void> openChatVideo(
  BuildContext context,
  Strings s,
  ChatMedia media, {
  ({String sender, DateTime sentAt})? details,
  Future<bool> Function()? launchNativeOverride,
}) async {
  final uri = media.uri;
  if (uri == null) return;
  if (!MediaViewerGuard.tryAcquire()) return;
  var openedNative = false;
  final desktop = tgIsDesktopLayout(context);
  final dismissSpinner = desktop
      ? showDesktopVideoLaunchOverlay(context)
      : () {};
  try {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = Duration(milliseconds: reduced ? 0 : 140);
    final navigator = Navigator.of(context, rootNavigator: true);
    final theme = InheritedTheme.capture(from: context, to: navigator.context);
    if (desktop) {
      openedNative = launchNativeOverride != null
          ? await launchNativeOverride()
          : await openNativeMediaViewer(
              media: media,
              strings: s,
              details: details,
              isVideo: true,
            );
      dismissSpinner();
      if (openedNative || !context.mounted) return;
    }
    dismissSpinner();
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
    dismissSpinner();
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
  static const _desktopAutoHideDelay = Duration(milliseconds: 1100);
  static const _mobileAutoHideDelay = Duration(milliseconds: 2200);

  late final VideoPlayerController _controller = widget.uri.scheme == 'file'
      ? VideoPlayerController.file(File.fromUri(widget.uri))
      : VideoPlayerController.networkUrl(
          widget.uri,
          httpHeaders: chatMediaHeaders,
        );
  bool _ready = false,
      _failed = false,
      _controls = true,
      _saving = false,
      _fullscreen = false;
  double _aspectRatio = 16 / 9;
  Timer? _hideTimer;
  ChatMediaTransfer? _transfer;

  @override
  void initState() {
    super.initState();
    final initialAspect = widget.media.aspect;
    if (initialAspect != null && initialAspect > 0) _aspectRatio = initialAspect;
    _controller.addListener(_onPlayerUpdate);
    unawaited(_start());
  }

  void _onPlayerUpdate() {
    if (!mounted) return;
    final val = _controller.value;
    if (val.hasError && !_ready) {
      setState(() => _failed = true);
      return;
    }
    if (_ready) {
      _updateAspect();
      if (!val.isPlaying && !_controls) {
        _hideTimer?.cancel();
        setState(() => _controls = true);
      }
    }
  }

  void _updateAspect() {
    final size = _controller.value.size;
    if (size.width > 0 && size.height > 0) {
      final ratio = size.width / size.height;
      if ((ratio - _aspectRatio).abs() > 0.01 && mounted) {
        setState(() => _aspectRatio = ratio);
        if (Platform.isAndroid || Platform.isIOS) {
          unawaited(TgSystemUi.enterFullscreenMedia(aspectRatio: ratio));
        }
      }
    }
  }

  Future<void> _start() async {
    try {
      await _controller.initialize();
      await _controller.setLooping(false);
      await _controller.play();
      if (!mounted) return;
      _updateAspect();
      setState(() => _ready = true);
      if (Platform.isAndroid || Platform.isIOS) {
        unawaited(TgSystemUi.enterFullscreenMedia(aspectRatio: _aspectRatio));
      }
      _scheduleAutoHide();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    if (!mounted || !_ready || !_controller.value.isPlaying) return;
    final delay = tgIsDesktopLayout(context)
        ? _desktopAutoHideDelay
        : _mobileAutoHideDelay;
    _hideTimer = Timer(delay, () {
      if (mounted && _controller.value.isPlaying && _controls) {
        setState(() => _controls = false);
      }
    });
  }

  void _revealControls() {
    if (!_controls) setState(() => _controls = true);
    _scheduleAutoHide();
  }

  void _toggleControls() {
    final next = !_controls;
    setState(() => _controls = next);
    if (next) {
      _scheduleAutoHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  Future<void> _togglePlay() async {
    if (!_ready || _failed) return;
    final val = _controller.value;
    if (val.isPlaying) {
      await _controller.pause();
      _hideTimer?.cancel();
      if (mounted && !_controls) setState(() => _controls = true);
    } else {
      if (val.duration > Duration.zero && val.position >= val.duration) {
        await _controller.seekTo(Duration.zero);
      }
      await _controller.play();
      _scheduleAutoHide();
    }
  }

  Future<void> _seekBy(int seconds) async {
    if (!_ready || _failed) return;
    final total = _controller.value.duration;
    if (total <= Duration.zero) return;
    final target = _controller.value.position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > total ? total : target);
    await _controller.seekTo(clamped);
    _revealControls();
  }

  Future<void> _toggleMute() async {
    if (!_ready || _failed) return;
    final muted = _controller.value.volume <= 0.01;
    await _controller.setVolume(muted ? 1.0 : 0.0);
    _revealControls();
  }

  void _toggleFullscreen() {
    setState(() {
      _fullscreen = !_fullscreen;
      _controls = true;
    });
    _scheduleAutoHide();
  }

  void _exitFullscreen() {
    if (!_fullscreen) return;
    setState(() {
      _fullscreen = false;
      _controls = true;
    });
    _scheduleAutoHide();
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
    _controller.removeListener(_onPlayerUpdate);
    unawaited(_controller.dispose());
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

    final desktopFullscreen = desktop && _fullscreen;
    final videoInset = desktop && !desktopFullscreen
        ? const EdgeInsets.symmetric(horizontal: 64, vertical: 56)
        : EdgeInsets.zero;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _togglePlay,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seekBy(-5),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seekBy(5),
        const SingleActivator(LogicalKeyboardKey.keyM): _toggleMute,
        if (desktop)
          const SingleActivator(LogicalKeyboardKey.keyF): _toggleFullscreen,
      },
      child: MouseRegion(
        cursor: desktopFullscreen && !_controls
            ? SystemMouseCursors.none
            : MouseCursor.defer,
        onHover: desktop ? (_) => _revealControls() : null,
        child: ChatMediaViewer(
          strings: s,
          title: title,
          subtitle: subtitle,
          controlsVisible: _controls,
          immersive: !desktop || desktopFullscreen,
          fullscreen: desktopFullscreen,
          onDownload: _saving ? null : _download,
          onClose: widget.onRequestClose,
          onEscape: desktopFullscreen ? _exitFullscreen : null,
          onBackdropTap: desktop && !desktopFullscreen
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
                            ? EdgeInsets.fromLTRB(
                                24,
                                0,
                                24,
                                desktopFullscreen ? 18 : 42,
                              )
                            : EdgeInsets.zero,
                        child: VideoControls(
                          controller: _controller,
                          strings: s,
                          desktop: desktop,
                          fullscreen: desktopFullscreen,
                          onToggleFullscreen: desktop ? _toggleFullscreen : null,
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
                padding: videoInset,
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
                onTap: desktop ? _togglePlay : _toggleControls,
                child: Padding(
                  padding: videoInset,
                  child: AspectRatio(
                    aspectRatio: _aspectRatio,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        desktop && !desktopFullscreen ? 6 : 0,
                      ),
                      child: ColoredBox(
                        color: const Color(0xff000000),
                        child: VideoPlayer(_controller),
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
