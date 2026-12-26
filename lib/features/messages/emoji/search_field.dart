import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../../ui/controls/editable_text.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/theme/theme.dart';

/// 保留可编辑文本的输入法和辅助功能，搜索框其余部分统一绘制。
class ChatEmojiSearchField extends StatelessWidget {
  const ChatEmojiSearchField({
    required this.controller,
    required this.focus,
    required this.strings,
    required this.desktop,
    required this.active,
    required this.surface,
    required this.ink,
    required this.onClose,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final Strings strings;
  final bool desktop, active;
  final Color surface, ink;
  final VoidCallback onClose;

  static double height(bool desktop) => desktop ? 49 : 50;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final fill = desktop
        ? palette.rowHighlight
        : dark
        ? const Color(0xff2c2c2e)
        : const Color(0xffe5e9ee);
    final text = desktop
        ? tgDesktopText(13, palette.primaryText)
        : Tg.text(16, color: palette.primaryText);
    final back = !desktop && active;
    final label = strings('search');
    return ColoredBox(
      color: surface,
      child: Padding(
        padding: desktop
            ? const EdgeInsets.fromLTRB(1, 11, 2, 5)
            : const EdgeInsets.fromLTRB(10, 6, 10, 8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            textDirection: TextDirection.ltr,
            children: [
              _button(
                desktop ? 33 : 36,
                back
                    ? 'ic_ab_back'
                    : desktop
                    ? 'desktop_emoji_search_input'
                    : 'msg_search',
                back ? strings('back') : label,
                back ? onClose : focus.requestFocus,
              ),
              Expanded(
                child: Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [
                    ValueListenableBuilder(
                      valueListenable: controller,
                      builder: (context, value, _) => value.text.isEmpty
                          ? IgnorePointer(
                              child: ExcludeSemantics(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  style: text.copyWith(color: ink),
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    Semantics(
                      label: label,
                      child: TgEditableText(
                        controller: controller,
                        focusNode: focus,
                        style: text,
                        cursorColor: palette.search.cursor,
                        backgroundCursorColor: fill,
                        selectionColor: palette.desktopSearch.selection,
                        cursorWidth: 1.5,
                        textInputAction: TextInputAction.search,
                        selectAllOnFocus: false,
                        onEditingComplete: () {},
                        onTapOutside: (_) {},
                      ),
                    ),
                  ],
                ),
              ),
              ValueListenableBuilder(
                valueListenable: controller,
                builder: (context, value, _) => value.text.isEmpty
                    ? const SizedBox(width: 28)
                    : _button(28, 'miniplayer_close', strings('clear'), () {
                        controller.clear();
                        focus.requestFocus();
                      }),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(double size, String icon, String label, VoidCallback action) =>
      SizedBox(
        width: size,
        height: size,
        child: TgButton(
          label: label,
          onPressed: action,
          padding: EdgeInsets.zero,
          radius: 18,
          child: Center(
            child: TgIcon(
              icon,
              size: icon == 'desktop_emoji_search_input' ? 24 : 20,
              color: ink,
            ),
          ),
        ),
      );
}
