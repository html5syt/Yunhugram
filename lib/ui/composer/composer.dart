import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../controls/editable_text.dart';

import '../bar.dart';
import '../motion.dart';
import '../platform.dart';
import 'markdown_controller.dart';
import 'composer_desktop.dart';
import 'composer_hint.dart';
import 'composer_send.dart';
import '../glass/glass_surface.dart';
import '../painting/text_layout.dart';
import '../theme/preferences.dart';
import '../theme/theme.dart';

/// 聊天文本输入栏。提示和发送键直接绘制，系统输入由编辑器处理。
class TgComposer extends StatefulWidget {
  const TgComposer({
    required this.controller,
    required this.sending,
    required this.hint,
    required this.sendLabel,
    required this.onSend,
    this.leading,
    this.idleAction,
    this.alternateActive,
    this.alternateContent,
    this.focusNode,
    this.onAttach,
    this.attachLabel = '',
    super.key,
  }) : _desktopHeight = null,
       trailing = null;

  /// 桌面输入区独立于历史。编辑器高度随聊天区剩余空间变化。
  const TgComposer.desktop({
    required this.controller,
    required this.sending,
    required this.hint,
    required this.sendLabel,
    required this.onSend,
    this.leading,
    this.idleAction,
    this.alternateActive,
    this.alternateContent,
    this.focusNode,
    this.onAttach,
    this.attachLabel = '',
    this.trailing,
    required double availableHeight,
    super.key,
  }) : _desktopHeight = availableHeight;

  final TextEditingController controller;
  final ValueListenable<bool> sending;
  final String hint, sendLabel;
  final VoidCallback onSend;
  final Widget? leading, trailing, idleAction;
  final ValueListenable<bool>? alternateActive;
  final Widget? alternateContent;
  final FocusNode? focusNode;
  final ValueChanged<BuildContext>? onAttach;
  final String attachLabel;
  final double? _desktopHeight;

  @override
  State<TgComposer> createState() => _TgComposerState();
}

