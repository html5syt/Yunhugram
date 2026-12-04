import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import 'bubble_layout.dart';
import 'desktop_bubble_tail.dart';
import 'inline_action.dart';
import 'inline_keyboard.dart';
import 'swipe_reply.dart';
import '../media/bubble_content.dart';
import '../media/voice_bubble.dart';
import '../voice/voice_playback.dart';
import '../media/viewer_transition.dart';
import '../wallpaper/wallpaper_gradient.dart';

part 'render_bubble_events.dart';

/// 测量和绘制使用同一份布局结果。最后一行放不下时间时才另起一行。
class RenderMessageBubble extends RenderBox {
  BubbleData? _data;
  late CellEnvironment _env;
  final _body = TgTextLayout(singleLine: false),
      _sender = TgTextLayout(),
      _time = TgTextLayout(),
      _role = TgTextLayout(),
      _quote = TgTextLayout();
  TapGestureRecognizer? _roleTap, _mediaTap;
  LongPressGestureRecognizer? _longPress;
  HorizontalDragGestureRecognizer? _voiceDrag;
  ValueChanged<Offset>? _onContextMenu;
  BubbleSwipeReply? _swipe;
  VoicePlaybackState? _voicePlayback;
  ValueChanged<double>? _onVoiceSeek;
  bool _dark = false;
  BubbleMediaContent? _mediaContent;
  ChatMedia? _media;
  Color? _mediaAccent;
  ImageConfiguration? _imageConfiguration;
  ValueChanged<MediaOriginReader?>? _openMedia;
  ChatMedia? _hiddenPhoto;
  VoidCallback? _openRole;
  InlineKeyboard? _keyboard;
  TapGestureRecognizer? _buttonTap;
  InlineKeyboard? _pressedKeyboard;
  int _pressedIndex = -1;

  bool get hasKeyboard => _keyboard != null;
  final _paint = Paint();
  TgBubbleColors? _colors;
  late Color _senderColor, _dimmedColor;
  WallpaperGradient? _surface;
  BubbleLayout? _layout;
  bool _desktop = false;
  DesktopBubbleTail? _tail;
  Color? _shadow;
  double? _width;

  // 固定配色可缓存整行。共享渐变随滚动位置取色，不能缓存整行。
  @override
  bool get isRepaintBoundary =>
      _surface == null && _keyboard?.wallpaper == null;

  void configureColors(
    TgBubbleColors colors, {
    required Color sender,
    required Color dimmed,
    WallpaperGradient? surface,
    Color? shadow,
  }) {
    if (_colors == colors &&
        _senderColor == sender &&
        _dimmedColor == dimmed &&
        _surface == surface &&
        _shadow == shadow) {
      return;
    }
    final wasBoundary = isRepaintBoundary;
    _colors = colors;
    _senderColor = sender;
    _dimmedColor = dimmed;
    _surface = surface;
    _shadow = shadow;
    if (wasBoundary != isRepaintBoundary) markNeedsCompositingBitsUpdate();
    if (_data?.markdown != null) {
      _layout = null;
      markNeedsLayout();
    } else {
      markNeedsPaint();
    }
  }

  void configureRole(VoidCallback? onTap) {
    if ((_openRole == null) != (onTap == null)) markNeedsSemanticsUpdate();
    _openRole = onTap;
  }

  /// 设置长按或桌面右键触发的消息菜单回调。
  void configureContextMenu(ValueChanged<Offset>? onMenu) {
    _onContextMenu = onMenu;
  }

  /// 配置移动端左滑回复与桌面端双击回复。
  void configureSwipeReply(
    VoidCallback? onReply, {
    required bool desktop,
    required bool reduceMotion,
  }) {
    if (onReply == null) {
      _swipe?.dispose();
      _swipe = null;
      return;
    }
    (_swipe ??= BubbleSwipeReply(markNeedsPaint))
      ..onReply = onReply
      ..desktop = desktop
      ..reduceMotion = reduceMotion;
  }

  void configureMedia(
    ChatMedia? media,
    Color accent,
    ValueChanged<MediaOriginReader?>? onTap,
    ImageConfiguration imageConfiguration, {
    bool dark = false,
    VoicePlaybackState? voicePlayback,
    ValueChanged<double>? onVoiceSeek,
  }) {
    final tap = media == null ? null : onTap;
    if ((_openMedia == null) != (tap == null)) markNeedsSemanticsUpdate();
    _openMedia = tap;
    _onVoiceSeek = onVoiceSeek;
    final mediaChanged =
        _media != media ||
        _mediaAccent != accent ||
        _imageConfiguration != imageConfiguration;
    final voiceChanged = _dark != dark || _voicePlayback != voicePlayback;
    if (!mediaChanged && !voiceChanged) return;
    _media = media;
    _mediaAccent = accent;
    _imageConfiguration = imageConfiguration;
    _dark = dark;
    _voicePlayback = voicePlayback;
    if (mediaChanged && attached) _bindMedia();
    markNeedsPaint();
  }

