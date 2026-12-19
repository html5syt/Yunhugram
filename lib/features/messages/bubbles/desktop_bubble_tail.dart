import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/painting.dart';
import '../../../ui/painting/cell_image.dart';

/// 一个历史列表只加载一份原版尾尖遮罩，发送方向水平翻转同一张图。
class DesktopBubbleTail extends ChangeNotifier {
  static const width = 6.0, height = 10.0;
  static const _asset = AssetImage('assets/telegram/bubble_tail.png');
  late final _image = TgCellImage(notifyListeners);

  void resolve(ImageConfiguration configuration) {
    if (_image.bind(_asset, configuration)) notifyListeners();
  }

  void paint(Canvas canvas, Rect body, Color color, {required bool right}) {
    final edge = right ? body.right : body.left;
    canvas.save();
    canvas.translate(edge, body.bottom - height);
    if (right) canvas.scale(-1, 1);
    _image.paint(
      canvas,
      const Rect.fromLTWH(-width, 0, width, height),
      tint: color,
    );
    canvas.restore();
  }

  @override
  void dispose() {
    _image.unbind();
    super.dispose();
  }
}

/// 生成桌面端气泡主体与底部尾尖合二为一的完整轮廓路径，
/// 供撤回消息等需要描边和统一叠色的气泡使用，避免边框在尾尖颈部截断。
Path desktopBubblePath(
  RRect outline, {
  required bool right,
  required bool hasTail,
}) {
  if (!hasTail) {
    return Path()..addRRect(outline);
  }
  final l = outline.left;
  final t = outline.top;
  final r = outline.right;
  final b = outline.bottom;
  final tlX = outline.tlRadiusX;
  final tlY = outline.tlRadiusY;
  final trX = outline.trRadiusX;
  final trY = outline.trRadiusY;
  final brX = outline.brRadiusX;
  final brY = outline.brRadiusY;
  final blX = outline.blRadiusX;
  final blY = outline.blRadiusY;
  const tw = DesktopBubbleTail.width;
  final th = DesktopBubbleTail.height.clamp(0.0, (b - t) * 0.5);

  final path = Path()
    ..moveTo(l + tlX, t)
    ..lineTo(r - trX, t);
  if (trX > 0 || trY > 0) {
    path.arcToPoint(
      Offset(r, t + trY),
      radius: Radius.elliptical(trX, trY),
    );
  }
  if (right) {
    // 右侧底部平滑延伸出桌面端尾尖
    path
      ..lineTo(r, b - th)
      ..cubicTo(
        r,
        b - th * 0.52,
        r + tw * 0.38,
        b - th * 0.14,
        r + tw,
        b,
      )
      ..lineTo(l + blX, b);
    if (blX > 0 || blY > 0) {
      path.arcToPoint(
        Offset(l, b - blY),
        radius: Radius.elliptical(blX, blY),
      );
    }
    path.lineTo(l, t + tlY);
  } else {
    path.lineTo(r, b - brY);
    if (brX > 0 || brY > 0) {
      path.arcToPoint(
        Offset(r - brX, b),
        radius: Radius.elliptical(brX, brY),
      );
    }
    // 左侧底部平滑延伸出桌面端尾尖
    path
      ..lineTo(l - tw, b)
      ..cubicTo(
        l - tw * 0.38,
        b - th * 0.14,
        l,
        b - th * 0.52,
        l,
        b - th,
      )
      ..lineTo(l, t + tlY);
  }
  if (tlX > 0 || tlY > 0) {
    path.arcToPoint(
      Offset(l + tlX, t),
      radius: Radius.elliptical(tlX, tlY),
    );
  }
  path.close();
  return path;
}

/// 阴影只出现在底缘，由圆角和尾尖下方的直线共同组成；
/// 当传入 [borderColor] 时改用主体与尾尖一体化路径绘制填充与描边，确保尾尖颜色与外框连续无缝。
void paintDesktopBubble(
  Canvas canvas,
  RRect outline,
  Paint paint, {
  required Color fill,
  required Color shadow,
  required bool joinedBelow,
  required bool right,
  DesktopBubbleTail? tail,
  Color? borderColor,
  double borderWidth = 0,
}) {
  const depth = 2.0;
  final body = outline.outerRect;
  final hasTail = !joinedBelow && tail != null;
  if (shadow.a != 0) {
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(body.left, body.bottom, body.width, depth));
    canvas.drawRRect(
      outline.shift(const Offset(0, depth)),
      paint..color = shadow,
    );
    canvas.restore();
    if (hasTail) {
      const width = DesktopBubbleTail.width;
      canvas.drawRect(
        Rect.fromLTWH(
          right ? body.right : body.left - width,
          body.bottom,
          width,
          depth,
        ),
        paint,
      );
    }
  }
  if (borderColor != null && borderWidth > 0) {
    final path = desktopBubblePath(outline, right: right, hasTail: hasTail);
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..color = fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..strokeJoin = StrokeJoin.round
        ..color = borderColor,
    );
    return;
  }
  canvas.drawRRect(outline, paint..color = fill);
  if (hasTail) tail.paint(canvas, body, fill, right: right);
}
