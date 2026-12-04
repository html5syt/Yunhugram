import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../painting/text_layout.dart';

/// 只在提示文字、焦点或主题变化时重画提示。
class TgComposerHint extends CustomPainter {
  TgComposerHint({
    required this.hint,
    required this.empty,
    required this.layout,
    required this.environment,
    required this.style,
    required this.padding,
    required this.color,
    required this.focusedColor,
    required this.focus,
    required Listenable changes,
  }) : super(repaint: changes);

  final String hint;
  final ValueListenable<bool> empty;
  final TgTextLayout layout;
  final CellEnvironment environment;
  final TextStyle style;
  final EdgeInsetsDirectional padding;
  final Color color;
  final Color? focusedColor;
  final FocusNode focus;

  @override
  void paint(Canvas canvas, Size size) {
    if (!empty.value) return;
    final desktop = focusedColor != null;
    final start = padding.start + (desktop ? 2 : 0);
    final end = padding.end + (desktop ? 2 : 0);
    layout.layout(hint, style, environment, size.width - start - end);
    layout.paint(
      canvas,
      Offset(
        environment.direction == TextDirection.rtl
            ? size.width - start - layout.width
            : start,
        desktop ? padding.top : size.height - padding.bottom - layout.height,
      ),
      color: focus.hasFocus ? focusedColor ?? color : color,
    );
  }

  @override
  bool shouldRepaint(TgComposerHint old) =>
      old.hint != hint ||
      old.environment != environment ||
      old.empty != empty ||
      old.style != style ||
      old.padding != padding ||
      old.color != color ||
      old.focusedColor != focusedColor;
}
