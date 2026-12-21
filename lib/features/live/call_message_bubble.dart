import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/desktop/desktop_chat_metrics.dart';
import '../../ui/theme/preferences.dart';
import '../../ui/theme/theme.dart';
import '../messages/bubbles/bubble_outline.dart';
import '../messages/message.dart';
import '../messages/wallpaper/wallpaper.dart';
import '../messages/wallpaper/wallpaper_gradient.dart';
import 'live_models.dart';

/// 信息流中语音/视频通话消息（contentType == 13）的 Telegram 样式气泡卡片，
/// 对齐桌面宽栏左对齐、常规气泡边距、竖屏发送气泡动态渐变以及 Telegram 原版气泡尾尖轮廓。
class CallMessageBubble extends StatelessWidget {
  const CallMessageBubble({
    required this.message,
    required this.call,
    required this.strings,
    required this.desktop,
    required this.onJoin,
    this.group = false,
    this.surface,
    super.key,
  });

  final ChatMessage message;
  final ChatCallInfo call;
  final Strings strings;
  final bool desktop;
  final bool group;
  final WallpaperGradient? surface;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final prefs = TgPreferences.of(context);
    final alignLeftWide = prefs.alignMessagesLeftWide;
    final desktopColors = desktop
        ? palette.desktopBubbles(message.outgoing)
        : null;
    final colors =
        desktopColors?.bubble ??
        (message.outgoing ? palette.chat.outgoing : palette.chat.incoming);
    final wallpaper = !desktop && colors.gradient != null
        ? (surface ?? ChatWallpaper.gradientOf(context))
        : null;
    final scrollPosition = wallpaper != null
        ? Scrollable.maybeOf(context)?.position
        : null;
    final hasGradient =
        !desktop && colors.gradient != null && colors.gradient!.length >= 2;
    final iconColor = hasGradient ? colors.text : palette.accentText;
    final iconBg = hasGradient
        ? colors.text.withValues(alpha: 0.18)
        : palette.accentText.withValues(alpha: 0.16);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 480.0;
        final wide =
            desktop &&
            alignLeftWide &&
            width >= TgDesktopChatMetrics.wideThreshold;
        final right = message.outgoing && !wide;
        final hasAvatar = desktop
            ? TgDesktopChatMetrics.usesAvatar(
                width,
                group: group,
                outgoing: message.outgoing,
                alignLeftWide: alignLeftWide,
              )
            : (group && !message.outgoing);
        final startInset = desktop
            ? TgDesktopChatMetrics.messageLeft +
                  (hasAvatar ? TgDesktopChatMetrics.avatarSkip : 0)
            : (hasAvatar ? 50.0 : 12.0);
        final endInset = desktop ? TgDesktopChatMetrics.messageLeft : 12.0;

