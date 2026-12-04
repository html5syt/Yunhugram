import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../ui/theme/theme.dart';
import 'qr_bloom.dart';
import 'qr_modules.dart';

const _white = Color(0xffffffff);

/// 原版二维码场景的日间 Neon Blue 和夜间 Black 色板。
({Color center, Color edge, Color ink}) qrColors(Brightness brightness) =>
    brightness == Brightness.dark
    ? (
        center: const Color(0xff363738),
        edge: const Color(0xff090a0a),
        ink: const Color(0xff050606),
      )
    : (
        center: const Color(0xff3fb1ff),
        edge: const Color(0xff166ace),
        ink: const Color(0xff0075f1),
      );

Future<LottieComposition> loadQrPlane() =>
    AssetLottie('assets/telegram/plane_logo_plain.json').load();

/// 按原版 0.745 倍宽、1.07 倍高布局，在横屏为玻璃操作区留出空间。
Rect qrCardBounds(Size size, {double top = 0, double bottom = 0}) {
  final y = size.height * .468 + 1;
  final room = math.min(y - top - 56, size.height - bottom - 66 - y);
  final width = math.max(
    0.0,
    math.min(400.0, math.min(size.width * .745, room * 2 / 1.07)),
  );
  return Rect.fromCenter(
    center: Offset(size.width / 2, y),
    width: width,
    height: width * 1.07,
  );
}

/// 渐变单独绘制，玻璃直接取底图，不会取到按钮或渐隐层。
class QrBackdrop extends CustomPainter {
  const QrBackdrop(this.brightness);
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Size size) =>
      paintQrBackdrop(canvas, size, brightness);

  @override
  bool shouldRepaint(QrBackdrop oldDelegate) =>
      oldDelegate.brightness != brightness;
}

void paintQrBackdrop(Canvas canvas, Size size, Brightness brightness) {
  final colors = qrColors(brightness);
  final shader = brightness == Brightness.dark
      ? ui.Gradient.radial(qrCardBounds(size).center, size.longestSide * .69, [
          colors.center,
          colors.edge,
        ])
      : ui.Gradient.linear(
          Offset.zero,
          Offset(.309, .951) * (size.width * .309 + size.height * .951),
          [colors.center, colors.edge],
        );
  canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
}

const qrIntroDuration = Duration(milliseconds: 860);

/// 屏幕和导出的白卡共用同一套画法；动效不改变用来分享的标志帧。
class QrArtwork {
  QrArtwork({
    required String link,
    required this.name,
    required this.brightness,
    required LottieComposition plane,
  }) : _modules = QrModules(link),
       _plane = LottieDrawable(plane);

  final String name;
  final Brightness brightness;
  final QrModules _modules;
  final LottieDrawable _plane;
  final _paint = Paint();
  final _caption = TextPainter(
    maxLines: 1,
    ellipsis: '…',
    textAlign: TextAlign.center,
  );
  (double, TextDirection)? _captionLayout;

  void paint(
    Canvas canvas,
    Rect card,
    TextDirection direction, {
    double intro = 1,
    bool withPlane = true,
  }) {
    if (card.isEmpty) return;
    final ink = qrColors(brightness).ink;
    final bounds = RRect.fromRectAndRadius(card, const Radius.circular(30));
    _paint
      ..color = const Color(0x10000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    canvas.drawRRect(bounds.shift(const Offset(0, 4)), _paint);
    _paint
      ..color = _white
      ..maskFilter = null;
    canvas.drawRRect(bounds, _paint);
    final code = _codeBounds(card);
    _paint.color = ink;
    _modules.paint(canvas, code, _paint, qrBloomProgress(intro));
    final logo = planeBounds(card);
    canvas.drawCircle(logo.center, logo.width / 2, _paint);
    if (withPlane) paintPlane(canvas, logo, intro: intro);
    _layoutCaption(card.width, direction, ink);
    _caption.paint(
      canvas,
      Offset(
        card.center.dx - _caption.width / 2,
        (code.bottom + card.bottom - _caption.height) / 2 - 4,
      ),
    );
  }

  Rect _codeBounds(Rect card) {
    final side = card.width * .70;
    return Rect.fromLTWH(
      card.center.dx - side / 2,
      card.top + card.width * .12,
      side,
      side,
    );
  }

  Rect planeBounds(Rect card) {
    final code = _codeBounds(card);
    return Rect.fromCircle(
      center: code.center,
      radius: _modules.logoRadius(code.width),
    );
  }

  /// 实时飞机单独绘制，导出时固定使用原版的标志帧。
  void paintPlane(
    Canvas canvas,
    Rect bounds, {
    double intro = 1,
    double? frame,
  }) {
    final radius = bounds.width / 2, center = bounds.center;
    final time = math.min(1.0, intro * qrIntroDuration.inMilliseconds / 500);
    if (time <= 0 || radius <= 0) return;
    _plane.setProgress(
      frame ?? (33 / _plane.composition.durationFrames).clamp(0.0, 1.0),
    );
    if (time == 1) {
      _plane.draw(canvas, bounds, fit: BoxFit.contain);
      return;
    }
    final left = 1 - time;
    final ease =
        1 - left * left * left + .015 * math.sin(math.pi * time) * time;
    final shift = (1 - math.min(1.0, ease)) * radius * .55;
    final size = radius * (.5 + .5 * ease);
    final alpha = math.min(1.0, 2 * time);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(bounds, Radius.circular(radius)));
    if (alpha < 1) {
      canvas.saveLayer(
        bounds,
        Paint()..color = _white.withValues(alpha: alpha),
      );
    }
    _plane.draw(
      canvas,
      Rect.fromCircle(center: center + Offset(-shift, shift), radius: size),
      fit: BoxFit.contain,
    );
    if (alpha < 1) canvas.restore();
    canvas.restore();
  }

  void _layoutCaption(double width, TextDirection direction, Color ink) {
    if (_captionLayout == (width, direction)) return;
    _captionLayout = (width, direction);
    _caption.textDirection = direction;
    for (final size in [30.0, 25.0, 19.0]) {
      _caption.text = TextSpan(
        text: name,
        style: Tg.text(size, color: ink, weight: FontWeight.w800),
      );
      _caption.layout(maxWidth: width * .86);
      if (!_caption.didExceedMaxLines) break;
    }
  }

  void finishIntro() => _modules.finishIntro();

  void dispose() {
    finishIntro();
    _caption.dispose();
  }
}

/// 导出原版的 1.92 最大高宽比，裁去场景控件，不截取正在播放的画面。
Future<Uint8List> renderQrPng(
  QrArtwork art,
  Size size,
  TextDirection direction, {
  Rect? card,
}) async {
  card ??= qrCardBounds(size);
  final width = math.min(size.width, math.max(card.width / .745, 320.0));
  final height = math.min(size.height, width * 1.92);
  final crop = Offset(
    (size.width - width) / 2,
    (card.center.dy - height / 2).clamp(0.0, size.height - height),
  );
  final scale = 960 / width;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(scale)
    ..translate(-crop.dx, -crop.dy);
  paintQrBackdrop(canvas, size, art.brightness);
  art.paint(canvas, card, direction);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(960, (height * scale).round());
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
