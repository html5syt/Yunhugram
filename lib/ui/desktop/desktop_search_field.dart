import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../painting/desktop_text.dart';
import '../painting/text_layout.dart';
import '../controls/row_interaction.dart';
import '../theme/theme.dart';

const _searchHeight = 35.0;
const _fontSize = 13.0;

/// 桌面搜索框自绘外框、提示和清除键；系统编辑器负责输入与选区。
class TgDesktopSearchField extends StatefulWidget {
  const TgDesktopSearchField({
    required this.label,
    required this.closeLabel,
    required this.active,
    required this.controller,
    required this.focusNode,
    required this.onOpen,
    required this.onClose,
    required this.onChanged,
    super.key,
  });

  final String label, closeLabel;
  final bool active;
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onOpen, onClose;
  final ValueChanged<String> onChanged;

  @override
  State<TgDesktopSearchField> createState() => _TgDesktopSearchFieldState();
}

class _TgDesktopSearchFieldState extends State<TgDesktopSearchField>
    with SingleTickerProviderStateMixin {
  final _hint = TgTextLayout();
  final _highlight = ValueNotifier(false), _hover = ValueNotifier(false);
  late final _focusProgress = AnimationController(
    vsync: this,
    value: widget.focusNode.hasFocus ? 1 : 0,
    duration: const Duration(milliseconds: 150),
  );
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_focusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _focusProgress.value = widget.focusNode.hasFocus ? 1 : 0;
  }

  @override
  void didUpdateWidget(TgDesktopSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_focusChanged);
      widget.focusNode.addListener(_focusChanged);
      _focusProgress.value = widget.focusNode.hasFocus ? 1 : 0;
    }
  }

  void _focusChanged() {
    final focused = widget.focusNode.hasFocus;
    if (focused && !widget.active) widget.onOpen();
    final target = focused ? 1.0 : 0.0;
    if (_reduceMotion) {
      _focusProgress.value = target;
    } else {
      _focusProgress.animateTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final colors = palette.desktopSearch;
    final scale = MediaQuery.textScalerOf(context);
    return SizedBox(
      height: math.max(_searchHeight, scale.scale(_fontSize) + 16),
      child: CustomPaint(
        painter: _SearchOutline(
          colors: colors,
          label: widget.label,
          hint: _hint,
          input: widget.controller,
          focus: _focusProgress,
          env: (
            scale: scale,
            direction: Directionality.of(context),
            locale: Localizations.maybeLocaleOf(context),
          ),
        ),
        child: Row(
          children: [
            const SizedBox(width: 12),
            Expanded(
              child: Semantics(
                container: true,
                textField: true,
                label: widget.label,
                child: EditableText(
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  style: tgDesktopText(_fontSize, colors.ink),
                  cursorWidth: 1,
                  cursorColor: colors.ink,
                  backgroundCursorColor: colors.fill,
                  selectionColor: colors.selection,
                  textInputAction: TextInputAction.search,
                  onEditingComplete: () {},
                  onChanged: widget.onChanged,
                ),
              ),
            ),
            if (widget.active)
              SizedBox.square(
                dimension: _searchHeight,
                child: MouseRegion(
                  onEnter: (_) => _hover.value = true,
                  onExit: (_) => _hover.value = false,
                  child: Semantics(
                    container: true,
                    child: TgRowInteraction(
                    label: widget.closeLabel,
                    onTap: widget.onClose,
                    highlight: _highlight,
                    child: CustomPaint(
                      painter: _SearchCross(
                        icon: palette.desktopMenu.icon,
                        hotIcon: palette.desktopMenu.hotIcon,
                        hover: _hover,
                        highlight: _highlight,
                      ),
                    ),
                  ),
                  ),
                ),
              )
            else
              const SizedBox(width: _searchHeight),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_focusChanged);
    _focusProgress.dispose();
    _hint.dispose();
    _highlight.dispose();
    _hover.dispose();
    super.dispose();
  }
}

class _SearchOutline extends CustomPainter {
  _SearchOutline({
    required this.colors,
    required this.label,
    required this.hint,
    required this.input,
    required this.focus,
    required this.env,
  }) : super(repaint: Listenable.merge([input, focus]));

  final TgDesktopSearchColors colors;
  final String label;
  final TgTextLayout hint;
  final TextEditingController input;
  final Animation<double> focus;
  final CellEnvironment env;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final progress = focus.value;
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(18),
    );
    if (progress == 0) {
      canvas.drawRRect(shape, _paint..color = colors.fill);
    } else {
      canvas.drawRRect(
        shape,
        _paint..color = Color.lerp(colors.fill, colors.outline, progress)!,
      );
      canvas.drawRRect(
        shape.deflate(2),
        _paint..color = Color.lerp(colors.fill, colors.focusedFill, progress)!,
      );
    }
    if (input.text.isNotEmpty) return;
    hint.layout(
      label,
      tgDesktopText(_fontSize, colors.hint),
      env,
      size.width - 17 - _searchHeight,
    );
    hint.paint(
      canvas,
      Offset(
        env.direction == TextDirection.ltr ? 17 : size.width - 17 - hint.width,
        (size.height - hint.height) / 2,
      ),
      color: progress == 1 ? colors.focusedHint : null,
    );
  }

  @override
  bool shouldRepaint(_SearchOutline oldDelegate) =>
      colors != oldDelegate.colors ||
      label != oldDelegate.label ||
      input != oldDelegate.input ||
      env != oldDelegate.env;
}

class _SearchCross extends CustomPainter {
  _SearchCross({
    required this.icon,
    required this.hotIcon,
    required this.hover,
    required this.highlight,
  }) : super(repaint: Listenable.merge([hover, highlight]));

  final Color icon, hotIcon;
  final ValueNotifier<bool> hover, highlight;
  final _paint = Paint()..strokeWidth = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    _paint.color = hover.value || highlight.value ? hotIcon : icon;
    final center = size.center(Offset.zero);
    const a = Offset(5.5, 5.5), b = Offset(-5.5, 5.5);
    canvas.drawLine(center - a, center + a, _paint);
    canvas.drawLine(center - b, center + b, _paint);
  }

  @override
  bool shouldRepaint(_SearchCross oldDelegate) =>
      icon != oldDelegate.icon || hotIcon != oldDelegate.hotIcon;
}
