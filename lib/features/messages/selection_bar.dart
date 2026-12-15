import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';

/// 复刻 Telegram 聊天多选操作栏：平滑展开，支持批量复制、转发、撤回与删除。
class ChatSelectionBar extends StatelessWidget {
  const ChatSelectionBar({
    required this.count,
    required this.strings,
    required this.desktop,
    required this.canCopy,
    required this.canRecall,
    required this.onCancel,
    required this.onCopy,
    required this.onForward,
    required this.onRecall,
    required this.onDelete,
    super.key,
  });

  static const double height = 48;

  final int count;
  final Strings strings;
  final bool desktop, canCopy, canRecall;
  final VoidCallback onCancel, onCopy, onForward, onRecall, onDelete;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => SizeTransition(
        alignment: Alignment.topCenter,
        sizeFactor: animation,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: count <= 0
          ? const SizedBox.shrink(key: ValueKey('selection_bar_hidden'))
          : _SelectionBarContent(
              key: const ValueKey('selection_bar_visible'),
              count: count,
              strings: strings,
              desktop: desktop,
              canCopy: canCopy,
              canRecall: canRecall,
              onCancel: onCancel,
              onCopy: onCopy,
              onForward: onForward,
              onRecall: onRecall,
              onDelete: onDelete,
            ),
    );
  }
}

class _SelectionBarContent extends StatelessWidget {
  const _SelectionBarContent({
    required this.count,
    required this.strings,
    required this.desktop,
    required this.canCopy,
    required this.canRecall,
    required this.onCancel,
    required this.onCopy,
    required this.onForward,
    required this.onRecall,
    required this.onDelete,
    super.key,
  });

  final int count;
  final Strings strings;
  final bool desktop, canCopy, canRecall;
  final VoidCallback onCancel, onCopy, onForward, onRecall, onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final bg = desktop
        ? palette.desktopHeader.surface
        : palette.bar.surface.withValues(alpha: 0.96);
    final ink = palette.primaryText;
    final accent = palette.accentText;
    final bar = DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: desktop ? null : BorderRadius.circular(18),
        border: desktop
            ? Border(bottom: BorderSide(color: palette.divider, width: 0.5))
            : Border.all(color: palette.divider.withValues(alpha: 0.6), width: 0.5),
        boxShadow: desktop
            ? null
            : const [
                BoxShadow(
                  color: Color(0x18000000),
                  blurRadius: 10,
                  offset: Offset(0, 2),
                ),
              ],
      ),
      child: SizedBox(
          height: ChatSelectionBar.height,
          child: Row(
            children: [
              SizedBox(
                width: 44,
                height: ChatSelectionBar.height,
                child: TgButton(
                  label: strings('cancel'),
                  padding: EdgeInsets.zero,
                  onPressed: onCancel,
                  child: Center(
                    child: TgIcon(
                      'miniplayer_close',
                      size: 20,
                      color: palette.secondaryText,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  strings('selectedCount').replaceFirst('{count}', '$count'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: desktop
                      ? tgDesktopText(14, ink, semibold: true)
                      : Tg.text(16, color: ink, weight: FontWeight.w600),
                ),
              ),
              if (canCopy)
                _ActionIcon(
                  icon: 'menu_copy_s',
                  label: strings('copy'),
                  color: accent,
                  onTap: onCopy,
                ),
              _ActionIcon(
                icon: 'msg_arrow_forward',
                label: strings('forward'),
                color: accent,
                onTap: onForward,
              ),
              if (canRecall)
                _ActionIcon(
                  icon: 'msg_delete',
                  label: strings('recall'),
                  color: palette.errorText,
                  onTap: onRecall,
                )
              else
                _ActionIcon(
                  icon: 'msg_delete',
                  label: strings('delete'),
                  color: palette.errorText,
                  onTap: onDelete,
                ),
              const SizedBox(width: 6),
            ],
          ),
        ),
      );
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onCancel},
      child: desktop
          ? bar
          : Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: bar,
              ),
            ),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String icon, label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 42,
    height: ChatSelectionBar.height,
    child: TgButton(
      label: label,
      padding: EdgeInsets.zero,
      onPressed: onTap,
      child: Center(child: TgIcon(icon, size: 21, color: color)),
    ),
  );
}
