import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';

/// 壁纸单独绘制。滚动和输入不会触发重绘，换色也不会重新布局消息。
class ChatWallpaper extends StatefulWidget {
  const ChatWallpaper({required this.updates, super.key});
  final Listenable updates;

  @override
  State<ChatWallpaper> createState() => _ChatWallpaperState();
}

class _ChatWallpaperState extends State<ChatWallpaper>
    with SingleTickerProviderStateMixin {
  static const _gradient = AssetImage(
    'assets/telegram/default_gradient_frames.png',
  );
  late final _motion = _WallpaperMotion(this);
  ImageStream? _stream;
  ImageInfo? _image;
  PictureInfo? _pattern;
  late final _listener = ImageStreamListener((image, _) {
    _image?.dispose();
    setState(() => _image = image);
  });

  @override
  void initState() {
    super.initState();
    widget.updates.addListener(_advance);
    vg
        .loadPicture(
          const AssetBytesLoader('assets/telegram/default_pattern.vec'),
          null,
        )
        .then((pattern) {
          if (!mounted) {
            pattern.picture.dispose();
            return;
          }
          setState(() => _pattern = pattern);
        });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stream = _gradient.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  void _advance() {
    if (!MediaQuery.disableAnimationsOf(context)) _motion.advance();
  }

  @override
  void didUpdateWidget(covariant ChatWallpaper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.updates != widget.updates) {
      oldWidget.updates.removeListener(_advance);
      widget.updates.addListener(_advance);
    }
  }

  @override
  void dispose() {
    widget.updates.removeListener(_advance);
    _motion.dispose();
    _stream?.removeListener(_listener);
    _image?.dispose();
    _pattern?.picture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _WallpaperPainter(_image?.image, _pattern, _motion),
      isComplex: true,
    ),
  );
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

class _WallpaperPainter extends CustomPainter {
  _WallpaperPainter(this.image, this.pattern, this.motion)
    : super(repaint: motion);
  final ui.Image? image;
  final PictureInfo? pattern;
  final _WallpaperMotion motion;
  final _bitmapPaint = Paint()..filterQuality = FilterQuality.low;
  static const _tile = Size(60, 80);
  static final _frames = List<Offset>.generate(
    _WallpaperMotion.frameCount,
    (i) => Offset(1 + (i % 6) * 62.0, 1 + (i ~/ 6) * 82.0),
  );

  void _paintGradient(Canvas canvas, ui.Image gradient, Rect rect) {
    final frame = motion.frame;
    final index = frame.floor();
    final mix = ((frame - index) * 255).round();
    final fitted = applyBoxFit(BoxFit.cover, _tile, rect.size);
    final crop = Alignment.center.inscribe(fitted.source, Offset.zero & _tile);
    _bitmapPaint.color = const Color(0xff000000);
    canvas.drawImageRect(
      gradient,
      crop.shift(_frames[index]),
      rect,
      _bitmapPaint,
    );
    if (mix == 0) return;
    _bitmapPaint.color = Color.fromARGB(mix, 0, 0, 0);
    final next = (index + 1) % _frames.length;
    canvas.drawImageRect(
      gradient,
      crop.shift(_frames[next]),
      rect,
      _bitmapPaint,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final gradient = image;
    if (gradient != null) {
      _paintGradient(canvas, gradient, rect);
    } else {
      canvas.drawRect(rect, Paint()..color = const Color(0xffb3c498));
    }
    final artwork = pattern;
    if (artwork == null) return;
    final fitted = applyBoxFit(BoxFit.cover, artwork.size, size);
    final src = Alignment.center.inscribe(
      fitted.source,
      Offset.zero & artwork.size,
    );
    canvas.save();
    canvas.clipRect(rect);
    canvas.saveLayer(
      rect,
      Paint()
        ..color = const Color(0x56000000)
        ..blendMode = BlendMode.softLight,
    );
    canvas.scale(size.width / src.width, size.height / src.height);
    canvas.translate(-src.left, -src.top);
    canvas.drawPicture(artwork.picture);
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WallpaperPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.pattern != pattern ||
      oldDelegate.motion != motion;
}
