import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../ui/theme/preferences.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import 'desktop_wallpaper_pattern.dart';

/// 以整个聊天栏为壁纸坐标系，滚动和输入不重绘壁纸。
class DesktopChatWallpaper extends StatefulWidget {
  const DesktopChatWallpaper({
    required this.updates,
    required this.child,
    super.key,
  });

  final Listenable updates;
  final Widget child;

  @override
  State<DesktopChatWallpaper> createState() => _DesktopChatWallpaperState();
}

class _DesktopChatWallpaperState extends State<DesktopChatWallpaper>
    with SingleTickerProviderStateMixin {
  static const _dayFallback = Color(0xff87b489);
  // 取内置深色主题中 background.png 的唯一像素；AMOLED 夜间主题使用纯黑。
  static const _night = Color(0xff0e1621);
  static const _amoledNight = Color(0xff000000);
  static const _assetPrefix = 'assets/telegram/desktop_wallpaper_';
  late final AnimationController _fade;
  late final _gradients = _WallpaperTexture(_ready);
  late final _pattern = _WallpaperTexture(_ready);
  ui.FragmentProgram? _program;
  DesktopWallpaperPattern? _drawing;
  var _preparing = false;
  var _dark = false;
  var _amoled = false;
  var _disableAnimations = false;
  var _step = 0;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1,
    );
    widget.updates.addListener(_rotate);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (_disableAnimations && _fade.isAnimating) _fade.value = 1;
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    _amoled = palette.isAmoledNight;
    if (dark != _dark) {
      _dark = dark;
      _step = 0;
      _fade.value = 1;
    }
    if (!_dark && !_preparing) {
      _preparing = true;
      final config = createLocalImageConfiguration(context);
      _gradients.resolve(
        const AssetImage('${_assetPrefix}gradients.webp'),
        config,
      );
      _pattern.resolve(const AssetImage('${_assetPrefix}pattern.webp'), config);
      _loadProgram();
    }
  }

  Future<void> _loadProgram() async {
    final program = await ui.FragmentProgram.fromAsset(
      DesktopWallpaperPattern.asset,
    );
    if (!mounted) return;
    _program = program;
    _ready();
  }

  void _ready() {
    final program = _program;
    final gradients = _gradients.image;
    final pattern = _pattern.image;
    if (program == null || gradients == null || pattern == null) return;
    setState(() {
      _drawing?.dispose();
      _drawing = DesktopWallpaperPattern(program, gradients, pattern);
    });
  }

  void _rotate() {
    if (_dark || _drawing == null || _fade.isAnimating) return;
    _step++;
    if (_disableAnimations) {
      _fade.value = 1;
    } else {
      _fade.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(covariant DesktopChatWallpaper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.updates != widget.updates) {
      oldWidget.updates.removeListener(_rotate);
      widget.updates.addListener(_rotate);
    }
  }

  @override
  void dispose() {
    widget.updates.removeListener(_rotate);
    _fade.dispose();
    _drawing?.dispose();
    _gradients.dispose();
    _pattern.dispose();
    super.dispose();
  }

  Color get _darkBg => _amoled ? _amoledNight : _night;

  Widget _buildCustomWallpaper(String source) {
    final Widget img = source.startsWith('http://') || source.startsWith('https://')
        ? Image.network(
            source,
            headers: chatMediaHeaders,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) =>
                ColoredBox(color: _dark ? _darkBg : _dayFallback),
          )
        : Image.file(
            File(source),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) =>
                ColoredBox(color: _dark ? _darkBg : _dayFallback),
          );
    if (!_dark) return img;
    return Stack(
      fit: StackFit.expand,
      children: [img, const ColoredBox(color: Color(0x66000000))],
    );
  }

  @override
  Widget build(BuildContext context) {
    final custom = TgPreferences.of(context).chatWallpaperUrl;
    final drawing = _dark ? null : _drawing;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: custom.isNotEmpty
              ? _buildCustomWallpaper(custom)
              : drawing == null
              ? ColoredBox(color: _dark ? _darkBg : _dayFallback)
              : CustomPaint(
                  painter: _DesktopWallpaperPainter(
                    drawing,
                    _fade,
                    () => _step,
                    MediaQuery.devicePixelRatioOf(context),
                  ),
                  isComplex: true,
                ),
        ),
        widget.child,
      ],
    );
  }
}

class _DesktopWallpaperPainter extends CustomPainter {
  _DesktopWallpaperPainter(this.drawing, this.fade, this.step, this.ratio)
    : super(repaint: fade);

  final DesktopWallpaperPattern drawing;
  final Animation<double> fade;
  final int Function() step;
  final double ratio;

  @override
  void paint(Canvas canvas, Size size) =>
      drawing.paint(canvas, size, ratio, step(), fade.value);

  @override
  bool shouldRepaint(covariant _DesktopWallpaperPainter oldDelegate) =>
      drawing != oldDelegate.drawing || ratio != oldDelegate.ratio;
}

/// 使用 Flutter 的图片缓存；每个壁纸只持有自己的纹理引用。
class _WallpaperTexture {
  _WallpaperTexture(this.onReady);

  final VoidCallback onReady;
  ImageStream? _stream;
  ImageInfo? _info;
  ui.Image? get image => _info?.image;
  late final _listener = ImageStreamListener((info, _) {
    _info?.dispose();
    _info = info;
    onReady();
  });

  void resolve(AssetImage asset, ImageConfiguration configuration) {
    _stream = asset.resolve(configuration)..addListener(_listener);
  }

  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
  }
}
