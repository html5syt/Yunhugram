import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/button.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/theme/theme.dart';

class ChatBoardHeader extends StatelessWidget {
  const ChatBoardHeader({
    required this.title,
    required this.subtitle,
    required this.backLabel,
    required this.desktop,
    required this.onBack,
    super.key,
  });

  final String title, subtitle, backLabel;
  final bool desktop;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return SizedBox(
      height: desktop ? 54 : 56,
      child: Row(
        children: [
          const SizedBox(width: 4),
          SizedBox.square(
            dimension: 44,
            child: TgButton(
              key: const ValueKey('boards_back'),
              label: backLabel,
              radius: 22,
              padding: EdgeInsets.zero,
              onPressed: onBack,
              child: Center(
                child: TgIcon(
                  'ic_ab_back',
                  size: desktop ? 21 : 24,
                  color: desktop ? p.secondaryText : p.bar.title,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: desktop
                      ? tgDesktopText(15, p.primaryText, semibold: true)
                      : Tg.text(17, color: p.bar.title, weight: FontWeight.w600),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: desktop
                      ? tgDesktopText(12, p.secondaryText)
                      : Tg.text(13, color: p.secondaryText),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
    );
  }
}

/// 复刻 Telegram 群话题顶部横排分区栏：左侧分区图标 + 「全部」+ 各群看板标签与底部激活色条。
class ChatBoardTopicStrip extends StatelessWidget {
  const ChatBoardTopicStrip({
    required this.strings,
    required this.boards,
    required this.selectedIndex,
    required this.desktop,
    required this.boardName,
    required this.boardBotId,
    required this.onSelect,
    super.key,
  });

  final Strings strings;
  final List<Map<String, dynamic>> boards;
  final int? selectedIndex;
  final bool desktop;
  final String Function(Map<String, dynamic>, int) boardName;
  final String Function(Map<String, dynamic>, int) boardBotId;
  final ValueChanged<int?> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final height = desktop ? 42.0 : 44.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.divider, width: 0.75)),
      ),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
              child: CustomPaint(
                size: const Size.square(20),
                painter: _TopicsStripIconPainter(p.secondaryText),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Row(
                  children: [
                    _TopicTab(
                      key: const ValueKey('board_tab_all'),
                      title: strings('allBoardsTab'),
                      selected: selectedIndex == null,
                      desktop: desktop,
                      onTap: () => onSelect(null),
                    ),
                    for (var i = 0; i < boards.length; i++)
                      _TopicTab(
                        key: ValueKey('board_tab_$i'),
                        title: boardName(boards[i], i),
                        selected: selectedIndex == i,
                        desktop: desktop,
                        leading: TgAvatar(
                          id: boardBotId(boards[i], i),
                          name: boardName(boards[i], i),
                          url: (boards[i]['botAvatar'] as String?) ?? '',
                          size: 18,
                        ),
                        onTap: () => onSelect(i),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopicTab extends StatefulWidget {
  const _TopicTab({
    required this.title,
    required this.selected,
    required this.desktop,
    required this.onTap,
    this.leading,
    super.key,
  });

  final String title;
  final bool selected, desktop;
  final Widget? leading;
  final VoidCallback onTap;

  @override
  State<_TopicTab> createState() => _TopicTabState();
}

class _TopicTabState extends State<_TopicTab> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final textColor = widget.selected
        ? p.accentText
        : (_hovered ? p.primaryText : p.secondaryText);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.title,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: IntrinsicWidth(
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.leading case final icon?) ...[
                          icon,
                          const SizedBox(width: 6),
                        ],
                        Text(
                          widget.title,
                          maxLines: 1,
                          style: widget.desktop
                              ? tgDesktopText(
                                  13.5,
                                  textColor,
                                  semibold: widget.selected,
                                )
                              : Tg.text(
                                  14,
                                  color: textColor,
                                  weight: widget.selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.selected)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: p.accentText,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(2),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 复刻 Telegram 话题栏最左侧的分栏样式图标。
class _TopicsStripIconPainter extends CustomPainter {
  const _TopicsStripIconPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(1.5, 3, s - 3, s - 6),
        const Radius.circular(4),
      ),
      stroke,
    );
    canvas.drawLine(
      Offset(2, s * 0.46),
      Offset(s - 2, s * 0.46),
      stroke,
    );
  }

  @override
  bool shouldRepaint(_TopicsStripIconPainter old) => old.color != color;
}
