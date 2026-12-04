import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../desktop/desktop_icon_button.dart';
import '../theme/theme.dart';
import '../typography.dart';

/// 桌面输入区的实色底面、编辑器范围和发送键，不管理草稿。
class TgDesktopComposerFrame extends StatelessWidget {
  const TgDesktopComposerFrame({
    required this.availableHeight,
    required this.colors,
    required this.field,
    required this.hasDraft,
    required this.sending,
    required this.sendLabel,
    required this.onSend,
    this.leading,
    this.trailing,
    this.idleAction,
    this.wrapContent,
    this.onAttach,
    this.attachLabel = '',
    super.key,
  });

  final double availableHeight;
  final TgDesktopComposerColors colors;
  final Widget field;
  final Widget? leading, trailing, idleAction;
  final Widget Function(Widget)? wrapContent;
  final ValueListenable<bool> hasDraft, sending;
  final String sendLabel;
  final VoidCallback onSend;
  final ValueChanged<BuildContext>? onAttach;
  final String attachLabel;

  static const _rowHeight = 46.0;
  static const _buttonWidth = 44.0;
  static const _edge = 2.0;
  static const _fieldPadding = 9.0;
  static const documentPadding = EdgeInsetsDirectional.all(4);
  static const _historyMin = 49.0;
  static const _fieldMin = _rowHeight - 2 * _fieldPadding;
  static const _fieldMax = 224.0;
  static TextStyle get font =>
      tgPlatformFont('TelegramDesktop').copyWith(fontSize: 13);

  @override
  Widget build(BuildContext context) {
    final maxHeight = (availableHeight - 2 * _fieldPadding - _historyMin).clamp(
      _fieldMin,
      _fieldMax,
    );
    final controls = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ?leading,
        SizedBox(
          width: _edge + _buttonWidth,
          height: _rowHeight,
          child: onAttach == null
              ? null
              : Builder(
                  builder: (anchor) => TgDesktopIconButton(
                    label: attachLabel,
                    onTap: () => onAttach!(anchor),
                    icon: const AssetImage(
                      'assets/telegram/msg_input_attach2.webp',
                    ),
                    iconBounds: const Rect.fromLTWH(11, 11, 24, 24),
                    pressBounds: const Rect.fromLTWH(3, 3, 40, 40),
                    color: colors.hint,
                    hoverColor: colors.ink,
                    pressColor: colors.send.withAlpha(25),
                  ),
                ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              0,
              _fieldPadding,
              trailing == null ? _buttonWidth : 0,
              _fieldPadding,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: _fieldMin,
                maxHeight: maxHeight,
              ),
              child: field,
            ),
          ),
        ),
        ?trailing,
      ],
    );
    return ColoredBox(
      color: colors.surface,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: _edge),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: wrapContent?.call(controls) ?? controls),
            _desktopSend(),
          ],
        ),
      ),
    );
  }

  Widget _desktopSend() => SizedBox(
    width: _buttonWidth,
    height: _rowHeight,
    child: TextFieldTapRegion(
      child: ListenableBuilder(
        listenable: Listenable.merge([hasDraft, sending]),
        builder: (context, _) {
          final busy = sending.value;
          final showIdle = !hasDraft.value && !busy && idleAction != null;
          final tint = busy ? colors.disabledSend : colors.send;
          final child = showIdle
              ? KeyedSubtree(
                  key: const ValueKey('composer_idle'),
                  child: idleAction!,
                )
              : TgDesktopIconButton(
                  key: const ValueKey('composer_send'),
                  label: sendLabel,
                  onTap: hasDraft.value && !busy ? onSend : null,
                  visible: hasDraft.value || busy,
                  icon: const AssetImage('assets/telegram/input_send.png'),
                  iconBounds: const Rect.fromLTWH(10, 11, 24, 24),
                  pressBounds: const Rect.fromLTWH(2, 3, 40, 40),
                  color: tint,
                  hoverColor: tint,
                  pressColor: colors.send.withAlpha(25),
                );
          return AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (node, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween(begin: 0.72, end: 1.0).animate(animation),
                child: node,
              ),
            ),
            child: child,
          );
        },
      ),
    ),
  );
}
