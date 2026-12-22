import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../../../ui/painting/cell_image.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../info/group_roles.dart';
import 'bubble_layout.dart';
import 'bubble_tooltip.dart';
import 'desktop_bubble_tail.dart';
import 'inline_action.dart';
import 'inline_keyboard.dart';
import 'swipe_reply.dart';
import '../media/bubble_content.dart';
import '../media/photo.dart';
import '../media/voice_bubble.dart';
import '../voice/voice_playback.dart';
import '../media/viewer_transition.dart';
import '../wallpaper/wallpaper_gradient.dart';

part 'render_bubble_events.dart';

/// 测量和绘制使用同一份布局结果。最后一行放不下时间时才另起一行。
class RenderMessageBubble extends RenderBox implements MouseTrackerAnnotation {
  RenderMessageBubble({bool repaintBoundary = true})
    : _initialRepaintBoundary = repaintBoundary;

  bool? _initialRepaintBoundary;
  BubbleData? _data;
  late CellEnvironment _env;
  final _body = TgTextLayout(singleLine: false),
      _sender = TgTextLayout(),
      _time = TgTextLayout(),
      _role = TgTextLayout(),
      _quote = TgTextLayout(singleLine: false);
  TapGestureRecognizer? _roleTap,
      _editedTap,
      _mediaTap,
      _quoteTap,
      _selectTap,
      _linkTap;
  ValueChanged<String>? _onOpenLink;
  VoidCallback? _onTapEdited;
  GroupRoleKind _roleKind = GroupRoleKind.none;
  Color? _roleCustomColor;
  Color _roleAccent = const Color(0xff2b8fd6);
  String _roleTooltip = '';
  String _timeTooltip = '';
  ValueChanged<BubbleHoverTarget?>? _onHoverTip;
  bool _hoveringRole = false;
  bool _hoveringTime = false;
  MouseCursor _cursor = MouseCursor.defer;
  LongPressGestureRecognizer? _longPress;
  HorizontalDragGestureRecognizer? _voiceDrag;
  int? _voiceWavePointer;
  ValueChanged<Offset>? _onContextMenu;
  VoidCallback? _onQuoteTap, _onToggleSelect;
  BubbleSwipeReply? _swipe;
  bool _selectionMode = false, _selected = false;
  int _highlightPulse = 0;
  double _highlightOpacity = 0;
  Ticker? _highlightTicker;
  Duration? _highlightStart;
  VoicePlaybackState? _voicePlayback;
  ValueChanged<double>? _onVoiceSeek;
  bool _dark = false;
  bool _reduceMotion = false;
  bool _recalledMarked = false;
  Color _recalledBorder = const Color(0xffe53935);
  BubbleMediaContent? _mediaContent;
  TgCellImage? _quoteThumb;
  Uri? _quoteImageUri;
  ImageConfiguration? _quoteImageConfiguration;
  ChatMedia? _media;
  String? _uploadId;
  A2uiBubbleCard? _a2uiCard;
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
  bool _alignLeftWide = false;
  bool _forceAlignLeft = false;
  double _textSize = 16.0;
  double _cornerRadius = 16.0;
  DesktopBubbleTail? _tail;
  Color? _shadow;
  double? _width;

  /// 首次参数配置完成后交由实际渐变状态动态决定重绘边界。
  void finishInitialConfigure() {
    _initialRepaintBoundary = null;
  }

