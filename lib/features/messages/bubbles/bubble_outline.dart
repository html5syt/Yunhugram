import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// 按 `MessageDrawable` 绘制气泡。相邻气泡的连接处圆角为 6dp，一组消息的末尾保留尾尖。
Path bubbleOutline(
  Rect body, {
  required bool outgoing,
  required bool joinedAbove,
  required bool joinedBelow,
  double cornerRadius = 17.0,
}) {
  final w = body.width, h = body.height;
  final radius = math.min(cornerRadius, math.min(h, w) / 2);
  final near = math.min(6.0, radius);
  final top = joinedAbove ? near : radius;
  final bottom = joinedBelow ? near : radius;
  // 将发送气泡的轮廓左右翻转得到接收气泡。文字位置单独测量。
  final path = Path()
    ..moveTo(radius, 0)
    ..lineTo(w - top, 0)
    ..quadraticBezierTo(w, 0, w, top);
  if (joinedBelow) {
    path
      ..lineTo(w, h - bottom)
      ..quadraticBezierTo(w, h, w - bottom, h);
  } else {
    path
      ..lineTo(w, h - 9)
      ..cubicTo(w, h - 4.5, w + 2, h - 1, w + 5, h);
  }
  path
    ..lineTo(radius, h)
    ..quadraticBezierTo(0, h, 0, h - radius)
    ..lineTo(0, radius)
    ..quadraticBezierTo(0, 0, radius, 0)
    ..close();
  final matrix = Float64List(16)
    ..[0] = outgoing ? 1 : -1
    ..[5] = 1
    ..[10] = 1
    ..[15] = 1
    ..[12] = outgoing ? body.left : body.right
    ..[13] = body.top;
  return path.transform(matrix);
}
