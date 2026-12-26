import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/controls/media_zoom.dart';
import '../../core/system_ui.dart';
import '../../ui/theme/theme.dart';
import '../../ui/theme/window_chrome.dart';
import 'live_controller.dart';
import 'live_icons.dart';
import 'live_models.dart';
import 'live_stream_stats.dart';

/// 以根路由弹出视频通话真全屏界面，彻底脱离移动端底部抽屉约束并遵循视频播放器控件与旋转逻辑。
Future<void> openLiveFullscreenRoute({
  required BuildContext context,
  required LiveParticipant participant,
  required LiveCallController controller,
  required Strings strings,
  required Color accent,
  double? aspectRatio,
}) async {
  if (Platform.isWindows) {
    await setDesktopWindowFullscreen(true);
  } else if (Platform.isAndroid || Platform.isIOS) {
    await TgSystemUi.enterFullscreenMedia(aspectRatio: aspectRatio);
  }
  if (!context.mounted) return;
  try {
    await Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        barrierColor: const Color(0xff000000),
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (routeCtx, _, _) => LiveFullscreenVideoView(
          participant: participant,
          controller: controller,
          strings: strings,
          accent: accent,
          onExitFullscreen: () {
            if (Navigator.of(routeCtx).canPop()) {
              Navigator.of(routeCtx).pop();
            }
          },
        ),
        transitionsBuilder: (_, anim, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
          child: child,
        ),
      ),
    );
  } finally {
    if (Platform.isWindows) {
      await setDesktopWindowFullscreen(false);
    } else if (Platform.isAndroid || Platform.isIOS) {
      await TgSystemUi.exitFullscreenMedia();
    }
  }
}

/// 视频通话全屏查看视图：
/// 对齐视频播放器逻辑（3 秒自动隐藏控件与桌面光标、点击切换显隐、F/Esc 退出、双指/滚轮自由缩放），
/// 并始终保留左下角圆形用户头像与信号质量标识。
class LiveFullscreenVideoView extends StatefulWidget {
  const LiveFullscreenVideoView({
    required this.participant,
    required this.controller,
    required this.strings,
    required this.accent,
    required this.onExitFullscreen,
    super.key,
  });

  final LiveParticipant participant;
  final LiveCallController controller;
  final Strings strings;
  final Color accent;
  final VoidCallback onExitFullscreen;

  @override
  State<LiveFullscreenVideoView> createState() =>
      _LiveFullscreenVideoViewState();
}

class _LiveFullscreenVideoViewState extends State<LiveFullscreenVideoView> {
  static const _hideDelay = Duration(seconds: 3);
  final _focus = FocusNode();
  Timer? _hideTimer;
  bool _showControls = true;
  bool _showStats = false;
  bool _exited = false;