  void _bindMedia() {
    if (_media case final media?) {
      (_mediaContent ??= BubbleMediaContent(
        markNeedsPaint,
      )).bind(media, _imageConfiguration!);
    } else {
      _mediaContent?.dispose();
      _mediaContent = null;
    }
  }

  void configureKeyboard(
    List<List<InlineAction>> rows,
    Future<void> Function(InlineAction)? action, {
    required bool reduceMotion,
    required Color background,
    WallpaperGradient? wallpaper,
  }) {
    final wasBoundary = isRepaintBoundary;
    final old = _keyboard;
    if (old?.matches(rows) != true && (old != null || rows.isNotEmpty)) {
      _cancelButton();
      old?.wallpaper?.removeListener(markNeedsPaint);
      old?.dispose();
      _keyboard = rows.isEmpty ? null : InlineKeyboard(this, rows);
      markNeedsLayout();
      markNeedsSemanticsUpdate();
    }
    final keyboard = _keyboard;
    if (keyboard == null) {
      if (wasBoundary != isRepaintBoundary) markNeedsCompositingBitsUpdate();
      return;
    }
    keyboard.activate = action;
    if (keyboard.reduceMotion != reduceMotion) {
      keyboard.reduceMotion = reduceMotion;
      if (reduceMotion) keyboard.detach();
      if (!reduceMotion && attached) keyboard.attach();
    }
    if (keyboard.wallpaper != wallpaper) {
      keyboard.wallpaper?.removeListener(markNeedsPaint);
      keyboard.wallpaper = wallpaper;
      if (attached) wallpaper?.addListener(markNeedsPaint);
      markNeedsPaint();
    }
    if (wasBoundary != isRepaintBoundary) markNeedsCompositingBitsUpdate();
    if (keyboard.background != background) {
      keyboard.background = background;
      markNeedsPaint();
    }
  }

  void configure(
    BubbleData data,
    CellEnvironment env, {
    required bool desktop,
    DesktopBubbleTail? tail,
  }) {
    if (_tail != tail) {
      if (attached) _tail?.removeListener(markNeedsPaint);
      _tail = tail;
      if (attached) _tail?.addListener(markNeedsPaint);
      markNeedsPaint();
    }
    if (_data == data && _env == env && _desktop == desktop) return;
    _desktop = desktop;
    _data = data;
    _env = env;
    _layout = null;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _bindMedia();
    _keyboard?.wallpaper?.addListener(markNeedsPaint);
    _keyboard?.attach();
    _tail?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _mediaContent?.unbind();
    _tail?.removeListener(markNeedsPaint);
    _cancelButton();
    _keyboard?.wallpaper?.removeListener(markNeedsPaint);
    _keyboard?.detach();
    super.detach();
  }

