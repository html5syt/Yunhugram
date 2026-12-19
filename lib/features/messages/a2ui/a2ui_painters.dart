import 'package:flutter/widgets.dart';

import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';

/// 与聊天气泡一致的 Telegram 风格自绘卡片容器。
class A2uiCardBox extends StatelessWidget {
  const A2uiCardBox({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return CustomPaint(
      painter: _A2uiCardPainter(
        fill: p.groupedSurface,
        border: p.divider.withValues(alpha: 0.72),
        shadow: p.desktopHeader.shadow,
      ),
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    );
  }
}

class _A2uiCardPainter extends CustomPainter {
  const _A2uiCardPainter({
    required this.fill,
    required this.border,
    required this.shadow,
  });

  final Color fill;
  final Color border;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));
    if (shadow.a > 0) {
      canvas.drawRRect(
        rrect.shift(const Offset(0, 1)),
        Paint()
          ..color = shadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
    }
    canvas.drawRRect(rrect, Paint()..color = fill);
    canvas.drawRRect(
      rrect.deflate(0.375),
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75,
    );
  }

  @override
  bool shouldRepaint(_A2uiCardPainter old) =>
      old.fill != fill || old.border != border || old.shadow != shadow;
}

/// Telegram 风格自绘圆角标签胶囊。
class A2uiBadgePill extends StatelessWidget {
  const A2uiBadgePill({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: CustomPaint(
        painter: _A2uiBadgePainter(
          fill: p.accentText.withValues(alpha: 0.13),
          border: p.accentText.withValues(alpha: 0.24),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(
            text,
            style: Tg.text(12.5, color: p.accentText, weight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

class _A2uiBadgePainter extends CustomPainter {
  const _A2uiBadgePainter({required this.fill, required this.border});

  final Color fill;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(12),
    );
    canvas.drawRRect(rrect, Paint()..color = fill);
    canvas.drawRRect(
      rrect.deflate(0.35),
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7,
    );
  }

  @override
  bool shouldRepaint(_A2uiBadgePainter old) =>
      old.fill != fill || old.border != border;
}

/// 自绘细分割线，支持水平与垂直方向。
class A2uiHairlineDivider extends StatelessWidget {
  const A2uiHairlineDivider({this.vertical = false, super.key});

  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return Padding(
      padding: vertical
          ? const EdgeInsets.symmetric(horizontal: 6)
          : const EdgeInsets.symmetric(vertical: 4),
      child: CustomPaint(
        size: vertical ? const Size(1, 24) : const Size(double.infinity, 1),
        painter: _A2uiDividerPainter(color: p.divider, vertical: vertical),
      ),
    );
  }
}

class _A2uiDividerPainter extends CustomPainter {
  const _A2uiDividerPainter({required this.color, required this.vertical});

  final Color color;
  final bool vertical;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.75;
    if (vertical) {
      final x = size.width / 2;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    } else {
      final y = size.height / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_A2uiDividerPainter old) =>
      old.color != color || old.vertical != vertical;
}

/// Telegram 风格自绘标签页栏，底部指示条由画笔绘制。
class A2uiTabStrip extends StatelessWidget {
  const A2uiTabStrip({
    required this.titles,
    required this.selectedIndex,
    required this.onSelect,
    super.key,
  });

  final List<String> titles;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < titles.length; i++)
            TgButton(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onPressed: () => onSelect(i),
              child: CustomPaint(
                painter: _A2uiTabUnderlinePainter(
                  active: i == selectedIndex,
                  color: p.accentText,
                ),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    titles[i],
                    style: Tg.text(
                      14.5,
                      color: i == selectedIndex
                          ? p.accentText
                          : p.secondaryText,
                      weight: i == selectedIndex
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _A2uiTabUnderlinePainter extends CustomPainter {
  const _A2uiTabUnderlinePainter({required this.active, required this.color});

  final bool active;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (!active) return;
    final rect = Rect.fromLTWH(0, size.height - 2.5, size.width, 2.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(1.25)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_A2uiTabUnderlinePainter old) =>
      old.active != active || old.color != color;
}

/// 视频或音频组件的自绘卡片占位，点击后按安全链接规则打开对应地址。
class A2uiMediaTile extends StatelessWidget {
  const A2uiMediaTile({
    required this.isAudio,
    required this.title,
    this.subtitle,
    this.onOpen,
    super.key,
  });

  final bool isAudio;
  final String title;
  final String? subtitle;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final tile = A2uiCardBox(
      child: Row(
        children: [
          CustomPaint(
            size: const Size.square(38),
            painter: _A2uiMediaGlyphPainter(
              bg: p.accentText.withValues(alpha: 0.14),
              fg: p.accentText,
              isAudio: isAudio,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Tg.text(14.5, color: p.primaryText, weight: FontWeight.w500),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(12.5, color: p.secondaryText),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (onOpen == null) return tile;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onOpen, child: tile),
    );
  }
}

class _A2uiMediaGlyphPainter extends CustomPainter {
  const _A2uiMediaGlyphPainter({
    required this.bg,
    required this.fg,
    required this.isAudio,
  });

  final Color bg;
  final Color fg;
  final bool isAudio;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawCircle(center, size.width / 2, Paint()..color = bg);
    if (isAudio) {
      final paint = Paint()
        ..color = fg
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.4;
      const heights = [0.24, 0.48, 0.34, 0.56, 0.28];
      final startX = center.dx - 8;
      for (var i = 0; i < heights.length; i++) {
        final x = startX + i * 4.0;
        final halfH = size.height * heights[i] * 0.5;
        canvas.drawLine(
          Offset(x, center.dy - halfH),
          Offset(x, center.dy + halfH),
          paint,
        );
      }
    } else {
      final path = Path()
        ..moveTo(center.dx - 4.5, center.dy - 7)
        ..lineTo(center.dx + 8, center.dy)
        ..lineTo(center.dx - 4.5, center.dy + 7)
        ..close();
      canvas.drawPath(path, Paint()..color = fg);
    }
  }

  @override
  bool shouldRepaint(_A2uiMediaGlyphPainter old) =>
      old.bg != bg || old.fg != fg || old.isAudio != isAudio;
}
