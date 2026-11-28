import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'painting/cell_image.dart';
import 'theme.dart';

part 'painting/desktop_connection_painter.dart';

/// 桌面列表的连接提示。短暂重连不显示，动画只重绘提示区域。
class TgDesktopConnectionBadge extends StatefulWidget {
  const TgDesktopConnectionBadge({
    required this.active,
    required this.label,
    super.key,
  });

  final bool active;
  final String label;

  @override
  State<TgDesktopConnectionBadge> createState() =>
      _DesktopConnectionBadgeState();
}

class _DesktopConnectionBadgeState extends State<TgDesktopConnectionBadge>
    with TickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 150);
  late final AnimationController _slide, _expand, _spin;
  final _imageRevision = ValueNotifier(0);
  late final _images = List.generate(
    6,
    (_) => TgCellImage(() {
      _imageRevision.value++;
    }),
  );
  late final _repaint = Listenable.merge([
    _slide,
    _expand,
    _spin,
    _imageRevision,
  ]);
  final _text = TextPainter(maxLines: 1, ellipsis: '…');
  Timer? _delay;
  bool _visible = false, _hover = false;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _slide = AnimationController(vsync: this, duration: _duration)
      ..addStatusListener(_visibilityChanged);
    _expand = AnimationController(vsync: this, duration: _duration);
    _spin = AnimationController(vsync: this);
    if (widget.active) _schedule();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (_visible) {
      _bindImages();
      _updateSpinner();
      if (_reduced) {
        _expand.value = _hover ? 1 : 0;
        _slide.value = widget.active ? 1 : 0;
      }
    }
  }

  @override
  void didUpdateWidget(TgDesktopConnectionBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (widget.active) {
      _schedule();
    } else {
      _delay?.cancel();
      if (_visible) {
        if (_reduced) {
          _slide.value = 0;
        } else {
          _slide.reverse();
        }
      }
    }
  }

  void _schedule() {
    _delay = Timer(const Duration(seconds: 1), () {
      setState(() => _visible = true);
      _bindImages();
      _updateSpinner();
      if (_reduced) {
        _slide.value = 1;
      } else {
        _slide.forward();
      }
    });
  }

  void _bindImages() {
    const parts = ['left', 'right', 'body'];
    final config = createLocalImageConfiguration(context);
    for (var i = 0; i < _images.length; i++) {
      final part = parts[i % parts.length];
      final suffix = i < parts.length ? '_shadow' : '';
      _images[i].bind(
        AssetImage('assets/telegram/connecting_$part$suffix.png'),
        config,
      );
    }
  }

  void _updateSpinner() {
    if (_reduced) {
      _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat(period: const Duration(seconds: 3));
    }
  }

  void _visibilityChanged(AnimationStatus status) {
    if (status != AnimationStatus.dismissed || !_visible) return;
    _spin.stop();
    setState(() {
      _visible = false;
      _hover = false;
      _expand.value = 0;
    });
  }

  void _setHover(bool value) {
    if (_hover == value || !_visible) return;
    setState(() => _hover = value);
    if (_reduced) {
      _expand.value = value ? 1 : 0;
    } else if (value) {
      _expand.forward();
    } else {
      _expand.reverse();
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _slide.dispose();
    _expand.dispose();
    _spin.dispose();
    _text.dispose();
    for (final image in _images) {
      image.unbind();
    }
    _imageRevision.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final palette = TgTheme.of(context);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (_, constraints) {
        _text
          ..text = TextSpan(
            text: widget.label,
            style: TextStyle(
              fontFamily: 'TelegramDesktop',
              fontSize: 13,
              color: palette.brightness == Brightness.dark
                  ? const Color(0xff708499)
                  : const Color(0xff999999),
            ),
          )
          ..textDirection = direction
          ..textScaler = scaler
          ..layout(
            maxWidth: math.max(
              0,
              constraints.maxWidth - _desktopStatusWidth - 36,
            ),
          );
        final width = math.min(
          _desktopStatusWidth + 36 + _text.width.ceil(),
          constraints.maxWidth,
        );
        return Semantics(
          label: widget.label,
          liveRegion: true,
          container: true,
          child: SizedBox(
            width: width,
            height: _desktopStatusWidth,
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _DesktopConnectionPainter(
                        repaint: _repaint,
                        slide: _slide,
                        expand: _expand,
                        spin: _spin,
                        images: _images,
                        text: _text,
                        fill: palette.desktopHeader.surface,
                        ink: palette.desktopMenu.icon,
                        direction: direction,
                        reduced: _reduced,
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: MouseRegion(
                    opaque: false,
                    onEnter: (_) => _setHover(true),
                    onExit: (_) => _setHover(false),
                    child: SizedBox(
                      width: _hover ? width : _desktopStatusWidth,
                      height: _desktopStatusWidth,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