class _TgComposerState extends State<TgComposer>
    with TickerProviderStateMixin {
  final _defaultFocus = FocusNode();
  FocusNode get _focus => widget.focusNode ?? _defaultFocus;
  final _hintLayout = TgTextLayout();
  final _empty = ValueNotifier(true);
  final _hasDraft = ValueNotifier(false);
  late final AnimationController _hintVisible = AnimationController(
    vsync: this,
    value: widget.controller.text.isEmpty ? 1.0 : 0.0,
    duration: const Duration(milliseconds: 160),
  );
  late final Animation<double> _hintCurve = CurvedAnimation(
    parent: _hintVisible,
    curve: TgMotion.desktopEaseOut,
    reverseCurve: TgMotion.easeIn,
  );
  late final AnimationController _hintFocus = AnimationController(
    vsync: this,
    value: 0.0,
    duration: const Duration(milliseconds: 130),
  );
  late final Animation<double> _hintFocusCurve = CurvedAnimation(
    parent: _hintFocus,
    curve: TgMotion.desktopEaseOut,
  );
  late final Listenable _hintChanges = Listenable.merge([
    _hintVisible,
    _hintFocus,
  ]);
  String? _lastText;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_updateDraft);
    _focus.addListener(_updateFocus);
    _updateDraft(animate: false);
    _updateFocus(animate: false);
  }

  @override
  void didUpdateWidget(TgComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusNode != oldWidget.focusNode) {
      (oldWidget.focusNode ?? _defaultFocus).removeListener(_updateFocus);
      _focus.addListener(_updateFocus);
      _updateFocus(animate: false);
    }
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_updateDraft);
      widget.controller.addListener(_updateDraft);
      _updateDraft(animate: false);
    }
  }

  void _updateFocus({bool animate = true}) {
    final target = _focus.hasFocus ? 1.0 : 0.0;
    if (!animate || (mounted && MediaQuery.disableAnimationsOf(context))) {
      _hintFocus.value = target;
    } else {
      _hintFocus.animateTo(target);
    }
  }

  // 根据输入框文本更新草稿状态与提示词显示动画。
  void _updateDraft({bool animate = true}) {
    final text = widget.controller.text;
    if (text == _lastText) return;
    _lastText = text;
    final isEmpty = text.isEmpty;
    _empty.value = isEmpty;
    _hasDraft.value = text.trim().isNotEmpty;
    final target = isEmpty ? 1.0 : 0.0;
    if (!animate || (mounted && MediaQuery.disableAnimationsOf(context))) {
      _hintVisible.value = target;
    } else {
      _hintVisible.animateTo(target);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        !widget.controller.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final ctrlOrMeta = keyboard.isControlPressed || keyboard.isMetaPressed;
    if (ctrlOrMeta && !keyboard.isAltPressed) {
      final controller = widget.controller;
      if (controller is MarkdownTextEditingController) {
        if (event.logicalKey == LogicalKeyboardKey.keyB &&
            !keyboard.isShiftPressed) {
          controller.toggleWrap('**');
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.keyI &&
            !keyboard.isShiftPressed) {
          controller.toggleWrap('*');
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.keyX &&
            keyboard.isShiftPressed) {
          controller.toggleWrap('~~');
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.keyM &&
            keyboard.isShiftPressed) {
          controller.toggleWrap('`');
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.keyK &&
            !keyboard.isShiftPressed) {
          controller.insertLink();
          return KeyEventResult.handled;
        }
      }
    }
    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    final desktop = tgIsDesktopLayout(context);
    final enterSends = desktop && TgPreferences.of(context).sendWithEnter;
    // 桌面端按设置区分 Enter 与 Ctrl+Enter 发送；移动端仅支持 Ctrl+Enter 发送。
    if (keyboard.isShiftPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isControlPressed == enterSends) {
      return KeyEventResult.ignored;
    }
    if (_hasDraft.value && !widget.sending.value) widget.onSend();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_updateDraft);
    _focus.removeListener(_updateFocus);
    _hintVisible.dispose();
    _hintFocus.dispose();
    _empty.dispose();
    _hasDraft.dispose();
    _hintLayout.dispose();
    _defaultFocus.dispose();
    super.dispose();
  }

  Widget _field(
    BuildContext context, {
    required TextStyle style,
    required Color cursor,
    required Color selection,
    required Color hint,
    required EdgeInsetsDirectional padding,
    Color? focusedHint,
    int? maxLines,
  }) => RepaintBoundary(
    child: CustomPaint(
      painter: TgComposerHint(
        hint: widget.hint,
        visibility: _hintCurve,
        focusShift: _hintFocusCurve,
        layout: _hintLayout,
        environment: (
          scale: MediaQuery.textScalerOf(context),
          direction: Directionality.of(context),
          locale: Localizations.maybeLocaleOf(context),
        ),
        style: style,
        padding: padding,
        color: hint,
        focusedColor: focusedHint,
        changes: _hintChanges,
      ),
      child: Padding(
        padding: padding,
        child: Semantics(
          label: widget.hint,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: TgEditableText(
              controller: widget.controller,
              focusNode: _focus,
              style: style,
              cursorColor: cursor,
              backgroundCursorColor: TgTheme.of(context).divider,
              selectionColor: selection,
              cursorWidth: focusedHint == null ? 2 : 1,
              minLines: 1,
              maxLines: maxLines,
              textInputAction: TextInputAction.newline,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _switchContent(Widget controls) {
    final active = widget.alternateActive;
    final alternate = widget.alternateContent;
    if (active == null || alternate == null) return controls;
    return ListenableBuilder(
      listenable: active,
      child: controls,
      builder: (context, child) {
        final duration = MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180);
        return AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (node, animation) =>
              FadeTransition(opacity: animation, child: node),
          child: active.value
              ? KeyedSubtree(
                  key: const ValueKey('composer_alternate'),
                  child: alternate,
                )
              : KeyedSubtree(
                  key: const ValueKey('composer_controls'),
                  child: child!,
                ),
        );
      },
    );
  }

  Widget _androidControls(BuildContext context, TgComposerColors colors) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      ?widget.leading,
      Expanded(
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: widget.leading == null ? 16 : 8,
          ),
          child: _field(
            context,
            style: Tg.text(18, color: colors.ink),
            cursor: colors.cursor,
            selection: colors.selection,
            hint: colors.hint,
            padding: const EdgeInsetsDirectional.only(top: 9, bottom: 10),
            maxLines: 6,
          ),
        ),
      ),
      if (widget.onAttach case final attach?)
        Builder(
          builder: (anchor) => TgBarButton(
            'msg_input_attach2',
            label: widget.attachLabel,
            width: 42,
            height: 44,
            iconColor: colors.hint,
            onTap: () => attach(anchor),
          ),
        ),
    ],
  );

  Widget _android(BuildContext context, TgComposerColors colors) => Padding(
    padding: const EdgeInsets.fromLTRB(7, 0, 7, 9),
    child: TgGlassSurface(
      radius: 22,
      colors: colors.glass,
      rimWidth: .5,
      solid: TgGlassSurface.prefersSolidOf(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: _switchContent(_androidControls(context, colors))),
          Stack(
            children: [
              TgComposerSend(
                hasDraft: _hasDraft,
                sending: widget.sending,
                label: widget.sendLabel,
                onSend: widget.onSend,
                fill: colors.send,
              ),
              if (widget.idleAction case final idle?)
                ListenableBuilder(
                  listenable: Listenable.merge([_hasDraft, widget.sending]),
                  child: idle,
                  builder: (context, child) {
                    final visible = !_hasDraft.value && !widget.sending.value;
                    final reduced = MediaQuery.disableAnimationsOf(context);
                    return IgnorePointer(
                      ignoring: !visible,
                      child: AnimatedOpacity(
                        opacity: visible ? 1.0 : 0.0,
                        duration: reduced
                            ? Duration.zero
                            : Duration(milliseconds: visible ? 150 : 220),
                        curve: const Cubic(0.23, 1.0, 0.32, 1.0),
                        child: AnimatedScale(
                          scale: visible ? 1.0 : 0.1,
                          duration: reduced
                              ? Duration.zero
                              : Duration(milliseconds: visible ? 150 : 220),
                          curve: const Cubic(0.23, 1.0, 0.32, 1.0),
                          child: child,
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final desktop = palette.desktopComposer;
    return widget._desktopHeight == null
        ? _android(context, palette.chat.composer)
        : TgDesktopComposerFrame(
            availableHeight: widget._desktopHeight!,
            colors: desktop,
            leading: widget.leading,
            trailing: widget.trailing,
            idleAction: widget.idleAction,
            hasDraft: _hasDraft,
            sending: widget.sending,
            sendLabel: widget.sendLabel,
            onSend: widget.onSend,
            onAttach: widget.onAttach,
            attachLabel: widget.attachLabel,
            wrapContent: _switchContent,
            field: _field(
              context,
              style: TgDesktopComposerFrame.font.copyWith(color: desktop.ink),
              cursor: desktop.ink,
              selection: desktop.selection,
              hint: desktop.hint,
              focusedHint: desktop.focusedHint,
              padding: TgDesktopComposerFrame.documentPadding,
            ),
          );
  }
}
