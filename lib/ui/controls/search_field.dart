import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';
import '../button.dart';
import '../theme/theme.dart';

/// 搜索按钮和打开后的输入框共用 `FragmentSearchField` 的尺寸和图标。
class TgSearchField extends StatelessWidget {
  const TgSearchField({
    required this.label,
    required this.closeLabel,
    required this.controller,
    required this.focusNode,
    required this.onOpen,
    required this.onClose,
    required this.onChanged,
    this.active = false,
    super.key,
  });
  final String label, closeLabel;
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onOpen, onClose;
  final ValueChanged<String> onChanged;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final colors = palette.search;
    final hintStyle = Tg.text(15, color: colors.ink.withValues(alpha: .5));
    final icon = _SearchIcon(colors.ink.withValues(alpha: .6));
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: SizedBox(
        height: 40,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.fill,
            borderRadius: const BorderRadius.all(Radius.circular(20)),
          ),
          child: active
              ? Row(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 12,
                        end: 12,
                      ),
                      child: icon,
                    ),
                    Expanded(
                      child: ListenableBuilder(
                        listenable: controller,
                        builder: (context, child) => Stack(
                          alignment: AlignmentDirectional.centerStart,
                          children: [
                            if (controller.text.isEmpty)
                              IgnorePointer(
                                child: ExcludeSemantics(
                                  child: Text(label, style: hintStyle),
                                ),
                              ),
                            child!,
                          ],
                        ),
                        child: Semantics(
                          textField: true,
                          label: label,
                          child: EditableText(
                            controller: controller,
                            focusNode: focusNode,
                            autofocus: true,
                            style: Tg.text(15, color: colors.ink),
                            cursorWidth: 1.5,
                            cursorColor: colors.cursor,
                            backgroundCursorColor: palette.divider,
                            selectionColor: palette.outlineField.selection,
                            textInputAction: TextInputAction.search,
                            selectAllOnFocus: false,
                            onChanged: onChanged,
                            onSubmitted: (_) => focusNode.unfocus(),
                          ),
                        ),
                      ),
                    ),
                    TgButton(
                      label: closeLabel,
                      onPressed: onClose,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      radius: 20,
                      highlightColor: palette.rowHighlight,
                      child: TgIcon(
                        'miniplayer_close',
                        size: 18,
                        color: colors.ink.withValues(alpha: .6),
                      ),
                    ),
                  ],
                )
              : TgButton(
                  onPressed: onOpen,
                  radius: 20,
                  highlightColor: palette.rowHighlight,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      icon,
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: hintStyle,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _SearchIcon extends StatelessWidget {
  const _SearchIcon(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) => VectorGraphic(
    loader: const AssetBytesLoader('assets/telegram/outline_search_1_24.vec'),
    height: 24,
    width: 24,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
  );
}
