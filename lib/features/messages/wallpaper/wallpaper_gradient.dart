import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../ui/service_label.dart';
import 'wallpaper_edge_fade.dart';
import 'wallpaper_pattern.dart';

/// 壁纸和日期共用渐变图、裁切位置与换色进度。日期不采样壁纸图案。
class WallpaperGradient extends ChangeNotifier
    implements TgServiceLabelSurface {
  WallpaperGradient(TickerProvider vsync, this._wallpaperBox)
    : _motion = _WallpaperMotion(vsync) {
    _motion.addListener(notifyListeners);
  }

  final RenderBox Function() _wallpaperBox;
  final _WallpaperMotion _motion;
  ImageInfo? _image;
  WallpaperEdgeFade? _topFade, _bottomFade;
  bool _dark = false;
  Size? _size;
  (double, List<Color>)? _bubbleGradientKey;
  final _bubbleGradient = Paint();
  late Rect _crop;
  final _bitmap = Paint()..filterQuality = FilterQuality.low;
  static final _fallback = Paint()..color = const Color(0xffb3c498);
  static final _nightFallback = Paint()..color = const Color(0xff000000);
  static final _nightLabel = Paint()..color = const Color(0x96373737);
  static final _shade = Paint()..color = const Color(0x15000000);
  static final _floatingShade = Paint()..color = const Color(0x0f000000);
  static const _tile = WallpaperEdgeFade.frameSize;
  static const _floatingAlpha = 191;
  static final _frames = List<Offset>.generate(
    _WallpaperMotion.frameCount,
    (i) => Offset(1 + (i % 6) * 62.0, 1 + (i ~/ 6) * 82.0),
  );

  static final _dayFilter = _dateFilter(
    saturation: 1.6,
    brightness: .92,
    bias: -.06,
  );
  static final _nightFilter = _dateFilter(
    saturation: 1.1,
    brightness: .4,
    bias: .08,
  );
  final _labelLayer = Paint();

  // 日期底色取纯渐变，先调整饱和度，再调整亮度。
  static ColorFilter _dateFilter({
    required double saturation,
    required double brightness,
    required double bias,
  }) {
    final chroma = (1 - saturation) * brightness;
    final r = chroma * .213, g = chroma * .715, b = chroma * .072;
    final diagonal = saturation * brightness, shift = bias * 255;
    return ColorFilter.matrix([
      diagonal + r,
      g,
      b,
      0,
      shift,
      r,
      diagonal + g,
      b,
      0,
      shift,
      r,
      g,
      diagonal + b,
      0,
      shift,
      0,
      0,
      0,
      1,
      0,
    ]);
  }

  void setDark(bool dark) {
    if (_dark == dark) return;
    _dark = dark;
    _image?.dispose();
    _image = null;
    notifyListeners();
  }

  void setImage(ImageInfo image) {
    _image?.dispose();
    _image = image;
    notifyListeners();
  }

  void setEdgeFadeProgram(ui.FragmentProgram program) {
    _topFade = WallpaperEdgeFade(program, WallpaperFadeEdge.top);
    _bottomFade = WallpaperEdgeFade(program, WallpaperFadeEdge.bottom);
    notifyListeners();
  }

  void advance() => _motion.advance();

  /// 日间渐隐取纯渐变，负强度的夜间壁纸以黑色作为系统栏背板。
  void paintEdgeFade(
    Canvas canvas,
    RenderBox owner,
    Offset offset,
    Size size,
    WallpaperFadeEdge edge,
  ) {
    if (size.isEmpty) return;
    if (_dark) {
      WallpaperEdgeFade.paintDark(canvas, offset & size, edge);
      return;
    }
    final image = _image?.image;
    final fade = edge == WallpaperFadeEdge.top ? _topFade : _bottomFade;
    if (image == null || fade == null) return;
    final frame = _motion.frame;
    final index = frame.floor();
    fade.paint(canvas, offset & size, _boundsFor(owner, offset), image, (
      _frames[index],
      _frames[(index + 1) % _frames.length],
      _frameMix(frame) / 255,
    ));
  }

  Rect _boundsFor(RenderObject owner, Offset offset) {
    final wallpaper = _wallpaperBox();
    final transform = owner.getTransformTo(wallpaper);
    final position =
        MatrixUtils.getAsTranslation(transform) ??
        MatrixUtils.transformPoint(transform, Offset.zero);
    return (offset - position) & wallpaper.size;
  }

  /// 发送气泡按聊天区高度共用着色器，不随单条消息重新起算。
  void paintBubble(
    Canvas canvas,
    RenderBox owner,
    Path shape,
    List<Color> colors,
  ) {
    final bounds = _boundsFor(owner, Offset.zero);
    final key = (bounds.height, colors);
    if (_bubbleGradientKey != key) {
      _bubbleGradientKey = key;
      _bubbleGradient.shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, bounds.height),
        colors,
        [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)],
      );
    }
    canvas.save();
    canvas.clipPath(shape);
    canvas.translate(0, bounds.top);
    canvas.drawPaint(_bubbleGradient);
    canvas.restore();
  }

  void paint(Canvas canvas, Rect rect, WallpaperPattern? pattern) {
    final image = _image?.image;
    if (image == null || (_dark && pattern == null)) {
      canvas.drawRect(rect, _dark ? _nightFallback : _fallback);
      return;
    }
    final frame = _motion.frame;
    if (pattern == null) {
      _drawFrames(canvas, image, rect, frame);
      return;
    }
    final index = frame.floor();
    pattern.paint(
      canvas,
      rect,
      image,
      _frames[index],
      _frames[(index + 1) % _frames.length],
      _frameMix(frame) / 255,
      negativeIntensity: _dark ? .57 : 0,
    );
  }

  @override
  bool paintLabel(
    Canvas canvas,
    RenderObject owner,
    Offset offset,
    RRect shape, {
    required bool floating,
  }) {
    final image = _image?.image;
    if (image == null) {
      if (!_dark) return false;
      canvas.drawRRect(shape, _nightLabel);
      return true;
    }
    final bounds = _boundsFor(owner, offset);
    final frame = _motion.frame;
    final alpha = floating ? _floatingAlpha : 255;
    final filter = _dark ? _nightFilter : _dayFilter;

    canvas.save();
    canvas.clipRRect(shape);
    if (_frameMix(frame) == 0) {
      _drawFrames(canvas, image, bounds, frame, filter: filter, alpha: alpha);
    } else {
      // 先混合相邻渐变，再给标签取色。合成范围只覆盖标签。
      canvas.saveLayer(
        shape.outerRect,
        _labelLayer
          ..colorFilter = filter
          ..color = Color.fromARGB(alpha, 0, 0, 0),
      );
      _drawFrames(canvas, image, bounds, frame);
      canvas.restore();
    }
    canvas.restore();
    if (!_dark) canvas.drawRRect(shape, floating ? _floatingShade : _shade);
    return true;
  }

  static int _frameMix(double frame) => ((frame - frame.floor()) * 255).round();

  void _drawFrames(
    Canvas canvas,
    ui.Image image,
    Rect rect,
    double frame, {
    ColorFilter? filter,
    int alpha = 255,
  }) {
    if (_size != rect.size) {
      _size = rect.size;
      final fit = applyBoxFit(BoxFit.cover, _tile, rect.size);
      _crop = Alignment.center.inscribe(fit.source, Offset.zero & _tile);
    }
    final index = frame.floor();
    final mix = _frameMix(frame);
    _bitmap
      ..colorFilter = filter
      ..color = Color.fromARGB(alpha, 0, 0, 0);
    canvas.drawImageRect(image, _crop.shift(_frames[index]), rect, _bitmap);
    if (mix == 0) return;
    _bitmap.color = Color.fromARGB(mix, 0, 0, 0);
    final next = (index + 1) % _frames.length;
    canvas.drawImageRect(image, _crop.shift(_frames[next]), rect, _bitmap);
  }

  @override
  void dispose() {
    _motion.dispose();
    _topFade?.dispose();
    _bottomFade?.dispose();
    _image?.dispose();
    super.dispose();
  }
}

/// 原版用三张预先生成的渐变图在 500 毫秒内完成换色，途中不重新开始。
class _WallpaperMotion extends AnimationController {
  _WallpaperMotion(TickerProvider vsync)
    : super(
        vsync: vsync,
        value: 1,
        duration: const Duration(milliseconds: 500),
      );

  static const samples = 3;
  static const frameCount = 8 * samples;
  static const _curve = Cubic(.33, 0, 0, 1);
  int _startFrame = frameCount - samples;

  double get frame =>
      (_startFrame + _curve.transform(value) * samples) % frameCount;

  void advance() {
    if (isAnimating) return;
    _startFrame = (_startFrame + samples) % frameCount;
    forward(from: 0);
  }
}
