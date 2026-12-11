import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';

import '../theme/theme.dart';

/// 绘制 38dp 的发送圆钮和原版纸飞机。动画帧不更新布局或辅助朗读。
class TgComposerSend extends StatefulWidget {
  const TgComposerSend({
    required this.hasDraft,
    required this.sending,
    required this.label,
    required this.onSend,
    required this.fill,
    super.key,
  });

  final ValueListenable<bool> hasDraft, sending;
  final String label;
  final VoidCallback onSend;
  final Color fill;

  @override
  State<TgComposerSend> createState() => _TgComposerSendState();
}

class _TgComposerSendState extends State<TgComposerSend>
    with TickerProviderStateMixin {
  late final _visibility = AnimationController(vsync: this);
  late final _rotation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late final _repaint = Listenable.merge([_visibility, _rotation, _highlight]);
  final _highlight = ValueNotifier(false);
  PictureInfo? _plane;
  bool _visible = false, _busy = false, _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _busy = widget.sending.value;
    _visible = widget.hasDraft.value || _busy;
    _visibility.value = _visible ? 1 : 0;
    widget.hasDraft.addListener(_sync);
    widget.sending.addListener(_sync);
    vg
        .loadPicture(
          const AssetBytesLoader('assets/telegram/send_plane_24.vec'),
          null,
        )
        .then((plane) {
          if (!mounted) {
            plane.picture.dispose();
            return;
          }
          setState(() => _plane = plane);
        });
  }

  @override
  void didUpdateWidget(TgComposerSend oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hasDraft == widget.hasDraft &&
        oldWidget.sending == widget.sending) {
      return;
    }
    oldWidget.hasDraft.removeListener(_sync);
    oldWidget.sending.removeListener(_sync);
    widget.hasDraft.addListener(_sync);
    widget.sending.addListener(_sync);
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _visibility.value = _visible ? 1 : 0;
    _updateRotation();
  }

  // 只在草稿从空白变为可发送，或请求状态改变时更新交互。
  void _sync() {
    final busy = widget.sending.value;
    final visible = widget.hasDraft.value || busy;
    if (_visible == visible && _busy == busy) return;
    if (_visible != visible) {
      final target = visible ? 1.0 : 0.0;
      if (_reduceMotion) {
        _visibility.value = target;
      } else {
        _visibility.animateTo(
          target,
          duration: Duration(milliseconds: visible ? 220 : 150),
          curve: const Cubic(.23, 1, .32, 1),
        );
      }
    }
    setState(() {
      _visible = visible;
      _busy = busy;
    });
    _updateRotation();
  }

  void _updateRotation() {
    if (_busy && !_reduceMotion) {
      if (!_rotation.isAnimating) _rotation.repeat();
    } else {
      _rotation.reset();
    }
  }

  @override
  void dispose() {
    widget.hasDraft.removeListener(_sync);
    widget.sending.removeListener(_sync);
    _plane?.picture.dispose();
    _visibility.dispose();
    _rotation.dispose();
    _highlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _visible && !_busy;
    final activate = enabled ? widget.onSend : null;
    return ExcludeSemantics(
      excluding: !_visible,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.label,
        child: FocusableActionDetector(
          enabled: enabled,
          mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
          onShowFocusHighlight: (focused) => _highlight.value = focused,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                activate?.call();
                return null;
              },
            ),
          },
          child: TextFieldTapRegion(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: activate,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: const Size.square(44),
                  painter: _SendPainter(
                    _visibility,
                    _rotation,
                    _highlight,
                    _busy,
                    _plane,
                    widget.fill,
                    _repaint,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SendPainter extends CustomPainter {
  _SendPainter(
    this.visibility,
    this.rotation,
    this.highlight,
    this.busy,
    this.plane,
    this.fill,
    Listenable repaint,
  ) : super(repaint: repaint);

  final Animation<double> visibility, rotation;
  final ValueListenable<bool> highlight;
  final bool busy;
  final PictureInfo? plane;
  final Color fill;
  final _paint = Paint();
  static const _radius = 19.0;

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = visibility.value;
    if (opacity == 0) return;
    final scale = .1 + .9 * opacity;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    _paint
      ..color = fill.withValues(alpha: opacity)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset.zero, _radius, _paint);
    if (busy || highlight.value) {
      _paint
        ..color = Tg.background.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      if (highlight.value) canvas.drawCircle(Offset.zero, 16, _paint);
      if (busy) {
        canvas.drawArc(
          const Rect.fromLTWH(-9, -9, 18, 18),
          rotation.value * 2 * math.pi,
          1.5 * math.pi,
          false,
          _paint,
        );
      }
    }
    if (plane case final icon? when !busy) {
      const target = 22.0;
      final longest = math.max(icon.size.width, icon.size.height);
      final iconScale = longest > 0 ? target / longest : 1.0;
      canvas.save();
      canvas.translate(1.0, 0.0);
      canvas.scale(iconScale);
      canvas.translate(-icon.size.width / 2, -icon.size.height / 2);
      if (opacity < 1) {
        _paint.color = Tg.background.withValues(alpha: opacity);
        canvas.saveLayer(Offset.zero & icon.size, _paint);
      }
      canvas.drawPicture(icon.picture);
      if (opacity < 1) canvas.restore();
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SendPainter old) =>
      old.busy != busy || old.plane != plane || old.fill != fill;
}
