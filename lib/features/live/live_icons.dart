import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'live_models.dart';

/// 复刻 Telegram 原版视频通话专属矢量图标（屏幕共享、窗口置顶、侧栏切换、挂断、话筒/扬声器）。
enum LiveVectorIconKind {
  screenShare,
  pinWindow,
  sidebarToggle,
  videoCamera,
  videoCameraOff,
  micOn,
  micOff,
  speakerOn,
  speakerOff,
  hangUp,
  chatBubble,
  noiseSuppression,
  close,
  fullscreen,
  exitFullscreen,
}

class LiveVectorIcon extends StatelessWidget {
  const LiveVectorIcon(
    this.kind, {
    this.size = 22,
    this.color = const Color(0xffffffff),
    this.filled = false,
    super.key,
  });

  final LiveVectorIconKind kind;
  final double size;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _LiveVectorIconPainter(kind, color, filled),
    ),
  );
}

class _LiveVectorIconPainter extends CustomPainter {
  const _LiveVectorIconPainter(this.kind, this.color, this.filled);

  final LiveVectorIconKind kind;
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.085).clamp(1.4, 2.2)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    switch (kind) {
      case LiveVectorIconKind.screenShare:
        _paintScreenShare(canvas, w, h, stroke, fill);
      case LiveVectorIconKind.pinWindow:
        _paintPinWindow(canvas, w, h, stroke, fill);
      case LiveVectorIconKind.sidebarToggle:
        _paintSidebarToggle(canvas, w, h, stroke, fill);
      case LiveVectorIconKind.videoCamera:
        _paintCamera(canvas, w, h, fill, stroke, off: false);
      case LiveVectorIconKind.videoCameraOff:
        _paintCamera(canvas, w, h, fill, stroke, off: true);
      case LiveVectorIconKind.micOn:
        _paintMic(canvas, w, h, stroke, fill, off: false);
      case LiveVectorIconKind.micOff:
        _paintMic(canvas, w, h, stroke, fill, off: true);
      case LiveVectorIconKind.speakerOn:
        _paintSpeaker(canvas, w, h, stroke, fill, off: false);
      case LiveVectorIconKind.speakerOff:
        _paintSpeaker(canvas, w, h, stroke, fill, off: true);
      case LiveVectorIconKind.hangUp:
        _paintHangUp(canvas, w, h, fill);
      case LiveVectorIconKind.chatBubble:
        _paintChatBubble(canvas, w, h, fill);
      case LiveVectorIconKind.noiseSuppression:
        _paintNoiseWave(canvas, w, h, stroke, off: !filled);
      case LiveVectorIconKind.close:
        _paintClose(canvas, w, h, stroke);
      case LiveVectorIconKind.fullscreen:
        _paintFullscreen(canvas, w, h, stroke, exit: false);
      case LiveVectorIconKind.exitFullscreen:
        _paintFullscreen(canvas, w, h, stroke, exit: true);
    }
  }

  /// 对照 Telegram Desktop `call_share_screen`：双层窗口/显示器叠加加内部转发共享箭头。
  void _paintScreenShare(Canvas c, double w, double h, Paint stroke, Paint fill) {
    final back = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.10, h * 0.14, w * 0.62, h * 0.48),
      Radius.circular(w * 0.11),
    );
    c.drawRRect(back, stroke);

    final frontRect = Rect.fromLTWH(w * 0.26, h * 0.30, w * 0.64, h * 0.54);
    final front = RRect.fromRectAndRadius(frontRect, Radius.circular(w * 0.11));
    c.drawRRect(front, fill);

    // 在前景窗口内镂空反色箭头，使图标清晰贴合 Telegram 屏幕共享样式。
    c.saveLayer(frontRect.inflate(2), Paint());
    c.drawRRect(front, fill);
    final clear = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.088).clamp(1.5, 2.2)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final arrow = Path()
      ..moveTo(w * 0.42, h * 0.69)
      ..quadraticBezierTo(w * 0.45, h * 0.54, w * 0.66, h * 0.54);
    c.drawPath(arrow, clear);
    final head = Path()
      ..moveTo(w * 0.59, h * 0.45)
      ..lineTo(w * 0.70, h * 0.54)
      ..lineTo(w * 0.59, h * 0.63);
    c.drawPath(head, clear);
    c.restore();
  }

  /// 对照 Telegram Desktop 标题栏图钉置顶按钮（斜向图钉）。
  void _paintPinWindow(Canvas c, double w, double h, Paint stroke, Paint fill) {
    c.save();
    c.translate(w * 0.5, h * 0.5);
    c.rotate(math.pi / 4);
    c.translate(-w * 0.5, -h * 0.5);
    final body = Path()
      ..moveTo(w * 0.34, h * 0.18)
      ..lineTo(w * 0.66, h * 0.18)
      ..lineTo(w * 0.61, h * 0.48)
      ..lineTo(w * 0.74, h * 0.58)
      ..lineTo(w * 0.26, h * 0.58)
      ..lineTo(w * 0.39, h * 0.48)
      ..close();
    if (filled) {
      c.drawPath(body, fill);
    } else {
      c.drawPath(body, stroke);
    }
    c.drawLine(Offset(w * 0.50, h * 0.58), Offset(w * 0.50, h * 0.86), stroke);
    c.restore();
  }

  /// 对照 `image-4.png` 顶部右侧栏切换按钮（圆角矩形加右侧实心侧栏）。
  void _paintSidebarToggle(
    Canvas c,
    double w,
    double h,
    Paint stroke,
    Paint fill,
  ) {
    final outer = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.12, h * 0.20, w * 0.76, h * 0.60),
      Radius.circular(w * 0.12),
    );
    c.drawRRect(outer, stroke);
    if (filled) {
      final rightPane = RRect.fromRectAndCorners(
        Rect.fromLTWH(w * 0.58, h * 0.20, w * 0.30, h * 0.60),
        topRight: Radius.circular(w * 0.12),
        bottomRight: Radius.circular(w * 0.12),
      );
      c.drawRRect(rightPane, fill);
    } else {
      c.drawLine(Offset(w * 0.60, h * 0.20), Offset(w * 0.60, h * 0.80), stroke);
    }
  }

  void _paintCamera(
    Canvas c,
    double w,
    double h,
    Paint fill,
    Paint stroke, {
    required bool off,
  }) {
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.12, h * 0.26, w * 0.52, h * 0.48),
      Radius.circular(w * 0.12),
    );
    c.drawRRect(body, fill);
    final lens = Path()
      ..moveTo(w * 0.66, h * 0.42)
      ..lineTo(w * 0.88, h * 0.28)
      ..lineTo(w * 0.88, h * 0.72)
      ..lineTo(w * 0.66, h * 0.58)
      ..close();
    c.drawPath(lens, fill);
    if (off) {
      c.drawLine(Offset(w * 0.16, h * 0.16), Offset(w * 0.84, h * 0.84), stroke);
    }
  }

  void _paintMic(
    Canvas c,
    double w,
    double h,
    Paint stroke,
    Paint fill, {
    required bool off,
  }) {
    final capsule = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.35, h * 0.14, w * 0.30, h * 0.44),
      Radius.circular(w * 0.15),
    );
    c.drawRRect(capsule, fill);
    final arc = Rect.fromLTWH(w * 0.24, h * 0.28, w * 0.52, h * 0.44);
    c.drawArc(arc, 0.15, math.pi - 0.30, false, stroke);
    c.drawLine(Offset(w * 0.50, h * 0.72), Offset(w * 0.50, h * 0.88), stroke);
    c.drawLine(Offset(w * 0.36, h * 0.88), Offset(w * 0.64, h * 0.88), stroke);
    if (off) {
      c.drawLine(Offset(w * 0.16, h * 0.16), Offset(w * 0.84, h * 0.84), stroke);
    }
  }

  void _paintSpeaker(
    Canvas c,
    double w,
    double h,
    Paint stroke,
    Paint fill, {
    required bool off,
  }) {
    final cone = Path()
      ..moveTo(w * 0.14, h * 0.38)
      ..lineTo(w * 0.32, h * 0.38)
      ..lineTo(w * 0.54, h * 0.20)
      ..lineTo(w * 0.54, h * 0.80)
      ..lineTo(w * 0.32, h * 0.62)
      ..lineTo(w * 0.14, h * 0.62)
      ..close();
    c.drawPath(cone, fill);
    if (!off) {
      c.drawArc(
        Rect.fromCircle(center: Offset(w * 0.56, h * 0.50), radius: w * 0.18),
        -0.75,
        1.5,
        false,
        stroke,
      );
      c.drawArc(
        Rect.fromCircle(center: Offset(w * 0.56, h * 0.50), radius: w * 0.30),
        -0.85,
        1.7,
        false,
        stroke,
      );
    } else {
      c.drawLine(Offset(w * 0.68, h * 0.38), Offset(w * 0.88, h * 0.62), stroke);
      c.drawLine(Offset(w * 0.88, h * 0.38), Offset(w * 0.68, h * 0.62), stroke);
    }
  }

  /// 对照 Telegram 红色圆形挂断按钮内的横向听筒图标。
  void _paintHangUp(Canvas c, double w, double h, Paint fill) {
    final path = Path()
      ..moveTo(w * 0.12, h * 0.56)
      ..quadraticBezierTo(w * 0.50, h * 0.24, w * 0.88, h * 0.56)
      ..quadraticBezierTo(w * 0.90, h * 0.68, w * 0.78, h * 0.68)
      ..lineTo(w * 0.67, h * 0.63)
      ..quadraticBezierTo(w * 0.64, h * 0.54, w * 0.50, h * 0.54)
      ..quadraticBezierTo(w * 0.36, h * 0.54, w * 0.33, h * 0.63)
      ..lineTo(w * 0.22, h * 0.68)
      ..quadraticBezierTo(w * 0.10, h * 0.68, w * 0.12, h * 0.56)
      ..close();
    c.drawPath(path, fill);
  }

  void _paintChatBubble(Canvas c, double w, double h, Paint fill) {
    final bubble = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.14, h * 0.18, w * 0.72, h * 0.56),
      Radius.circular(w * 0.24),
    );
    c.drawRRect(bubble, fill);
    final tail = Path()
      ..moveTo(w * 0.28, h * 0.68)
      ..lineTo(w * 0.18, h * 0.84)
      ..lineTo(w * 0.44, h * 0.72)
      ..close();
    c.drawPath(tail, fill);
  }

  void _paintNoiseWave(
    Canvas c,
    double w,
    double h,
    Paint stroke, {
    required bool off,
  }) {
    final p = Path()
      ..moveTo(w * 0.12, h * 0.52)
      ..lineTo(w * 0.28, h * 0.52)
      ..lineTo(w * 0.38, h * 0.26)
      ..lineTo(w * 0.52, h * 0.74)
      ..lineTo(w * 0.64, h * 0.34)
      ..lineTo(w * 0.74, h * 0.52)
      ..lineTo(w * 0.88, h * 0.52);
    c.drawPath(p, stroke);
    if (off) {
      c.drawLine(Offset(w * 0.18, h * 0.18), Offset(w * 0.82, h * 0.82), stroke);
    }
  }

  void _paintClose(Canvas canvas, double w, double h, Paint stroke) {
    final p = w * 0.24;
    canvas.drawLine(Offset(p, p), Offset(w - p, h - p), stroke);
    canvas.drawLine(Offset(w - p, p), Offset(p, h - p), stroke);
  }


  void _paintFullscreen(
    Canvas c,
    double w,
    double h,
    Paint stroke, {
    required bool exit,
  }) {
    final s = w * 0.22;
    if (!exit) {
      // 四角向外展开箭头框（进入全屏）
      final m = w * 0.16;
      c.drawPath(
        Path()
          ..moveTo(m, m + s)
          ..lineTo(m, m)
          ..lineTo(m + s, m),
        stroke,
      );
      c.drawPath(
        Path()
          ..moveTo(w - m - s, m)
          ..lineTo(w - m, m)
          ..lineTo(w - m, m + s),
        stroke,
      );
      c.drawPath(
        Path()
          ..moveTo(m, h - m - s)
          ..lineTo(m, h - m)
          ..lineTo(m + s, h - m),
        stroke,
      );
      c.drawPath(
        Path()
          ..moveTo(w - m - s, h - m)
          ..lineTo(w - m, h - m)
          ..lineTo(w - m, h - m - s),
        stroke,
      );
    } else {
      // 四角向内收拢（退出全屏）
      final m = w * 0.36;
      final out = w * 0.14;
      c.drawPath(
        Path()
          ..moveTo(out, m)
          ..lineTo(m, m)
          ..lineTo(m, out),
        stroke,
      );
      c.drawPath(
        Path()
          ..moveTo(w - out, m)
          ..lineTo(w - m, m)
          ..lineTo(w - m, out),
        stroke,
      );
      c.drawPath(
        Path()
          ..moveTo(out, h - m)
          ..lineTo(m, h - m)
          ..lineTo(m, h - out),
        stroke,
      );
      c.drawPath(
        Path()
          ..moveTo(w - out, h - m)
          ..lineTo(w - m, h - m)
          ..lineTo(w - m, h - out),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_LiveVectorIconPainter old) =>
      old.kind != kind || old.color != color || old.filled != filled;
}

/// Telegram 风格 Wi-Fi 信号质量自绘图标（绿：优秀、黄：一般、红：较差、灰：未知）。
class LiveSignalQualityIcon extends StatelessWidget {
  const LiveSignalQualityIcon({
    required this.quality,
    this.size = 15,
    super.key,
  });

  final LiveSignalQuality quality;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _LiveSignalPainter(quality)),
  );
}

