import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';
import 'button.dart';
import 'theme.dart';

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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
    child: SizedBox(
      height: 40,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Tg.grouped,
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
        child: active
            ? Row(
                children: [
                  const Padding(
                    padding: EdgeInsetsDirectional.only(start: 12, end: 12),
                    child: _SearchIcon(),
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
                                child: Text(
                                  label,
                                  style: Tg.text(15, color: Tg.muted),
                                ),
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
                          style: Tg.text(15),
                          cursorWidth: 1.5,
                          cursorColor: Tg.blue,
                          backgroundCursorColor: Tg.divider,
                          selectionColor: Tg.selected,
                          textInputAction: TextInputAction.search,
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
                    child: const TgIcon('miniplayer_close', color: Tg.muted),
                  ),
                ],
              )
            : TgButton(
                onPressed: onOpen,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const _SearchIcon(),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tg.text(15, color: Tg.muted),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    ),
  );
}

class _SearchIcon extends StatelessWidget {
  const _SearchIcon();
  @override
  Widget build(BuildContext context) => const VectorGraphic(
    loader: AssetBytesLoader('assets/telegram/outline_search_1_24.vec'),
    height: 24,
    width: 24,
    colorFilter: ColorFilter.mode(Tg.muted, BlendMode.srcIn),
  );
}
