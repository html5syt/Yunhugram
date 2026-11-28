import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'theme.dart';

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

class _TgOutlineFieldState extends State<TgOutlineField> {
  final _focus = FocusNode();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 6),
    child: ListenableBuilder(
      listenable: Listenable.merge([_focus, widget.controller]),
      builder: (context, _) {
        final focused = _focus.hasFocus;
        final float = focused || widget.controller.text.isNotEmpty;
        final color = focused ? Tg.blueText : Tg.muted;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            GestureDetector(
              onTap: widget.enabled ? _focus.requestFocus : null,
              behavior: HitTestBehavior.opaque,
              child: Container(
                constraints: const BoxConstraints(minHeight: 58),
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: focused ? Tg.blue : Tg.divider,
                    width: focused ? 2 : 1,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Semantics(
                  label: widget.label,
                  child: EditableText(
                    controller: widget.controller,
                    focusNode: _focus,
                    keyboardType: widget.keyboardType,
                    readOnly: !widget.enabled,
                    obscureText: widget.password,
                    textInputAction: widget.onSubmitted == null
                        ? TextInputAction.next
                        : TextInputAction.done,
                    style: Tg.text(16),
                    cursorColor: Tg.blue,
                    backgroundCursorColor: Tg.divider,
                    selectionColor: Tg.selected,
                    autocorrect: false,
                    enableSuggestions: !widget.password,
                    autofillHints: widget.autofillHints,
                    onSubmitted: widget.onSubmitted,
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              start: float ? 12 : 16,
              top: float ? -8 : 0,
              bottom: float ? null : 0,
              end: 10,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: ExcludeSemantics(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: float ? Tg.background : null,
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: float ? 4 : 0,
                        ),
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(float ? 12 : 16, color: color),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }
}
