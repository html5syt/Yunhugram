import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';

/// 壁纸单独绘制，滚动或输入时不重画。
/// 暂时只显示渐变的初始画面，发送消息或做手势时不播放壁纸动画。
class ChatWallpaper extends StatefulWidget {
  const ChatWallpaper({super.key});

  @override
  State<ChatWallpaper> createState() => _ChatWallpaperState();
}

class _ChatWallpaperState extends State<ChatWallpaper> {
  final _gradient = const AssetImage('assets/telegram/default_gradient.png');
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

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    _pattern?.picture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _WallpaperPainter(_image?.image, _pattern),
      isComplex: true,
    ),
  );
}

class _WallpaperPainter extends CustomPainter {
  _WallpaperPainter(this.image, this.pattern);
  final ui.Image? image;
  final PictureInfo? pattern;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final gradient = image;
    if (gradient != null) {
      paintImage(
        canvas: canvas,
        rect: rect,
        image: gradient,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.low,
      );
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
      oldDelegate.image != image || oldDelegate.pattern != pattern;
}
