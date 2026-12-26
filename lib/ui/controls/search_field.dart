import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';
import 'editable_text.dart';

import '../button.dart';
import '../motion.dart';
import '../theme/theme.dart';

/// 对照 Telegram Android 搜索栏：未激活为圆角搜索胶囊，激活后左侧切为返回键、聚焦描边高亮，右侧仅在有文本时显示清除键。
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
    final iconColor = colors.ink.withValues(alpha: .65);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
      child: SizedBox(
        height: 40,
        child: AnimatedContainer(
          duration: TgMotion.of(context, TgMotion.control),
          curve: TgMotion.easeOutQuint,
          decoration: BoxDecoration(
            color: active ? palette.surface : colors.fill,
            borderRadius: const BorderRadius.all(Radius.circular(20)),
            border: Border.all(
              color: active
                  ? palette.accentText.withValues(alpha: 0.7)
                  : const Color(0x00000000),
              width: 1.4,
            ),
          ),
          child: active
              ? Row(
                  children: [
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: TgButton(
                        key: const ValueKey('search_back_button'),
                        label: closeLabel,
                        onPressed: onClose,
                        padding: EdgeInsets.zero,
                        radius: 20,
                        highlightColor: palette.rowHighlight,
                        child: Center(
                          child: TgIcon(
                            'ic_ab_back',
                            size: 20,
                            color: iconColor,
                          ),
                        ),
                      ),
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
                          child: TgEditableText(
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
                    ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) {
                        if (controller.text.isEmpty) {
                          return const SizedBox(width: 10);
                        }
                        return SizedBox(
                          width: 38,
                          height: 40,
                          child: TgButton(
                            key: const ValueKey('search_clear_text'),
                            label: closeLabel,
                            onPressed: () {
                              controller.clear();
                              onChanged('');
                              focusNode.requestFocus();
                            },
                            padding: EdgeInsets.zero,
                            radius: 20,
                            highlightColor: palette.rowHighlight,
                            child: Center(
                              child: TgIcon(
                                'miniplayer_close',
                                size: 18,
                                color: iconColor,
                              ),
                            ),
                          ),
                        );
                      },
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
                      _SearchIcon(iconColor),
                      const SizedBox(width: 10),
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
    height: 20,
    width: 20,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
  );
}
