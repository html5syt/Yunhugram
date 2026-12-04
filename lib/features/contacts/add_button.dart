import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../ui/controls/floating_button.dart';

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

/// 联系人列表向下滚动时，悬浮按钮同步下移、缩小并淡出。
class ContactAddMotion extends StatelessWidget {
  const ContactAddMotion({
    required this.visible,
    required this.child,
    super.key,
  });
  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: visible ? 1.0 : 0.0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 380),
    curve: const Cubic(.23, 1, .32, 1),
    child: child,
    builder: (_, factor, child) => IgnorePointer(
      ignoring: factor < .99,
      child: ExcludeSemantics(
        excluding: factor < .99,
        child: ExcludeFocus(
          excluding: factor < .99,
          child: Opacity(
            opacity: factor,
            child: Transform.translate(
              offset: Offset(0, 40 * (1 - factor)),
              child: Transform.scale(scale: .4 + .6 * factor, child: child),
            ),
          ),
        ),
      ),
    ),
  );
}
