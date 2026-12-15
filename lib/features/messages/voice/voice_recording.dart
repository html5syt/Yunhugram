import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/platform.dart';
import '../../../ui/theme/theme.dart';
import 'voice_draft.dart';
import 'voice_preview_strip.dart';

/// 输入栏只监听模式变化，录音反馈直接重绘。
class ChatVoiceRecording extends ValueNotifier<bool> {
  ChatVoiceRecording() : super(false);

  final frames = ValueNotifier<Duration>(Duration.zero);
  final draft = ValueNotifier<ChatVoiceDraft?>(null);
  double level = 0, slide = 0, lift = 0;
  bool locked = false;
  VoidCallback? cancel;

  void begin({required bool handsFree, required VoidCallback onCancel}) {
    level = slide = lift = 0;
    locked = handsFree;
    cancel = onCancel;
    frames.value = Duration.zero;
    value = true;
  }

  void end() {
    cancel = null;
    value = false;
  }

  @override
  void dispose() {
    draft.dispose();
    frames.dispose();
    super.dispose();
  }
}

/// 录音计时、提示和取消热区与空白输入框共用背景。
class ChatVoiceStrip extends StatefulWidget {
  const ChatVoiceStrip({
    required this.recording,
    required this.strings,
    super.key,
  });

  final ChatVoiceRecording recording;
  final Strings strings;

  @override
  State<ChatVoiceStrip> createState() => _ChatVoiceStripState();
}

class _ChatVoiceStripState extends State<ChatVoiceStrip> {
  final _timer = TgTextLayout(), _hint = TgTextLayout();

