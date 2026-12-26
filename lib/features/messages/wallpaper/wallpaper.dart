import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../ui/glass/glass_sampling.dart';
import '../../../ui/theme/preferences.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import 'wallpaper_edge_fade.dart';
import 'wallpaper_gradient.dart';
import 'wallpaper_pattern.dart';

/// 聊天壁纸单独绘制，滚动和输入不重绘壁纸，换色不重新布局消息。
class ChatWallpaper extends StatefulWidget {
  const ChatWallpaper({required this.updates, required this.child, super.key});
  final Listenable updates;
  final Widget child;

  static Future<ui.FragmentProgram>? _fadeProgramFuture;
  static ui.FragmentProgram? _cachedFadeProgram;

  static WallpaperGradient? gradientOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WallpaperScope>()?.gradient;

  /// 主页首帧完成后在后台预热聊天壁纸着色器与矢量图案遮罩，避免首次点进会话时卡顿。
  static Future<void> warmUp(int width) async {
    try {
      await Future.wait([
        _loadFadeProgram(),
        WallpaperPattern.warmUp(width),
      ]);
    } catch (_) {}
  }

  static Future<ui.FragmentProgram> _loadFadeProgram() =>
      _cachedFadeProgram != null
          ? Future.value(_cachedFadeProgram!)
          : (_fadeProgramFuture ??= ui.FragmentProgram.fromAsset(
              WallpaperEdgeFade.asset,
            ).then((p) {
              _cachedFadeProgram = p;
              return p;
            }));

  @override
  State<ChatWallpaper> createState() => _ChatWallpaperState();
}

class _ChatWallpaperState extends State<ChatWallpaper>
    with SingleTickerProviderStateMixin {
  static const _dayAsset = AssetImage(
    'assets/telegram/default_gradient_frames.webp',
  );
  static const _nightAsset = AssetImage(
    'assets/telegram/night_gradient_frames.webp',
  );
  late final _gradient = WallpaperGradient(
    this,
    () => context.findRenderObject()! as RenderBox,
  );
  ImageStream? _stream;
  WallpaperPattern? _pattern = WallpaperPattern.cached();
  late final _listener = ImageStreamListener(
    (image, _) => _gradient.setImage(image),
  );

  @override
  void initState() {
    super.initState();
    widget.updates.addListener(_advance);
    final cachedFade = ChatWallpaper._cachedFadeProgram;
    if (cachedFade != null) {
      _gradient.setEdgeFadeProgram(cachedFade);
    } else {
      _loadFade();
    }
  }

  Future<void> _loadFade() async {
    final program = await ChatWallpaper._loadFadeProgram();
    if (mounted) _gradient.setEdgeFadeProgram(program);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 键盘不改变壁纸大小，窗口缩放时复用已生成的图案遮罩。
    if (_stream == null && _pattern == null) {
      final width = View.of(context).display.size.shortestSide.round();
      _loadPattern(width);
    }
    final dark = TgTheme.of(context).brightness == Brightness.dark;
    _gradient.setDark(dark);
    final stream = (dark ? _nightAsset : _dayAsset).resolve(
      createLocalImageConfiguration(context),
    );
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  Future<void> _loadPattern(int width) async {
    final pattern = await WallpaperPattern.load(width);
    if (!mounted) {
      pattern.dispose();
      return;
    }
    setState(() => _pattern = pattern);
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
    _pattern?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final custom = TgPreferences.of(context).chatWallpaperUrl;
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final amoled = palette.isAmoledNight;
    Widget background = amoled
        ? const ColoredBox(color: Color(0xff000000))
        : CustomPaint(
            painter: _WallpaperPainter(_gradient, _pattern),
            isComplex: true,
          );
    if (custom.isNotEmpty) {
      final img = custom.startsWith('http://') || custom.startsWith('https://')
          ? Image.network(
              custom,
              headers: chatMediaHeaders,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => background,
            )
          : Image.file(
              File(custom),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => background,
            );
      background = dark
          ? Stack(
              fit: StackFit.expand,
              children: [img, const ColoredBox(color: Color(0x66000000))],
            )
          : img;
    }
    return Stack(
      alignment: Alignment.topLeft,
      fit: StackFit.expand,
      children: [
        TgGlassBoxSource(child: background),
        _WallpaperScope(gradient: _gradient, child: widget.child),
      ],
    );
  }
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
  final WallpaperPattern? pattern;

  @override
  void paint(Canvas canvas, Size size) {
    if (!size.isEmpty) gradient.paint(canvas, Offset.zero & size, pattern);
  }

  @override
  bool shouldRepaint(covariant _WallpaperPainter oldDelegate) =>
      oldDelegate.pattern != pattern || oldDelegate.gradient != gradient;
}
