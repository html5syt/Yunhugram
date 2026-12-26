import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../theme/theme.dart';
import 'editable_text.dart';

/// 弹层内带标签与底线的输入框，保留系统输入和朗读。
class TgField extends StatefulWidget {
  const TgField({
    required this.controller,
    required this.label,
    this.password = false,
    this.keyboardType = TextInputType.text,
    this.onSubmitted,
    this.autofillHints,
    this.enabled = true,
    this.maxLines = 1,
    super.key,
  });
  final TextEditingController controller;
  final String label;
  final bool password;
  final int maxLines;
  final TextInputType keyboardType;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;
  final bool enabled;
  @override
  State<TgField> createState() => _TgFieldState();
}

class _TgFieldState extends State<TgField> {
  final _focus = FocusNode();
  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
  }

  void _changed() {
    setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final panel = palette.panel;
    final accent = palette.outlineField.activeOutline;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.label,
            style: Tg.text(
              13,
              color: _focus.hasFocus ? palette.accentText : panel.hint,
            ),
          ),
          const SizedBox(height: 6),
          Semantics(
            textField: true,
            label: widget.label,
            child: TgEditableText(
              controller: widget.controller,
              focusNode: _focus,
              readOnly: !widget.enabled,
              obscureText: widget.password,
              keyboardType: widget.keyboardType,
              textInputAction: widget.maxLines > 1
                  ? TextInputAction.newline
                  : widget.onSubmitted == null
                  ? TextInputAction.next
                  : TextInputAction.done,
              style: Tg.text(17, color: panel.ink),
              cursorColor: accent,
              backgroundCursorColor: panel.inputLine,
              selectionColor: palette.outlineField.selection,
              autocorrect: !widget.password,
              enableSuggestions: !widget.password,
              autofillHints: widget.autofillHints,
              onSubmitted: widget.onSubmitted,
              minLines: 1,
              maxLines: widget.maxLines,
            ),
          ),
          const SizedBox(height: 8),
          AnimatedContainer(
            duration: Tg.duration,
            height: _focus.hasFocus ? 2 : 1,
            color: _focus.hasFocus ? accent : panel.inputLine,
          ),
        ],
      ),
    );
  }
}