  BubbleLayout _measure(
    double width,
    TgTextLayout body,
    TgTextLayout sender,
    TgTextLayout time,
    TgTextLayout role,
    TgTextLayout quote,
  ) {
    final data = _data!;
    final colors = _colors!;
    final bodyColor = data.dimmed ? _dimmedColor : colors.text;
    final linkColor = data.outgoing && _dark
        ? const Color(0xffffffff)
        : _senderColor;
    final codeBg = bodyColor.withValues(alpha: 0.10);
    return (_desktop ? measureDesktopBubble : measureAndroidBubble)(
      data,
      _env,
      width,
      body,
      sender,
      time,
      role,
      quote,
      bodyColor: bodyColor,
      linkColor: linkColor,
      codeBg: codeBg,
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final controls = _keyboard?.height ?? 0;
    if (_width == width && _layout != null) {
      return constraints.constrain(Size(width, _layout!.height + controls));
    }
    final body = TgTextLayout(singleLine: false);
    final sender = TgTextLayout();
    final time = TgTextLayout();
    final role = TgTextLayout();
    final quote = TgTextLayout();
    try {
      return constraints.constrain(
        Size(
          width,
          _measure(width, body, sender, time, role, quote).height + controls,
        ),
      );
    } finally {
      body.dispose();
      sender.dispose();
      time.dispose();
      role.dispose();
      quote.dispose();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    if (_width != width || _layout == null) {
      _layout = _measure(width, _body, _sender, _time, _role, _quote);
      _width = width;
    }
    final layout = _layout!;
    if (_keyboard case final keyboard?) {
      final bubble = layout.desktop?.outerRect ?? layout.android!.getBounds();
      keyboard.layout(
        bubble,
        layout.height,
        _env,
        right: _desktop ? layout.right : _data!.outgoing,
        desktop: _desktop,
      );
    }
    size = constraints.constrain(
      Size(width, layout.height + (_keyboard?.height ?? 0)),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas, layout = _layout!, data = _data!;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.clipRect(Offset.zero & size);
    final swipe = _swipe;
    if (swipe != null && swipe.offset != 0) {
      swipe.paintBadge(canvas, size);
      canvas.translate(swipe.offset, 0);
    }
    final colors = _colors!;
    if (layout.desktop case final outline?) {
      paintDesktopBubble(
        canvas,
        outline,
        _paint,
        fill: colors.fill,
        shadow: _shadow!,
        tail: _tail,
        right: layout.right,
        joinedBelow: data.joinBelow,
      );
    } else if (_surface case final surface?) {
      surface.paintBubble(canvas, this, layout.android!, colors.gradient!);
    } else {
      canvas.drawPath(layout.android!, _paint..color = colors.fill);
    }
    if (data.sender.isNotEmpty) {
      _sender.paint(canvas, layout.sender, color: _senderColor);
    }
    if (layout.role case final role?) {
      _role.paint(canvas, role.topLeft, color: _dimmedColor);
    }
    if (layout.quote case final quoteRect?) {
      _paintQuoteBlock(canvas, quoteRect, data.outgoing, colors);
    }
    if (layout.media case final bounds? when _media != null) {
      if (_hiddenPhoto != _media) {
        _mediaContent?.paint(
          canvas,
          bounds,
          _media!,
          data.body,
          layout.time,
          _time,
          _env,
          _mediaAccent!,
          colors,
          desktop: _desktop,
          outgoing: data.outgoing,
          dark: _dark,
          voicePlayback: _voicePlayback,
        );
      }
      if (_media!.kind != ChatAttachmentKind.image &&
          _media!.kind != ChatAttachmentKind.video) {
        _time.paint(canvas, layout.time, color: colors.time);
      }
    } else {
      _body.paint(
        canvas,
        layout.text,
        color: data.dimmed ? _dimmedColor : colors.text,
      );
      _time.paint(canvas, layout.time, color: colors.time);
    }
    _keyboard?.paint(canvas);
    canvas.restore();
  }

  @override
  bool hitTestSelf(Offset position) =>
      (_keyboard?.indexAt(position) ?? -1) >= 0 ||
      _mediaAt(position) ||
      (_openRole != null &&
          (_layout?.role?.inflate(6).contains(position) ?? false)) ||
      (_onContextMenu != null && _bubbleContains(position));

  bool _mediaAt(Offset position) =>
      _openMedia != null && (_layout?.media?.contains(position) ?? false);

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    _swipe?.handlePointer(event);
    if (event is PointerDownEvent) {
      if (_onContextMenu != null &&
          (event.buttons & kSecondaryMouseButton) != 0 &&
          _bubbleContains(event.localPosition)) {
        _onContextMenu!(event.position);
        return;
      }
      if ((_keyboard?.indexAt(event.localPosition) ?? -1) >= 0) {
        (_buttonTap ??= TapGestureRecognizer()
              ..onTapDown = _pressButton
              ..onTapUp = _releaseButton
              ..onTapCancel = _cancelButton)
            .addPointer(event);
        return;
      }
      if (_onContextMenu != null && _bubbleContains(event.localPosition)) {
        (_longPress ??= LongPressGestureRecognizer()
              ..onLongPressStart = (details) =>
                  _onContextMenu?.call(details.globalPosition))
            .addPointer(event);
      }
      if (_mediaAt(event.localPosition)) {
        if (_voiceWaveAt(event.localPosition)) {
          (_voiceDrag ??= HorizontalDragGestureRecognizer()
                ..onUpdate = (details) => _seekVoice(details.localPosition))
              .addPointer(event);
        }
        (_mediaTap ??= TapGestureRecognizer()
              ..onTapUp = (details) {
                if (_mediaAt(details.localPosition)) _activateMedia();
              })
            .addPointer(event);
        return;
      }
      if (_openRole != null &&
          (_layout?.role?.inflate(6).contains(event.localPosition) ?? false)) {
        (_roleTap ??= TapGestureRecognizer()..onTap = _activateRole)
            .addPointer(event);
      }
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final data = _data!;
    config.isSemanticBoundary = true;
    config.explicitChildNodes = _keyboard != null;
    config.textDirection = _env.direction;
    if (_layout?.media != null && _openMedia != null) {
      config.onTap = _activateMedia;
    } else if (_layout?.role != null && _openRole != null) {
      config.onTap = _activateRole;
    }
    config.label = [
      if (data.sender.isNotEmpty) data.sender,
      if (_layout?.role != null) data.role,
      data.body,
      data.time,
    ].join(', ');
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    if (_keyboard case final keyboard?) {
      node.updateWith(
        config: config,
        childrenInInversePaintOrder: keyboard.semantics(_env.direction),
      );
    } else {
      super.assembleSemanticsNode(node, config, children);
    }
  }

  @override
  void dispose() {
    _mediaTap?.dispose();
    _longPress?.dispose();
    _swipe?.dispose();
    _voiceDrag?.dispose();
    _mediaContent?.dispose();
    _buttonTap?.dispose();
    _keyboard?.dispose();
    _roleTap?.dispose();
    _quote.dispose();
    _role.dispose();
    _sender.dispose();
    _body.dispose();
    _time.dispose();
    super.dispose();
  }
}