class _LiveSignalPainter extends CustomPainter {
  const _LiveSignalPainter(this.quality);
  final LiveSignalQuality quality;

  @override
  void paint(Canvas canvas, Size size) {
    final (Color activeColor, int litArcs) = switch (quality) {
      LiveSignalQuality.excellent => (const Color(0xff4cd964), 3),
      LiveSignalQuality.good => (const Color(0xfff5b942), 2),
      LiveSignalQuality.poor => (const Color(0xffff5252), 1),
      LiveSignalQuality.unknown => (const Color(0x88ffffff), 0),
    };
    const dimColor = Color(0x38ffffff);
    final cx = size.width * 0.5;
    final cy = size.height * 0.78;
    final dotR = math.max(1.1, size.width * 0.085);
    canvas.drawCircle(
      Offset(cx, cy),
      dotR,
      Paint()..color = litArcs > 0 ? activeColor : dimColor,
    );
    final strokeWidth = math.max(1.3, size.width * 0.11);
    final radii = [size.width * 0.24, size.width * 0.42, size.width * 0.60];
    const startAngle = -math.pi * 0.78;
    const sweepAngle = math.pi * 0.56;
    for (var i = 0; i < radii.length; i++) {
      final lit = i < litArcs;
      final paint = Paint()
        ..color = lit ? activeColor : dimColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: radii[i]),
        startAngle,
        sweepAngle,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LiveSignalPainter old) => old.quality != quality;
}