  @override
  void dispose() {
    _timer.dispose();
    _hint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.recording.draft,
    builder: (context, draft, child) => AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: draft == null
          ? KeyedSubtree(key: const ValueKey('voice_live'), child: child!)
          : ChatVoicePreviewStrip(
              key: ObjectKey(draft),
              draft: draft,
              strings: widget.strings,
              onDelete: () => widget.recording.cancel?.call(),
            ),
    ),
    child: _live(context),
  );

  Widget _live(BuildContext context) {
    final palette = TgTheme.of(context);
    final cancel = widget.strings('voiceCancel');
    void onCancel() => widget.recording.cancel?.call();
    return Semantics(
      label: cancel,
      button: true,
      onTap: onCancel,
      child: GestureDetector(
        onTap: onCancel,
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(double.infinity, tgIsDesktopLayout(context) ? 46 : 44),
            painter: _StripPainter(
              widget.recording,
              _timer,
              _hint,
              slideLabel: widget.strings('voiceSlideCancel'),
              cancelLabel: cancel,
              environment: (
                direction: Directionality.of(context),
                scale: MediaQuery.textScalerOf(context),
                locale: Localizations.maybeLocaleOf(context),
              ),
              color: tgIsDesktopLayout(context)
                  ? palette.desktopComposer.ink
                  : palette.chat.composer.ink,
              secondary: tgIsDesktopLayout(context)
                  ? palette.desktopComposer.hint
                  : palette.chat.composer.hint,
              accent: tgIsDesktopLayout(context)
                  ? palette.desktopComposer.send
                  : palette.chat.composer.send,
              dot: palette.errorText,
              reduce: MediaQuery.disableAnimationsOf(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter(
    this.recording,
    this.timer,
    this.hint, {
    required this.slideLabel,
    required this.cancelLabel,
    required this.environment,
    required this.color,
    required this.secondary,
    required this.accent,
    required this.dot,
    required this.reduce,
  }) : super(repaint: recording.frames);

  final ChatVoiceRecording recording;
  final TgTextLayout timer, hint;
  final CellEnvironment environment;
  final String slideLabel, cancelLabel;
  final Color color, secondary, accent, dot;
  final bool reduce;
  final _paint = Paint();
  final _arrow = Path();
  int _time = -1;
  String _stamp = '';

  @override
  void paint(Canvas canvas, Size size) {
    final ms = recording.frames.value.inMilliseconds;
    final cy = size.height / 2;
    final rtl = environment.direction == TextDirection.rtl;
    double x(double fromStart) => rtl ? size.width - fromStart : fromStart;
    double start(double fromStart, double width) =>
        x(fromStart) - (rtl ? width : 0);
    final phase = ms % 1200 / 600;
    canvas.drawCircle(
      Offset(x(20), cy),
      5,
      _paint
        ..color = dot.withValues(
          alpha: reduce ? 1 : 0.22 + 0.78 * (phase - 1).abs(),
        ),
    );

    final time = ms ~/ 10;
    if (time != _time) {
      _time = time;
      _stamp =
          '${time ~/ 6000}:${(time ~/ 100 % 60).toString().padLeft(2, '0')},${(time % 100).toString().padLeft(2, '0')}';
    }
    timer.layout(
      _stamp,
      Tg.text(
        15,
        color: color,
      ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      environment,
      size.width - 36,
    );
    timer.paint(canvas, Offset(start(34, timer.width), cy - timer.height / 2));

    final edge = 48 + timer.width;
    final locked = recording.locked;
    final arrowWidth = locked ? 0.0 : 14.0;
    final room = size.width - edge - arrowWidth - 12;
    if (room < 12) return;
    hint.layout(
      locked ? cancelLabel : slideLabel,
      Tg.text(14, color: locked ? accent : secondary),
      environment,
      room,
    );
    final nudge = locked || reduce
        ? 0.0
        : 4 * (1 + math.sin(ms * math.pi / 700));
    final hintOrigin =
        edge +
        math.max(0.0, (room - hint.width) / 2 - nudge - recording.slide * 20);
    if (!locked) {
      _arrow
        ..reset()
        ..moveTo(x(hintOrigin + 7), cy - 4)
        ..lineTo(x(hintOrigin + 3), cy)
        ..lineTo(x(hintOrigin + 7), cy + 4);
      canvas.drawPath(
        _arrow,
        _paint
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.4
          ..color = secondary,
      );
      _paint.style = PaintingStyle.fill;
    }
    hint.paint(
      canvas,
      Offset(start(hintOrigin + arrowWidth, hint.width), cy - hint.height / 2),
    );
  }

  @override
  bool shouldRepaint(_StripPainter old) => true;
}

/// 录音圆、两层声波和向上锁定提示共用同一个画布。
class ChatVoiceCirclePainter extends CustomPainter {
  ChatVoiceCirclePainter(
    this.recording,
    this.accent,
    this.surface,
    this.ink,
    this.reduce,
  ) : super(repaint: recording.frames);

  final ChatVoiceRecording recording;
  final Color accent, surface, ink;
  final bool reduce;
  final _paint = Paint();
  final _path = Path();
  final _points = List<Offset>.filled(12, Offset.zero);
  static const diameter = 156.0;

  @override
  void paint(Canvas canvas, Size size) {
    final ms = recording.frames.value.inMilliseconds;
    final animation = reduce
        ? 1.0
        : const Cubic(.23, 1, .32, 1).transform((ms / 230).clamp(0, 1));
    final center = size.center(Offset.zero);
    final level = reduce ? 0.0 : recording.level;
    final shrink = 1 - recording.slide * .3;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(animation * shrink);
    _blob(canvas, 11, (ms / 420), 47 + 14 * level, (2 + 4 * level), .22);
    _blob(canvas, 12, -(ms / 570), 51 + 22 * level, (2 + 4 * level), .16);
    canvas.drawCircle(Offset.zero, 41 + 25 * level, _paint..color = accent);
    canvas.restore();

    if (recording.locked || recording.slide > .35) return;
    final y = center.dy - 124 + 28 * recording.lift + (1 - animation) * 22;
    final h = 62.0 - 16.0 * recording.lift;
    final bounds = Rect.fromCenter(
      center: Offset(center.dx, y),
      width: 36,
      height: h,
    );
    final pill = RRect.fromRectAndRadius(bounds, const Radius.circular(18));
    canvas.drawShadow(
      Path()..addRRect(pill),
      const Color(0x33000000),
      6,
      false,
    );
    canvas.drawRRect(
      pill,
      _paint
        ..style = PaintingStyle.fill
        ..color = surface.withValues(alpha: animation),
    );
    canvas.save();
    canvas.translate(center.dx, y);
    // 锁形图标仿照 Telegram 样式：上拉过程中锁梁下压并合拢。
    final lockY = -8.0 + 4.0 * recording.lift;
    final shackleLift = 2.5 * (1 - recording.lift);
    canvas.drawArc(
      Rect.fromLTWH(-4.2, lockY - 9.5 - shackleLift, 8.4, 9.5),
      math.pi,
      math.pi,
      false,
      _paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.65
        ..strokeCap = StrokeCap.round
        ..color = ink.withValues(alpha: animation),
    );
    canvas.drawLine(
      Offset(-4.2, lockY - 4.8 - shackleLift),
      Offset(-4.2, lockY - 0.5),
      _paint,
    );
    if (recording.lift > 0.35) {
      canvas.drawLine(
        Offset(4.2, lockY - 4.8 - shackleLift),
        Offset(4.2, lockY - 0.5),
        _paint,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(-6.2, lockY - 0.5, 12.4, 9.5),
        const Radius.circular(2.4),
      ),
      _paint..style = PaintingStyle.fill,
    );
    // 下方轻微跳动的上滑箭头。
    final chevronAlpha = (animation * (1 - recording.lift * 1.4)).clamp(0.0, 1.0);
    if (chevronAlpha > 0.02) {
      final bob = reduce ? 0.0 : 1.5 * math.sin(ms * math.pi / 480);
      _path
        ..reset()
        ..moveTo(-4.2, 16.5 + bob)
        ..lineTo(0, 12.2 + bob)
        ..lineTo(4.2, 16.5 + bob);
      canvas.drawPath(
        _path,
        _paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = ink.withValues(alpha: chevronAlpha * 0.72),
      );
    }
    canvas.restore();
  }

  void _blob(
    Canvas canvas,
    int count,
    double phase,
    double radius,
    double displacement,
    double opacity,
  ) {
    for (var i = 0; i < count; i++) {
      final a = 2 * math.pi * i / count;
      final r = radius + math.sin(a * 3 + phase) * displacement;
      _points[i] = Offset(math.cos(a) * r, math.sin(a) * r);
    }
    final start = Offset.lerp(_points[count - 1], _points.first, .5)!;
    _path
      ..reset()
      ..moveTo(start.dx, start.dy);
    for (var i = 0; i < count; i++) {
      final p = _points[i];
      final next = Offset.lerp(p, _points[(i + 1) % count], .5)!;
      _path.quadraticBezierTo(p.dx, p.dy, next.dx, next.dy);
    }
    canvas.drawPath(
      _path..close(),
      _paint..color = accent.withValues(alpha: opacity),
    );
  }

  @override
  bool shouldRepaint(ChatVoiceCirclePainter old) => true;
}
