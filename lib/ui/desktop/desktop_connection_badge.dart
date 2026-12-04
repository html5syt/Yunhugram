import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../painting/cell_image.dart';
import '../painting/desktop_text.dart';
import '../controls/row_interaction.dart';
import '../theme/theme.dart';

part '../painting/desktop_connection_painter.dart';

/// 桌面列表的连接提示。短暂重连不显示，动画只重绘提示区域。
class TgDesktopConnectionBadge extends StatefulWidget {
  const TgDesktopConnectionBadge({
    required this.active,
    required this.label,
    required this.countdownLabel,
    required this.retryLabel,
    required this.onRetry,
    this.retryAtMs,
    super.key,
  });

  final bool active;
  final String label, retryLabel;
  final int? retryAtMs;
  final String Function(int seconds) countdownLabel;
  final VoidCallback onRetry;

  @override
  State<TgDesktopConnectionBadge> createState() =>
      _DesktopConnectionBadgeState();
}

class _DesktopConnectionBadgeState extends State<TgDesktopConnectionBadge>
    with TickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 150);
  static const _shortWaitMs = 4000;
  late final AnimationController _slide, _expand, _spin;
  final _imageRevision = ValueNotifier(0);
  final _retryHighlight = ValueNotifier(false);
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
    _retryHighlight,
  ]);
  final _text = TextPainter(maxLines: 1, ellipsis: '…');
  final _retryText = TextPainter(maxLines: 1, ellipsis: '…');
  Timer? _delay, _countdown;
  int? _seconds;
  bool get _expanded => _hover || _seconds != null;
  bool _visible = false, _hover = false;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _slide = AnimationController(vsync: this, duration: _duration)
      ..addStatusListener(_visibilityChanged);
    _expand = AnimationController(vsync: this, duration: _duration)
      ..addStatusListener(_retryBecameVisible);
    _spin = AnimationController(vsync: this);
    _watchDeadline();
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
        _expand.value = _expanded ? 1 : 0;
        _slide.value = widget.active ? 1 : 0;
      }
    }
  }

  @override
  void didUpdateWidget(TgDesktopConnectionBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    final deadlineChanged = oldWidget.retryAtMs != widget.retryAtMs;
    if (deadlineChanged || oldWidget.active != widget.active) {
      _watchDeadline();
      if (_visible) _updateExpansion();
    }
    if (widget.active) {
      if (!oldWidget.active && _visible) {
        _show();
      } else if (!oldWidget.active || (!_visible && _seconds != null)) {
        _schedule();
      }
    } else if (oldWidget.active) {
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

  /// 短等待继续显示连接中；长等待保留倒计时直至核心开始连接。
  void _watchDeadline() {
    _countdown?.cancel();
    _seconds = null;
    _retryHighlight.value = false;
    final deadline = widget.retryAtMs;
    if (!widget.active || deadline == null) return;
    if (_remainingMs(deadline) <= _shortWaitMs) return;
    _tickCountdown(deadline);
  }

  int _remainingMs(int deadline) =>
      deadline - DateTime.now().millisecondsSinceEpoch;

  void _tickCountdown(int deadline) {
    final remaining = _remainingMs(deadline);
    _seconds = math.max(1, (remaining / 1000).ceil());
    if (_seconds == 1) return;
    _countdown = Timer(Duration(milliseconds: (remaining - 1) % 1000 + 1), () {
      setState(() => _tickCountdown(deadline));
    });
  }

  void _schedule() {
    _delay?.cancel();
    _delay = Timer(
      _seconds == null ? const Duration(seconds: 1) : Duration.zero,
      _show,
    );
  }

  void _show() {
    setState(() => _visible = true);
    _bindImages();
    _updateSpinner();
    _updateExpansion();
    if (_reduced) {
      _slide.value = 1;
    } else {
      _slide.forward();
    }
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

  void _retryBecameVisible(AnimationStatus status) {
    if (status == AnimationStatus.completed && _seconds != null) {
      setState(() {});
    }
  }

  void _visibilityChanged(AnimationStatus status) {
    _retryBecameVisible(status);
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
    final expanded = _expanded;
    _hover = value;
    if (_expanded == expanded) return;
    setState(_updateExpansion);
  }

  void _updateExpansion() {
    if (_reduced) {
      _expand.value = _expanded ? 1 : 0;
    } else if (_expanded) {
      _expand.forward();
    } else {
      _expand.reverse();
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _countdown?.cancel();
    _slide.dispose();
    _expand.dispose();
    _spin.dispose();
    _text.dispose();
    _retryText.dispose();
    _retryHighlight.dispose();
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
    final seconds = _seconds;
    final label = seconds == null
        ? widget.label
        : widget.countdownLabel(seconds);
    return LayoutBuilder(
      builder: (_, constraints) {
        final available = math.max(0.0, constraints.maxWidth - 2 * _textInset);
        var retryWidth = 0.0;
        if (seconds != null && available > 2 * _retryPadding) {
          _retryText
            ..text = TextSpan(
              text: widget.retryLabel,
              style: tgDesktopText(13, palette.accentText),
            )
            ..textDirection = direction
            ..textScaler = scaler
            ..layout(maxWidth: available - 2 * _retryPadding);
          retryWidth = _retryText.width.ceilToDouble() + 2 * _retryPadding;
        }
        _text
          ..text = TextSpan(
            text: label,
            style: tgDesktopText(
              13,
              palette.brightness == Brightness.dark
                  ? const Color(0xff708499)
                  : const Color(0xff999999),
            ),
          )
          ..textDirection = direction
          ..textScaler = scaler
          ..layout(maxWidth: math.max(0, available - retryWidth));
        final width = math.min(
          2 * _textInset + _text.width.ceil() + retryWidth,
          constraints.maxWidth,
        );
        return Semantics(
          label: label,
          liveRegion: seconds == null,
          container: true,
          explicitChildNodes: true,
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
                        retry: retryWidth > 0 ? _retryText : null,
                        retryWidth: retryWidth,
                        retryHighlight: _retryHighlight,
                        linkColor: palette.accentText,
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
                      width: _expanded ? width : _desktopStatusWidth,
                      height: _desktopStatusWidth,
                    ),
                  ),
                ),
                if (retryWidth > 0 && _expand.isCompleted && _slide.isCompleted)
                  PositionedDirectional(
                    end: _textInset,
                    top: 2,
                    bottom: 2,
                    width: retryWidth,
                    child: TgRowInteraction(
                      label: widget.retryLabel,
                      onTap: widget.onRetry,
                      highlight: _retryHighlight,
                      child: const SizedBox.expand(),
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
