import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';

import '../../ui/service_label.dart';
import 'wallpaper_gradient.dart';

/// 聊天壁纸单独绘制，滚动和输入不重绘壁纸，换色不重新布局消息。
class ChatWallpaper extends StatefulWidget {
  const ChatWallpaper({required this.updates, required this.child, super.key});
  final Listenable updates;
  final Widget child;

  static TgServiceLabelSurface? labelSurfaceOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WallpaperScope>()?.gradient;

  @override
  State<ChatWallpaper> createState() => _ChatWallpaperState();
}

class _ChatWallpaperState extends State<ChatWallpaper>
    with SingleTickerProviderStateMixin {
  static const _asset = AssetImage(
    'assets/telegram/default_gradient_frames.png',
  );
  late final _gradient = WallpaperGradient(
    this,
    () => context.findRenderObject()! as RenderBox,
  );
  ImageStream? _stream;
  PictureInfo? _pattern;
  late final _listener = ImageStreamListener(
    (image, _) => _gradient.setImage(image),
  );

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
    final stream = _asset.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  void _advance() {
    if (!MediaQuery.disableAnimationsOf(context)) _gradient.advance();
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
    _stream?.removeListener(_listener);
    _gradient.dispose();
    _pattern?.picture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.topLeft,
    fit: StackFit.expand,
    children: [
      RepaintBoundary(
        child: CustomPaint(
          painter: _WallpaperPainter(_gradient, _pattern),
          isComplex: true,
        ),
      ),
      _WallpaperScope(gradient: _gradient, child: widget.child),
    ],
  );
}

class _WallpaperScope extends InheritedWidget {
  const _WallpaperScope({required this.gradient, required super.child});
  final WallpaperGradient gradient;

  @override
  bool updateShouldNotify(_WallpaperScope oldWidget) =>
      oldWidget.gradient != gradient;
}

class _WallpaperPainter extends CustomPainter {
  _WallpaperPainter(this.gradient, this.pattern) : super(repaint: gradient);
  final WallpaperGradient gradient;
  final PictureInfo? pattern;
  static final _patternPaint = Paint()
    ..color = const Color(0x56000000)
    ..blendMode = BlendMode.softLight;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    gradient.paint(canvas, rect);
    final artwork = pattern;
    if (artwork == null) return;
    final fitted = applyBoxFit(BoxFit.cover, artwork.size, size);
    final src = Alignment.center.inscribe(
      fitted.source,
      Offset.zero & artwork.size,
    );
    canvas.save();
    canvas.clipRect(rect);
    canvas.saveLayer(rect, _patternPaint);
    canvas.scale(size.width / src.width, size.height / src.height);
    canvas.translate(-src.left, -src.top);
    canvas.drawPicture(artwork.picture);
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WallpaperPainter oldDelegate) =>
      oldDelegate.pattern != pattern || oldDelegate.gradient != gradient;
}