        return Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            right ? endInset : startInset,
            4,
            right ? endInset : endInset,
            4,
          ),
          child: Align(
            alignment: right
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 204, maxWidth: 280),
              child: _CallBubbleTailSurface(
                fill: colors.fill,
                gradient: !desktop ? colors.gradient : null,
                wallpaper: wallpaper,
                scrollPosition: scrollPosition,
                shadow: desktop
                    ? (desktopColors?.shadow ?? const Color(0x14000000))
                    : null,
                outgoing: right,
                cornerRadius: prefs.bubbleRadius.clamp(8.0, 17.0),
                child: TgButton(
                  label: '${call.title} ${call.statusText}',
                  radius: 14,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  onPressed: onJoin,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: iconBg,
                          shape: BoxShape.circle,
                        ),
                        child: SizedBox.square(
                          dimension: 40,
                          child: Center(
                            child: TgIcon(
                              call.isVideo ? 'msg_video' : 'input_mic',
                              size: 20,
                              color: iconColor,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              call.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tg.text(
                                14.5,
                                color: colors.text,
                                weight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    call.statusText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Tg.text(12.5, color: colors.time),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  message.time,
                                  style: Tg.text(11.5, color: colors.time),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 复用 `WallpaperGradient.paintBubble` 与 `bubbleOutline`，让竖屏通话气泡与普通消息气泡共享同一套随滚动联动的动态渐变。
class _CallBubbleTailSurface extends SingleChildRenderObjectWidget {
  const _CallBubbleTailSurface({
    required this.fill,
    required this.gradient,
    required this.wallpaper,
    required this.scrollPosition,
    required this.shadow,
    required this.outgoing,
    required this.cornerRadius,
    super.child,
  });

  final Color fill;
  final List<Color>? gradient;
  final WallpaperGradient? wallpaper;
  final Listenable? scrollPosition;
  final Color? shadow;
  final bool outgoing;
  final double cornerRadius;

  @override
  _RenderCallBubbleTailSurface createRenderObject(BuildContext context) =>
      _RenderCallBubbleTailSurface(
        fill: fill,
        gradient: gradient,
        wallpaper: wallpaper,
        scrollPosition: scrollPosition,
        shadow: shadow,
        outgoing: outgoing,
        cornerRadius: cornerRadius,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCallBubbleTailSurface renderObject,
  ) {
    renderObject.update(
      fill: fill,
      gradient: gradient,
      wallpaper: wallpaper,
      scrollPosition: scrollPosition,
      shadow: shadow,
      outgoing: outgoing,
      cornerRadius: cornerRadius,
    );
  }
}

class _RenderCallBubbleTailSurface extends RenderProxyBox {
  _RenderCallBubbleTailSurface({
    required this._fill,
    required this._gradient,
    required this._wallpaper,
    required this._scrollPosition,
    required this._shadow,
    required this._outgoing,
    required this._cornerRadius,
  });

  Color _fill;
  List<Color>? _gradient;
  WallpaperGradient? _wallpaper;
  Listenable? _scrollPosition;
  Color? _shadow;
  bool _outgoing;
  double _cornerRadius;

  @override
  bool get isRepaintBoundary => false;

  void update({
    required Color fill,
    required List<Color>? gradient,
    required WallpaperGradient? wallpaper,
    required Listenable? scrollPosition,
    required Color? shadow,
    required bool outgoing,
    required double cornerRadius,
  }) {
    if (_fill == fill &&
        listEquals(_gradient, gradient) &&
        _wallpaper == wallpaper &&
        _scrollPosition == scrollPosition &&
        _shadow == shadow &&
        _outgoing == outgoing &&
        _cornerRadius == cornerRadius) {
      return;
    }
    if (_wallpaper != wallpaper) {
      _wallpaper?.removeListener(markNeedsPaint);
      _wallpaper = wallpaper;
      if (attached) _wallpaper?.addListener(markNeedsPaint);
    }
    if (_scrollPosition != scrollPosition) {
      _scrollPosition?.removeListener(markNeedsPaint);
      _scrollPosition = scrollPosition;
      if (attached) _scrollPosition?.addListener(markNeedsPaint);
    }
    _fill = fill;
    _gradient = gradient;
    _shadow = shadow;
    _outgoing = outgoing;
    _cornerRadius = cornerRadius;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _wallpaper?.addListener(markNeedsPaint);
    _scrollPosition?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _wallpaper?.removeListener(markNeedsPaint);
    _scrollPosition?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final path = bubbleOutline(
      Offset.zero & size,
      outgoing: _outgoing,
      joinedAbove: false,
      joinedBelow: false,
      cornerRadius: _cornerRadius,
    );
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    if (_shadow != null && _shadow!.a > 0) {
      canvas.drawPath(
        path.shift(const Offset(0, 1.5)),
        Paint()
          ..color = _shadow!
          ..isAntiAlias = true,
      );
    }
    if (_wallpaper != null && _gradient != null && _gradient!.length >= 2) {
      _wallpaper!.paintBubble(canvas, this, path, _gradient!);
    } else if (_gradient != null && _gradient!.length >= 2) {
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: _gradient!,
          ).createShader(Offset.zero & size)
          ..isAntiAlias = true,
      );
    } else {
      canvas.drawPath(
        path,
        Paint()
          ..color = _fill
          ..isAntiAlias = true,
      );
    }
    canvas.restore();
    super.paint(context, offset);
  }
}
