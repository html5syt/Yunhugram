import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import 'controller.dart';
import 'models.dart';

/// 复刻 Telegram Desktop 最左侧 72 像素宽的文件夹与菜单侧栏（`Window::FiltersMenu`）。
class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    required this.home,
    required this.strings,
    required this.activeTab,
    required this.onMenuTap,
    required this.onSelectAllChats,
    required this.onSelectFolder,
    required this.onEditFolders,
    super.key,
  });

  static const double width = 72;

  final HomeController home;
  final Strings strings;
  final int activeTab;
  final VoidCallback onMenuTap;
  final VoidCallback onSelectAllChats;
  final ValueChanged<String> onSelectFolder;
  final VoidCallback onEditFolders;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final amoled = palette.isAmoledNight;
    // 色值直接取自 tdesktop night.tdesktop-theme、AMOLED 纯黑与默认浅色主题定义。
    final bg = amoled
        ? const Color(0xff000000)
        : (dark ? const Color(0xff0e1621) : const Color(0xff293a4c));
    final activeBg = amoled
        ? const Color(0xff161616)
        : (dark ? const Color(0xff25303e) : const Color(0xff1e2c3a));
    final activeColor = const Color(0xff5eb5f7);
    final activeTextColor = const Color(0xff64b9fa);
    final idleColor = const Color(0xff768c9e);
    final badgeBg = const Color(0xff5eb5f7);
    final badgeMuted = const Color(0xff768c9e);

    return ColoredBox(
      color: bg,
      child: SizedBox(
        width: width,
        child: Column(
          children: [
            // 顶部 54 像素汉堡菜单键，与聊天列表搜索顶栏齐平。
            SizedBox(
              width: width,
              height: 54,
              child: TgButton(
                key: const ValueKey('desktop_menu_button'),
                label: strings('menu'),
                padding: EdgeInsets.zero,
                highlightColor: activeBg,
                onPressed: onMenuTap,
                child: Center(
                  child: CustomPaint(
                    size: const Size(20, 16),
                    painter: _HamburgerPainter(idleColor),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  home.folders,
                  home.conversations,
                ]),
                builder: (context, _) {
                  final chats = home.conversations.value;
                  final folders = home.folders.folders;
                  final selectedId = home.folders.selected;
                  final allUnread = _countUnread(chats);
                  final isChats = activeTab == 0;
                  return ListView(
                    padding: const EdgeInsets.only(bottom: 8),
                    children: [
                      _RailItem(
                        label: strings('allChats'),
                        selected: isChats && selectedId == null,
                        unread: allUnread,
                        bg: bg,
                        activeBg: activeBg,
                        activeColor: activeColor,
                        activeTextColor: activeTextColor,
                        idleColor: idleColor,
                        badgeBg: badgeBg,
                        kind: _RailIconKind.allChats,
                        onTap: onSelectAllChats,
                      ),
                      for (final folder in folders)
                        _RailItem(
                          label: folder.title,
                          selected: isChats && selectedId == folder.id,
                          unread: _countUnread(
                            chats.where(folder.accepts).toList(growable: false),
                          ),
                          bg: bg,
                          activeBg: activeBg,
                          activeColor: activeColor,
                          activeTextColor: activeTextColor,
                          idleColor: idleColor,
                          badgeBg: badgeMuted,
                          kind: _RailIconKind.folder,
                          onTap: () => onSelectFolder(folder.id),
                        ),
                      _RailItem(
                        label: strings('editFolders'),
                        selected: false,
                        unread: 0,
                        bg: bg,
                        activeBg: activeBg,
                        activeColor: activeColor,
                        activeTextColor: activeTextColor,
                        idleColor: idleColor,
                        badgeBg: badgeMuted,
                        kind: _RailIconKind.edit,
                        onTap: onEditFolders,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _countUnread(List<Conversation> list) {
    var total = 0;
    for (final c in list) {
      if (c.unread > 0) total += c.unread;
    }
    return total;
  }
}

enum _RailIconKind { allChats, folder, edit }

class _RailItem extends StatefulWidget {
  const _RailItem({
    required this.label,
    required this.selected,
    required this.unread,
    required this.bg,
    required this.activeBg,
    required this.activeColor,
    required this.activeTextColor,
    required this.idleColor,
    required this.badgeBg,
    required this.kind,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final int unread;
  final Color bg, activeBg, activeColor, activeTextColor, idleColor, badgeBg;
  final _RailIconKind kind;
  final VoidCallback onTap;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ink = widget.selected
        ? widget.activeColor
        : _hovered
        ? const Color(0xffb5c7d6)
        : widget.idleColor;
    final fill = widget.selected
        ? widget.activeBg
        : _hovered
        ? widget.activeBg.withValues(alpha: 0.45)
        : const Color(0x00000000);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          color: fill,
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 44,
                height: 30,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(26, 24),
                      painter: _RailIconPainter(widget.kind, ink),
                    ),
                    if (widget.unread > 0)
                      Positioned(
                        top: -3,
                        right: -2,
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 19,
                            minHeight: 19,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: widget.badgeBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: widget.selected ? widget.activeBg : widget.bg,
                              width: 2,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            widget.unread > 999
                                ? '${math.min(widget.unread, 99999)}'
                                : '${widget.unread}',
                            style: tgDesktopText(
                              10,
                              const Color(0xffffffff),
                              semibold: true,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: tgDesktopText(11, widget.selected ? widget.activeTextColor : ink, semibold: widget.selected),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HamburgerPainter extends CustomPainter {
  const _HamburgerPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final y in [2.0, 8.0, 14.0]) {
      canvas.drawLine(Offset(1, y), Offset(size.width - 1, y), paint);
    }
  }

  @override
  bool shouldRepaint(_HamburgerPainter old) => old.color != color;
}

class _RailIconPainter extends CustomPainter {
  const _RailIconPainter(this.kind, this.color);
  final _RailIconKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()
      ..isAntiAlias = true
      ..color = color;
    switch (kind) {
      case _RailIconKind.allChats:
        final bubble = RRect.fromRectAndRadius(
          const Rect.fromLTWH(2, 2, 22, 16),
          const Radius.circular(8),
        );
        canvas.drawRRect(bubble, fill);
        final tail = Path()
          ..moveTo(7, 17)
          ..lineTo(4, 22)
          ..lineTo(12, 18)
          ..close();
        canvas.drawPath(tail, fill);
      case _RailIconKind.folder:
        final path = Path()
          ..moveTo(2, 6)
          ..quadraticBezierTo(2, 4, 4, 4)
          ..lineTo(10, 4)
          ..lineTo(12.5, 7)
          ..lineTo(22, 7)
          ..quadraticBezierTo(24, 7, 24, 9)
          ..lineTo(24, 19)
          ..quadraticBezierTo(24, 21, 22, 21)
          ..lineTo(4, 21)
          ..quadraticBezierTo(2, 21, 2, 19)
          ..close();
        canvas.drawPath(path, fill);
      case _RailIconKind.edit:
        final stroke = Paint()
          ..isAntiAlias = true
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round;
        for (final (y, knobX) in const [(6.0, 9.0), (12.0, 17.0), (18.0, 11.0)]) {
          canvas.drawLine(Offset(3, y), Offset(23, y), stroke);
          canvas.drawCircle(Offset(knobX, y), 2.3, fill);
        }
    }
  }

  @override
  bool shouldRepaint(_RailIconPainter old) =>
      old.kind != kind || old.color != color;
}
