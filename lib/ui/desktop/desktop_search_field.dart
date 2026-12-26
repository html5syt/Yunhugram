import 'dart:math' as math;
import '../controls/editable_text.dart';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../controls/row_interaction.dart';
import '../painting/desktop_text.dart';
import '../painting/text_layout.dart';
import '../theme/theme.dart';

const _searchHeight = 35.0;
const _fontSize = 13.0;

/// 桌面搜索框：复刻 Telegram Desktop `dialogsFilter` 样式并避免中文输入法组合态重复上屏。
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
    value: (widget.active || widget.focusNode.hasFocus) ? 1 : 0,
    duration: const Duration(milliseconds: 150),
  );
  bool _reduceMotion = false;
  String _lastDispatched = '';

  @override
  void initState() {
    super.initState();
    _lastDispatched = widget.controller.text;
    widget.focusNode.addListener(_focusChanged);
    widget.controller.addListener(_textChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _focusProgress.value = (widget.active || widget.focusNode.hasFocus) ? 1 : 0;
  }

  @override
  void didUpdateWidget(TgDesktopSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_focusChanged);
      widget.focusNode.addListener(_focusChanged);
      _focusProgress.value = widget.focusNode.hasFocus ? 1 : 0;
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_textChanged);
      widget.controller.addListener(_textChanged);
      _lastDispatched = widget.controller.text;
    }
    if (oldWidget.active != widget.active) {
      _syncFocusVisual();
    }
  }

  void _syncFocusVisual() {
    final target = (widget.active || widget.focusNode.hasFocus) ? 1.0 : 0.0;
    if (_reduceMotion) {
      _focusProgress.value = target;
    } else {
      _focusProgress.animateTo(target);
    }
  }

  void _focusChanged() {
    final focused = widget.focusNode.hasFocus;
    if (focused && !widget.active) widget.onOpen();
    final target = (widget.active || focused) ? 1.0 : 0.0;
    if (_reduceMotion) {
      _focusProgress.value = target;
    } else {
      _focusProgress.animateTo(target);
    }
  }

  /// 仅在输入法非组合态或文本清空时触发搜索，防止组合输入期间触发状态重建导致重复上屏。
  void _textChanged() {
    final value = widget.controller.value;
    final composing = value.composing.isValid && !value.composing.isCollapsed;
    if (composing && value.text.isNotEmpty) return;
    if (value.text == _lastDispatched) return;
    _lastDispatched = value.text;
    widget.onChanged(value.text);
  }

  void _focusFromBox() {
    if (!widget.focusNode.hasFocus) {
      widget.focusNode.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final colors = palette.desktopSearch;
    final scale = MediaQuery.textScalerOf(context);
    return TextFieldTapRegion(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _focusFromBox,
        child: SizedBox(
          height: math.max(_searchHeight, scale.scale(_fontSize) + 16),
          child: CustomPaint(
            painter: _SearchOutline(
              colors: colors,
              focusBorder: palette.accentText,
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
                const SizedBox(width: 14),
                Expanded(
                  child: Semantics(
                    container: true,
                    textField: true,
                    label: widget.label,
                    child: TgEditableText(
                      controller: widget.controller,
                      focusNode: widget.focusNode,
                      style: tgDesktopText(_fontSize, colors.ink),
                      cursorWidth: 1,
                      cursorColor: colors.ink,
                      backgroundCursorColor: colors.fill,
                      selectionColor: colors.selection,
                      textInputAction: TextInputAction.search,
                      selectAllOnFocus: false,
                      onEditingComplete: () {},
                      onTapOutside: (_) {},
                    ),
                  ),
                ),
                // 保持尾部槽位结构恒定，避免切换 active 时扰动左侧 EditableText。
                SizedBox.square(
                  dimension: _searchHeight,
                  child: widget.active
                      ? MouseRegion(
                          cursor: SystemMouseCursors.click,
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
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_focusChanged);
    widget.controller.removeListener(_textChanged);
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
    required this.focusBorder,
    required this.label,
    required this.hint,
    required this.input,
    required this.focus,
    required this.env,
  }) : super(repaint: Listenable.merge([input, focus]));

  final TgDesktopSearchColors colors;
  final Color focusBorder;
  final String label;
  final TgTextLayout hint;
  final TextEditingController input;
  final Animation<double> focus;
  final CellEnvironment env;
  final _paint = Paint()..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    final progress = focus.value;
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(18),
    );
    if (progress <= 0.001) {
      canvas.drawRRect(shape, _paint..color = colors.fill);
    } else {
      final borderColor = Color.lerp(colors.fill, focusBorder, progress)!;
      final innerColor = Color.lerp(colors.fill, colors.focusedFill, progress)!;
      canvas.drawRRect(shape, _paint..color = borderColor);
      canvas.drawRRect(shape.deflate(1.75), _paint..color = innerColor);
    }
    if (input.text.isNotEmpty) return;
    hint.layout(
      label,
      tgDesktopText(_fontSize, colors.hint),
      env,
      size.width - 14 - _searchHeight,
    );
    hint.paint(
      canvas,
      Offset(
        env.direction == TextDirection.ltr ? 14 : size.width - 14 - hint.width,
        (size.height - hint.height) / 2,
      ),
      color: progress == 1 ? colors.focusedHint : null,
    );
  }

  @override
  bool shouldRepaint(_SearchOutline oldDelegate) =>
      colors != oldDelegate.colors ||
      focusBorder != oldDelegate.focusBorder ||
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
  final _paint = Paint()
    ..isAntiAlias = true
    ..strokeWidth = 1.5
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    _paint.color = hover.value || highlight.value ? hotIcon : icon;
    final center = size.center(Offset.zero);
    const a = Offset(5.0, 5.0), b = Offset(-5.0, 5.0);
    canvas.drawLine(center - a, center + a, _paint);
    canvas.drawLine(center - b, center + b, _paint);
  }

  @override
  bool shouldRepaint(_SearchCross oldDelegate) =>
      icon != oldDelegate.icon || hotIcon != oldDelegate.hotIcon;
}
