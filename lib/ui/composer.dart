import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'composer_send.dart';
import 'glass_surface.dart';
import 'painting/text_layout.dart';
import 'theme.dart';

/// 聊天文本输入栏。提示和发送键直接绘制，系统输入由编辑器处理。
class TgComposer extends StatefulWidget {
  const TgComposer({
    required this.controller,
    required this.sending,
    required this.hint,
    required this.sendLabel,
    required this.onSend,
    super.key,
  });

  final TextEditingController controller;
  final ValueListenable<bool> sending;
  final String hint, sendLabel;
  final VoidCallback onSend;

  @override
  State<TgComposer> createState() => _TgComposerState();
}

class _TgComposerState extends State<TgComposer> {
  static const _textBottom = 10.0;
  static const _textSize = 18.0;
  final _focus = FocusNode();
  final _hintLayout = TgTextLayout();
  final _empty = ValueNotifier(true);
  final _hasDraft = ValueNotifier(false);
  String? _lastText;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_updateDraft);
    _updateDraft();
  }

  @override
  void didUpdateWidget(TgComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_updateDraft);
      widget.controller.addListener(_updateDraft);
      _updateDraft();
    }
  }

  // 光标和选区变化时不检查空白内容，也不重绘提示。
  void _updateDraft() {
    final text = widget.controller.text;
    if (text == _lastText) return;
    _lastText = text;
    _empty.value = text.isEmpty;
    _hasDraft.value = text.trim().isNotEmpty;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.numpadEnter) ||
        !widget.controller.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final desktop = switch (defaultTargetPlatform) {
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows => true,
      _ => false,
    };
    // 桌面用回车发送；移动端使用外接键盘时用 Ctrl+回车。
    if (keyboard.isShiftPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isControlPressed == desktop) {
      return KeyEventResult.ignored;
    }
    if (_hasDraft.value && !widget.sending.value) widget.onSend();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_updateDraft);
    _empty.dispose();
    _hasDraft.dispose();
    _hintLayout.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final colors = palette.chat.composer;
    return Padding(
      padding: const EdgeInsets.fromLTRB(7, 0, 7, 9),
      child: TgGlassSurface(
        radius: 22,
        colors: colors.glass,
        solid:
            MediaQuery.disableAnimationsOf(context) ||
            MediaQuery.accessibleNavigationOf(context),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              // 表情和附件入口尚未实现，文字区暂不为它们留空。
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 16),
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _ComposerHint(widget.hint, _empty, _hintLayout, (
                      scale: MediaQuery.textScalerOf(context),
                      direction: Directionality.of(context),
                      locale: Localizations.maybeLocaleOf(context),
                    ), colors.hint),
                    child: Padding(
                      padding: const EdgeInsets.only(
                        top: 9,
                        bottom: _textBottom,
                      ),
                      child: Semantics(
                        label: widget.hint,
                        child: Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          onKeyEvent: _onKey,
                          child: EditableText(
                            controller: widget.controller,
                            focusNode: _focus,
                            style: Tg.text(_textSize, color: colors.ink),
                            cursorColor: colors.cursor,
                            backgroundCursorColor: palette.divider,
                            selectionColor: colors.selection,
                            minLines: 1,
                            maxLines: 6,
                            textInputAction: TextInputAction.newline,
                            keyboardType: TextInputType.multiline,
                            textCapitalization: TextCapitalization.sentences,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            TgComposerSend(
              hasDraft: _hasDraft,
              sending: widget.sending,
              label: widget.sendLabel,
              onSend: widget.onSend,
              fill: colors.send,
            ),
          ],
        ),
      ),
    );
  }
}

class _ComposerHint extends CustomPainter {
  _ComposerHint(
    this.hint,
    this.empty,
    this.layout,
    this.environment,
    this.color,
  ) : super(repaint: empty);

  final String hint;
  final ValueListenable<bool> empty;
  final TgTextLayout layout;
  final CellEnvironment environment;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (!empty.value) return;
    layout.layout(
      hint,
      Tg.text(_TgComposerState._textSize),
      environment,
      size.width,
    );
    layout.paint(
      canvas,
      Offset(
        environment.direction == TextDirection.rtl
            ? size.width - layout.width
            : 0,
        size.height - _TgComposerState._textBottom - layout.height,
      ),
      color: color,
    );
  }

  @override
  bool shouldRepaint(_ComposerHint old) =>
      old.hint != hint ||
      old.environment != environment ||
      old.empty != empty ||
      old.color != color;
}
