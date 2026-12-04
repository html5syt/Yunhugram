import 'package:flutter/widgets.dart';

import '../../../ui/theme/theme.dart';

/// 网格和全屏预览共用选中序号的绘制。
void paintGallerySelection(
  Canvas canvas,
  Offset center,
  double radius,
  int order,
  double amount,
  Color fill,
  Paint paint,
) {
  const white = Color(0xffffffff);
  canvas.drawCircle(
    center,
    radius,
    paint..color = Color.lerp(const Color(0x66000000), fill, amount)!,
  );
  canvas.drawCircle(
    center,
    radius - .5,
    paint
      ..color = white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2,
  );
  paint.style = PaintingStyle.fill;
  if (order <= 0) return;
  final text = TextPainter(
    text: TextSpan(
      text: '$order',
      style: Tg.text(radius + 1, color: white, weight: FontWeight.w600),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  text.paint(canvas, center - Offset(text.width / 2, text.height / 2));
  text.dispose();
}

class GallerySelectionMark extends CustomPainter {
  GallerySelectionMark(this.order, this.amount, this.fill);

  final int order;
  final double amount;
  final Color fill;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) => paintGallerySelection(
    canvas,
    size.center(Offset.zero),
    size.shortestSide / 2,
    order,
    amount,
    fill,
    _paint,
  );

  @override
  bool shouldRepaint(GallerySelectionMark old) =>
      old.order != order || old.amount != amount || old.fill != fill;
}