  @override
  void initState() {
    super.initState();
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideDelay, () {
      if (mounted && _showControls) {
        setState(() => _showControls = false);
      }
    });
  }

  void _revealControls() {
    if (!_showControls && mounted) {
      setState(() => _showControls = true);
    }
    _scheduleHide();
  }

  void _toggleControls() {
    if (!mounted) return;
    setState(() => _showControls = !_showControls);
    if (_showControls) {
      _scheduleHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  void _exitOnce() {
    if (_exited) return;
    _exited = true;
    widget.onExitFullscreen();
  }

  LiveParticipant? _resolveCurrent() {
    for (final vp in widget.controller.videoParticipants) {
      if (vp.id == widget.participant.id) return vp;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop =
        Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final active = _resolveCurrent();
        final current = active ?? widget.participant;
        if (active == null &&
            widget.controller.videoParticipants.isNotEmpty &&
            !_exited) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _exitOnce();
          });
        }

        final isRtmpSelf =
            current.isSelf &&
            widget.controller.rtmpHasVideoInput &&
            current.videoTrack == null;
        final Widget surface;
        if (isRtmpSelf) {
          final bytes = widget.controller.rtmpPreviewBytes;
          surface = (bytes != null && bytes.isNotEmpty)
              ? Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  width: double.infinity,
                  height: double.infinity,
                )
              : const SizedBox.shrink();
        } else if (current.videoTrack != null) {
          final disableMirror =
              current.isSelf &&
              (widget.controller.rtmpHasVideoInput || current.screenOn);
          surface = lk.VideoTrackRenderer(
            current.videoTrack!,
            fit: lk.VideoViewFit.contain,
            mirrorMode: disableMirror
                ? lk.VideoViewMirrorMode.off
                : lk.VideoViewMirrorMode.auto,
          );
        } else {
          surface = const SizedBox.shrink();
        }

        final subtitle = current.screenOn
            ? widget.strings('liveShareScreen')
            : widget.strings('liveCameraOn');

        return Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.escape ||
                    event.logicalKey == LogicalKeyboardKey.keyF)) {
              _exitOnce();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: MouseRegion(
            cursor: isDesktop && !_showControls
                ? SystemMouseCursors.none
                : MouseCursor.defer,
            onHover: (_) => _revealControls(),
            child: ColoredBox(
              color: const Color(0xff000000),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggleControls,
                    child: TgMediaZoom(
                      child: SizedBox.expand(child: surface),
                    ),
                  ),
                  // 顶部播放器风格渐隐控制栏
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: IgnorePointer(
                      ignoring: !_showControls,
                      child: AnimatedOpacity(
                        opacity: _showControls ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xcc000000), Color(0x00000000)],
                            ),
                          ),
                          child: SafeArea(
                            bottom: false,
                            child: SizedBox(
                              height: 56,
                              child: Row(
                                children: [
                                  const SizedBox(width: 8),
                                  SizedBox.square(
                                    dimension: 40,
                                    child: TgButton(
                                      label: widget.strings('back'),
                                      radius: 20,
                                      padding: EdgeInsets.zero,
                                      onPressed: _exitOnce,
                                      child: const Center(
                                        child: TgIcon(
                                          'ic_ab_back',
                                          size: 22,
                                          color: Color(0xffffffff),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          widget.controller.title.isNotEmpty
                                              ? widget.controller.title
                                              : widget.strings('liveVideoChat'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Tg.text(
                                            16,
                                            color: const Color(0xffffffff),
                                            weight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Tg.text(
                                            12,
                                            color: const Color(0xb3ffffff),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 右上角流详细信息叠加层（点击左下角信号图标切换）
                  if (_showStats)
                    Positioned(
                      top: 64,
                      right: 16,
                      child: SafeArea(
                        bottom: false,
                        child: LiveStreamStatsOverlay(
                          controller: widget.controller,
                          participant: current,
                          strings: widget.strings,
                          onClose: () => setState(() => _showStats = false),
                        ),
                      ),
                    ),
                  // 底部渐隐遮罩与控件层
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: _showControls
                            ? const LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [Color(0xb8000000), Color(0x00000000)],
                              )
                            : null,
                      ),
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // 左下角圆形头像 + 用户标识 + 信号质量（全屏常驻保留）
                              Flexible(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: const Color(0xb3000000),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      5,
                                      4,
                                      12,
                                      4,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        TgAvatar(
                                          id: current.id,
                                          name: current.name,
                                          url: current.avatar,
                                          size: 26,
                                        ),
                                        const SizedBox(width: 7),
                                        LiveVectorIcon(
                                          current.screenOn
                                              ? LiveVectorIconKind.screenShare
                                              : LiveVectorIconKind.videoCamera,
                                          size: 13.5,
                                          color: const Color(0xffffffff),
                                        ),
                                        const SizedBox(width: 5),
                                        Flexible(
                                          child: Text(
                                            current.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Tg.text(
                                              13.5,
                                              color: const Color(0xffffffff),
                                              weight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        if (current.signalQuality !=
                                            LiveSignalQuality.unknown) ...[
                                          const SizedBox(width: 7),
                                          MouseRegion(
                                            cursor: SystemMouseCursors.click,
                                            child: GestureDetector(
                                              key: const ValueKey(
                                                'live_fullscreen_signal_btn',
                                              ),
                                              behavior: HitTestBehavior.opaque,
                                              onTap: () => setState(
                                                () => _showStats = !_showStats,
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 2,
                                                      vertical: 2,
                                                    ),
                                                child: LiveSignalQualityIcon(
                                                  quality:
                                                      current.signalQuality,
                                                  size: 14,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              IgnorePointer(
                                ignoring: !_showControls,
                                child: AnimatedOpacity(
                                  opacity: _showControls ? 1.0 : 0.0,
                                  duration: const Duration(milliseconds: 200),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Builder(
                                        builder: (_) {
                                          final locallyMuted = widget.controller
                                              .isParticipantAudioMuted(
                                                current.id,
                                              );
                                          return SizedBox.square(
                                            dimension: 40,
                                            child: TgButton(
                                              key: const ValueKey(
                                                'live_fullscreen_speaker_mute',
                                              ),
                                              label: widget.strings(
                                                locallyMuted
                                                    ? 'liveUnmuteParticipantAudio'
                                                    : 'liveMuteParticipantAudio',
                                              ),
                                              radius: 20,
                                              padding: EdgeInsets.zero,
                                              onPressed: () => widget.controller
                                                  .toggleParticipantAudioMute(
                                                    current.id,
                                                  ),
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  color: locallyMuted
                                                      ? const Color(0xcce05a5a)
                                                      : const Color(0xb3000000),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Center(
                                                  child: LiveVectorIcon(
                                                    locallyMuted
                                                        ? LiveVectorIconKind
                                                              .speakerOff
                                                        : LiveVectorIconKind
                                                              .speakerOn,
                                                    size: 19,
                                                    color: const Color(
                                                      0xffffffff,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                      const SizedBox(width: 10),
                                      SizedBox.square(
                                        dimension: 40,
                                        child: TgButton(
                                          key: const ValueKey(
                                            'live_exit_fullscreen',
                                          ),
                                          label: widget.strings(
                                            'liveExitFullscreen',
                                          ),
                                          radius: 20,
                                          padding: EdgeInsets.zero,
                                          onPressed: _exitOnce,
                                          child: const DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: Color(0xb3000000),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Center(
                                              child: LiveVectorIcon(
                                                LiveVectorIconKind
                                                    .exitFullscreen,
                                                size: 20,
                                                color: Color(0xffffffff),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
