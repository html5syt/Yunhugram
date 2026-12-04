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

/// 阴影只出现在底缘，由圆角和尾尖下方的直线共同组成。
void paintDesktopBubble(
  Canvas canvas,
  RRect outline,
  Paint paint, {
  required Color fill,
  required Color shadow,
  required bool joinedBelow,
  required bool right,
  DesktopBubbleTail? tail,
}) {
  const depth = 2.0;
  final body = outline.outerRect;
  if (shadow.a != 0) {
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(body.left, body.bottom, body.width, depth));
    canvas.drawRRect(
      outline.shift(const Offset(0, depth)),
      paint..color = shadow,
    );
    canvas.restore();
    if (!joinedBelow && tail != null) {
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
  canvas.drawRRect(outline, paint..color = fill);
  if (!joinedBelow) tail?.paint(canvas, body, fill, right: right);
}