  // 固定配色可缓存整行。共享渐变随滚动位置取色，不能缓存整行。
  @override
  bool get isRepaintBoundary =>
      _initialRepaintBoundary ??
      (_surface == null && _keyboard?.wallpaper == null);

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
    if (_data?.markdown != null || (_data?.quote.isNotEmpty ?? false)) {
      _layout = null;
      markNeedsLayout();
    } else {
      markNeedsPaint();
    }
  }

  void configureRole(
    VoidCallback? onTap, {
    GroupRoleKind kind = GroupRoleKind.none,
    Color? customColor,
    Color accent = const Color(0xff2b8fd6),
  }) {
    if ((_openRole == null) != (onTap == null)) markNeedsSemanticsUpdate();
    _openRole = onTap;
    if (_roleKind != kind ||
        _roleCustomColor != customColor ||
        _roleAccent != accent) {
      _roleKind = kind;
      _roleCustomColor = customColor;
      _roleAccent = accent;
      markNeedsPaint();
    }
  }

  void configureEditedTap(VoidCallback? onTap) {
    _onTapEdited = onTap;
  }

  void configureHoverTooltips({
    required String roleTooltip,
    required String timeTooltip,
    ValueChanged<BubbleHoverTarget?>? onHoverTip,
  }) {
    _roleTooltip = roleTooltip;
    _timeTooltip = timeTooltip;
    _onHoverTip = onHoverTip;
  }

  /// 设置长按或桌面右键触发的消息菜单回调。
  void configureContextMenu(ValueChanged<Offset>? onMenu) {
    _onContextMenu = onMenu;
  }

  /// 设置点击气泡内引用条后的跳转回调。
  void configureQuoteTap(VoidCallback? onTap) {
    _onQuoteTap = onTap;
  }

  /// 配置引用回复中的图片缩略图地址，按列表可见生命周期自动加载与释放。
  void configureQuoteImage(Uri? uri, ImageConfiguration imageConfiguration) {
    final changed =
        _quoteImageUri != uri || _quoteImageConfiguration != imageConfiguration;
    _quoteImageUri = uri;
    _quoteImageConfiguration = imageConfiguration;
    if (changed && attached) _bindQuoteImage();
    if (changed) markNeedsPaint();
  }

  void _bindQuoteImage() {
    final uri = _quoteImageUri;
    if (uri != null) {
      (_quoteThumb ??= TgCellImage(markNeedsPaint)).bind(
        ResizeImage(
          ChatPhoto(uri),
          width: 96,
          height: 96,
          policy: ResizeImagePolicy.fit,
        ),
        _quoteImageConfiguration ?? const ImageConfiguration(),
      );
    } else {
      _quoteThumb?.unbind();
      _quoteThumb = null;
    }
  }

  /// 配置消息多选模式与当前选中状态，直接在画布内绘制勾选圆钮。
  void configureSelection({
    required bool selectionMode,
    required bool selected,
    VoidCallback? onToggle,
  }) {
    _onToggleSelect = onToggle;
    if (_selectionMode == selectionMode && _selected == selected) return;
    _selectionMode = selectionMode;
    _selected = selected;
    markNeedsPaint();
  }

  /// 对照 Telegram `ChatMessageCell` 触发 1000 毫秒高亮闪烁（700ms 保持 + 300ms 淡出）。
  void configureHighlight(int pulse, {required bool reduceMotion}) {
    if (pulse == _highlightPulse) return;
    _highlightPulse = pulse;
    if (pulse <= 0 || reduceMotion) {
      _highlightTicker?.stop();
      _highlightOpacity = 0;
      markNeedsPaint();
      return;
    }
    _highlightStart = null;
    _highlightOpacity = 1;
    (_highlightTicker ??= Ticker(_onHighlightTick)).stop();
    _highlightTicker!.start();
    markNeedsPaint();
  }

  void _onHighlightTick(Duration elapsed) {
    _highlightStart ??= elapsed;
    final ms = (elapsed - _highlightStart!).inMilliseconds;
    if (ms >= 1000) {
      _highlightOpacity = 0;
      _highlightTicker?.stop();
    } else {
      final remaining = 1000 - ms;
      _highlightOpacity = remaining >= 300 ? 1.0 : remaining / 300.0;
    }
    markNeedsPaint();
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

  void configureRecalledMark({
    required bool marked,
    required Color borderColor,
  }) {
    if (_recalledMarked == marked && _recalledBorder == borderColor) return;
    _recalledMarked = marked;
    _recalledBorder = borderColor;
    markNeedsPaint();
  }

  void configureOpenLink(ValueChanged<String>? onOpenLink) {
    _onOpenLink = onOpenLink;
  }

  void configureMedia(
    ChatMedia? media,
    Color accent,
    ValueChanged<MediaOriginReader?>? onTap,
    ImageConfiguration imageConfiguration, {
    bool dark = false,
    bool reduceMotion = false,
    String? uploadId,
    A2uiBubbleCard? a2uiCard,
    VoicePlaybackState? voicePlayback,
    ValueChanged<double>? onVoiceSeek,
  }) {
    final hasInteractive = media != null || a2uiCard != null || uploadId != null;
    final tap = hasInteractive ? onTap : null;
    if ((_openMedia == null) != (tap == null)) markNeedsSemanticsUpdate();
    _openMedia = tap;
    _onVoiceSeek = onVoiceSeek;
    final mediaChanged =
        _media != media ||
        _uploadId != uploadId ||
        _a2uiCard != a2uiCard ||
        _mediaAccent != accent ||
        _imageConfiguration != imageConfiguration ||
        _reduceMotion != reduceMotion;
    final voiceChanged = _dark != dark || _voicePlayback != voicePlayback;
    if (!mediaChanged && !voiceChanged) return;
    _media = media;
    _uploadId = uploadId;
    _a2uiCard = a2uiCard;
    _mediaAccent = accent;
    _imageConfiguration = imageConfiguration;
    _dark = dark;
    _reduceMotion = reduceMotion;
    _voicePlayback = voicePlayback;
    if (mediaChanged && attached) _bindMedia();
    markNeedsPaint();
  }

  void _bindMedia() {
    if (_media != null || _a2uiCard != null || _uploadId != null) {
      (_mediaContent ??= BubbleMediaContent(markNeedsPaint)).bind(
        _media,
        _imageConfiguration ?? const ImageConfiguration(),
        reduceMotion: _reduceMotion,
        uploadId: _uploadId,
      );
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
    double textSize = 16.0,
    double cornerRadius = 16.0,
    bool alignLeftWide = false,
    bool forceAlignLeft = false,
    DesktopBubbleTail? tail,
  }) {
    if (_tail != tail) {
      if (attached) _tail?.removeListener(markNeedsPaint);
      _tail = tail;
      if (attached) _tail?.addListener(markNeedsPaint);
      markNeedsPaint();
    }
    if (_data == data &&
        _env == env &&
        _desktop == desktop &&
        _alignLeftWide == alignLeftWide &&
        _forceAlignLeft == forceAlignLeft &&
        _textSize == textSize &&
        _cornerRadius == cornerRadius) {
      return;
    }
    _desktop = desktop;
    _alignLeftWide = alignLeftWide;
    _forceAlignLeft = forceAlignLeft;
    _textSize = textSize;
    _cornerRadius = cornerRadius;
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
    _bindQuoteImage();
    _keyboard?.wallpaper?.addListener(markNeedsPaint);
    _keyboard?.attach();
    _tail?.addListener(markNeedsPaint);
  }

  @override
  MouseCursor get cursor => _cursor;

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener? get onExit => _handlePointerExit;

  @override
  bool get validForMouseTracker => attached;

  @override
  void detach() {
    _clearHoverState();
    _mediaContent?.unbind();
    _quoteThumb?.unbind();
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
    return _desktop
        ? measureDesktopBubble(
            data, _env, width, body, sender, time, role, quote,
            bodyColor: bodyColor, linkColor: linkColor, codeBg: codeBg,
            textSize: _textSize, cornerRadius: _cornerRadius,
            alignLeftWide: _alignLeftWide,
            forceAlignLeft: _forceAlignLeft,
          )
        : measureAndroidBubble(
            data, _env, width, body, sender, time, role, quote,
            bodyColor: bodyColor, linkColor: linkColor, codeBg: codeBg,
            textSize: _textSize, cornerRadius: _cornerRadius,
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
  void paint(PaintingContext context, Offset offset) =>
      _paintBubble(context, offset);

  /// 将当前气泡离屏绘制为透明背景快照，供撤回与删除粒子动画按真实像素采样。
  Future<ui.Image?> captureSnapshot() async {
    if (!attached || !hasSize || _layout == null || _data == null || _colors == null) {
      return null;
    }
    final width = size.width.ceil();
    final height = size.height.ceil();
    if (width <= 0 || height <= 0) return null;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    _paintToCanvas(canvas, Offset.zero);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  String? _linkAt(Offset position) {
    final layout = _layout;
    if (layout == null || layout.links.isEmpty || layout.media != null) {
      return null;
    }
    final offset = _body.characterOffsetAt(position - layout.text);
    if (offset == null) return null;
    for (final link in layout.links) {
      if (offset >= link.start && offset < link.end) {
        return link.href;
      }
    }
    return null;
  }

  Rect? _timeHitRect() {
    final layout = _layout;
    if (layout == null || _time.width <= 0 || _time.height <= 0) return null;
    return Rect.fromLTWH(
      layout.time.dx,
      layout.time.dy,
      _time.width,
      _time.height,
    ).inflate(4);
  }

  bool _roleAt(Offset position) =>
      _layout?.role?.inflate(5).contains(position) ?? false;

  bool _timeAt(Offset position) =>
      _timeHitRect()?.contains(position) ?? false;

  @override
  bool hitTestSelf(Offset position) =>
      _selectionMode ||
      (_keyboard?.indexAt(position) ?? -1) >= 0 ||
      (_onTapEdited != null && _timeAt(position)) ||
      (_desktop &&
          ((_roleTooltip.isNotEmpty && _roleAt(position)) ||
              (_timeTooltip.isNotEmpty && _timeAt(position)))) ||
      _mediaAt(position) ||
      (_onOpenLink != null && _linkAt(position) != null) ||
      (_onQuoteTap != null && (_layout?.quote?.contains(position) ?? false)) ||
      (_openRole != null && _roleAt(position)) ||
      (_onContextMenu != null && _bubbleContains(position));

  bool _mediaAt(Offset position) {
    if (_openMedia == null) return false;
    return _layout?.media?.contains(position) ?? false;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) =>
      _handleBubbleEvent(event, entry);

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
    _quoteTap?.dispose();
    _selectTap?.dispose();
    _linkTap?.dispose();
    _longPress?.dispose();
    _highlightTicker?.dispose();
    _swipe?.dispose();
    _voiceDrag?.dispose();
    _mediaContent?.dispose();
    _quoteThumb?.unbind();
    _quoteThumb = null;
    _buttonTap?.dispose();
    _keyboard?.dispose();
    _clearHoverState();
    _roleTap?.dispose();
    _editedTap?.dispose();
    _quote.dispose();
    _role.dispose();
    _sender.dispose();
    _body.dispose();
    _time.dispose();
    super.dispose();
  }
}
