import 'package:flutter/widgets.dart';

/// 为自绘操作行提供触摸、键盘和朗读，不负责排版或着色。
class TgRowInteraction extends StatefulWidget {
  const TgRowInteraction({
    required this.label,
    required this.onTap,
    required this.highlight,
    required this.child,
    this.value,
    this.expanded,
    this.toggled,
    this.focusNode,
    super.key,
  });

  final String label;
  final String? value;
  final bool? expanded, toggled;
  final FocusNode? focusNode;
  final VoidCallback? onTap;
  final ValueNotifier<bool> highlight;
  final Widget child;

  @override
  State<TgRowInteraction> createState() => _TgRowInteractionState();
}

class _TgRowInteractionState extends State<TgRowInteraction> {
  bool _pressed = false, _focused = false;

  void _press(bool pressed) {
    _pressed = pressed;
    widget.highlight.value = _pressed || _focused;
  }

  void _focus(bool focused) {
    _focused = focused;
    widget.highlight.value = _pressed || _focused;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: widget.toggled == null,
    toggled: widget.toggled,
    enabled: widget.onTap != null,
    header: widget.expanded != null,
    label: widget.label,
    value: widget.value,
    expanded: widget.expanded,
    onTap: widget.onTap,
    child: FocusableActionDetector(
      focusNode: widget.focusNode,
      enabled: widget.onTap != null,
      mouseCursor: widget.onTap != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onShowFocusHighlight: _focus,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: widget.onTap == null ? null : (_) => _press(true),
        onTapUp: widget.onTap == null ? null : (_) => _press(false),
        onTapCancel: widget.onTap == null ? null : () => _press(false),
        child: widget.child,
      ),
    ),
  );
}
