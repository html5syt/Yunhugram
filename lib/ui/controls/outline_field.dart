import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'editable_text.dart';

import 'outline_field_painter.dart';
import '../painting/text_layout.dart';
import '../theme/theme.dart';

/// 按 `PhoneView` 绘制 58dp 高的描边输入框。标签上移后不占输入空间。
class TgOutlineField extends StatefulWidget {
  const TgOutlineField({
    required this.controller,
    required this.label,
    this.keyboardType = TextInputType.text,
    this.password = false,
    this.enabled = true,
    this.autofillHints,
    this.onSubmitted,
    super.key,
  });
  final TextEditingController controller;
  final String label;
  final TextInputType keyboardType;
  final bool password, enabled;
  final List<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;

  @override
  State<TgOutlineField> createState() => _TgOutlineFieldState();
}

class _TgOutlineFieldState extends State<TgOutlineField>
    with TickerProviderStateMixin {
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 500,
  );
  static const _tolerance = Tolerance(distance: .0075, velocity: .466);
  final _focus = FocusNode();
  final _editor = GlobalKey<EditableTextState>();
  final _hint = TgTextLayout(), _caption = TgTextLayout();
  late final _selection = AnimationController(vsync: this);
  late final _title = AnimationController(vsync: this);
  late final _repaint = Listenable.merge([_selection, _title]);
  bool _selected = false, _raised = false, _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _raised = widget.controller.text.isNotEmpty;
    if (_raised) _title.value = 1;
    _focus.addListener(_sync);
    widget.controller.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _selection.value = _selected ? 1 : 0;
      _title.value = _raised ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(TgOutlineField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
      _sync();
    }
  }

  // 只有焦点或空白状态改变时才开启动画，输入文字不会重建外框。
  void _sync() {
    final selected = _focus.hasFocus;
    final raised = selected || widget.controller.text.isNotEmpty;
    if (_selected != selected) _move(_selection, selected);
    if (_raised != raised) _move(_title, raised);
    _selected = selected;
    _raised = raised;
  }

  void _move(AnimationController animation, bool active) {
    final end = active ? 1.0 : 0.0;
    if (_reduceMotion || animation.value == end) {
      animation.value = end;
      return;
    }
    animation.animateWith(
      SpringSimulation(
        _spring,
        animation.value,
        end,
        0,
        tolerance: _tolerance,
        snapToEnd: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final colors = palette.outlineField;
    return GestureDetector(
      onTap: widget.enabled
          ? () => _editor.currentState!.requestKeyboard()
          : null,
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      child: CustomPaint(
        painter: TgOutlineFieldPainter(
          label: widget.label,
          colors: colors,
          env: (
            scale: MediaQuery.textScalerOf(context),
            direction: Directionality.of(context),
            locale: Localizations.maybeLocaleOf(context),
          ),
          density: MediaQuery.devicePixelRatioOf(context),
          selection: _selection,
          title: _title,
          hint: _hint,
          caption: _caption,
          repaint: _repaint,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: Semantics(
                label: widget.label,
                child: RepaintBoundary(
                  child: TgEditableText(
                    editableTextKey: _editor,
                    controller: widget.controller,
                    focusNode: _focus,
                    keyboardType: widget.keyboardType,
                    readOnly: !widget.enabled,
                    obscureText: widget.password,
                    textInputAction: widget.onSubmitted == null
                        ? TextInputAction.next
                        : TextInputAction.done,
                    style: Tg.text(16, color: palette.primaryText),
                    cursorColor: colors.activeOutline,
                    backgroundCursorColor: colors.outline,
                    selectionColor: colors.selection,
                    autocorrect: false,
                    enableSuggestions: !widget.password,
                    autofillHints: widget.autofillHints,
                    onSubmitted: widget.onSubmitted,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    _focus.removeListener(_sync);
    _focus.dispose();
    _selection.dispose();
    _title.dispose();
    _hint.dispose();
    _caption.dispose();
    super.dispose();
  }
}
