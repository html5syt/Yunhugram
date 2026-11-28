import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../ui/floating_button.dart';

/// 联系人入口沿用原版 44dp 图案，只绘制动画末帧。
class ContactAddButton extends StatefulWidget {
  const ContactAddButton({
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  State<ContactAddButton> createState() => _ContactAddButtonState();
}

class _ContactAddButtonState extends State<ContactAddButton> {
  late final _icon = AssetLottie('assets/telegram/write_contacts_fab_icon.json')
      .load()
      .then<TgFloatingGlyph>((composition) {
        final drawable = LottieDrawable(composition)..setProgress(1);
        return (canvas, center, color) {
          final rect = Rect.fromCenter(center: center, width: 44, height: 44);
          if (color.a < 1) canvas.saveLayer(rect, Paint()..color = color);
          drawable.draw(canvas, rect, fit: BoxFit.contain);
          if (color.a < 1) canvas.restore();
        };
      });

  @override
  Widget build(BuildContext context) => FutureBuilder<TgFloatingGlyph>(
    future: _icon,
    builder: (context, snapshot) => TgFloatingButton(
      glyph: snapshot.data,
      label: widget.label,
      onPressed: widget.onPressed,
    ),
  );
}
