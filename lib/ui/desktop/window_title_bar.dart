import 'package:flutter/widgets.dart';

import '../painting/desktop_text.dart';
import '../theme/theme.dart';
import '../theme/window_chrome.dart';

/// 复刻 Telegram Desktop 28 像素自定义 Windows 顶栏：与四套主题完全统一并支持拖动、双击最大化与缩放控制。
class DesktopWindowTitleBar extends StatelessWidget {
  const DesktopWindowTitleBar({
    required this.title,
    this.showTitle = false,
    super.key,
  });

  static const double height = 28;

  final String title;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final colors = desktopWindowTitleColors(palette);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.background,
        border: Border(bottom: BorderSide(color: colors.border, width: 1)),
      ),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => startDesktopWindowDrag(),
                onDoubleTap: toggleDesktopWindowMaximize,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 12,
                      end: 8,
                    ),
                    child: showTitle
                        ? ValueListenableBuilder<String>(
                            valueListenable: desktopWindowTitle,
                            builder: (context, liveTitle, _) => Text(
                              liveTitle.isNotEmpty ? liveTitle : title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tgDesktopText(
                                12,
                                colors.ink,
                                semibold: true,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            _WindowCaptionButton(
              kind: _CaptionKind.minimize,
              ink: colors.ink,
              hoverBg: colors.hover,
              onTap: minimizeDesktopWindow,
            ),
            ValueListenableBuilder<bool>(
              valueListenable: desktopWindowMaximized,
              builder: (context, maximized, _) => _WindowCaptionButton(
                kind: maximized ? _CaptionKind.restore : _CaptionKind.maximize,
                ink: colors.ink,
                hoverBg: colors.hover,
                onTap: toggleDesktopWindowMaximize,
              ),
            ),
            _WindowCaptionButton(
              kind: _CaptionKind.close,
              ink: colors.ink,
              hoverBg: const Color(0xffe81123),
              hoverInk: const Color(0xffffffff),
              onTap: closeDesktopWindow,
            ),
          ],
        ),
      ),
    );
  }
}

enum _CaptionKind { minimize, maximize, restore, close }

class _WindowCaptionButton extends StatefulWidget {
  const _WindowCaptionButton({
    required this.kind,
    required this.ink,
    required this.hoverBg,
    required this.onTap,
    this.hoverInk,
  });

  final _CaptionKind kind;
  final Color ink, hoverBg;
  final Color? hoverInk;
  final VoidCallback onTap;

  @override
  State<_WindowCaptionButton> createState() => _WindowCaptionButtonState();
}

class _WindowCaptionButtonState extends State<_WindowCaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final glyphColor = _hovered && widget.hoverInk != null
        ? widget.hoverInk!
        : widget.ink;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: ColoredBox(
          color: _hovered ? widget.hoverBg : const Color(0x00000000),
          child: SizedBox(
            width: 46,
            height: DesktopWindowTitleBar.height,
            child: Center(
              child: CustomPaint(
                size: const Size(12, 12),
                painter: _CaptionGlyphPainter(widget.kind, glyphColor),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptionGlyphPainter extends CustomPainter {
  const _CaptionGlyphPainter(this.kind, this.color);
  final _CaptionKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.square;
    switch (kind) {
      case _CaptionKind.minimize:
        canvas.drawLine(const Offset(1, 6.5), const Offset(11, 6.5), paint);
      case _CaptionKind.maximize:
        canvas.drawRect(const Rect.fromLTWH(1.5, 1.5, 9, 9), paint);
      case _CaptionKind.restore:
        canvas.drawRect(const Rect.fromLTWH(1.5, 3.5, 7, 7), paint);
        final path = Path()
          ..moveTo(3.5, 3.5)
          ..lineTo(3.5, 1.5)
          ..lineTo(10.5, 1.5)
          ..lineTo(10.5, 8.5)
          ..lineTo(8.5, 8.5);
        canvas.drawPath(path, paint);
      case _CaptionKind.close:
        canvas.drawLine(const Offset(1.5, 1.5), const Offset(10.5, 10.5), paint);
        canvas.drawLine(const Offset(10.5, 1.5), const Offset(1.5, 10.5), paint);
    }
  }

  @override
  bool shouldRepaint(_CaptionGlyphPainter old) =>
      old.kind != kind || old.color != color;
}
