import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../ui/theme/theme.dart';

/// 气泡内可悬浮提示目标的全局矩形与显示文本。
typedef BubbleHoverTarget = ({Rect anchor, String text});

/// 格式化精确到秒的完整发送时间（YYYY-MM-DD HH:mm:ss）。
String formatExactTimestamp(DateTime dt) {
  final local = dt.toLocal();
  String p2(int n) => n < 10 ? '0$n' : '$n';
  return '${local.year}-${p2(local.month)}-${p2(local.day)} '
      '${p2(local.hour)}:${p2(local.minute)}:${p2(local.second)}';
}

/// 单个聊天记录列表共享的轻量悬浮提示控制器：不给每条气泡包裹额外控件。
class BubbleHoverTooltipController {
  OverlayEntry? _entry;
  Timer? _delay;
  BubbleHoverTarget? _pending;
  BubbleHoverTarget? _shown;
  bool _disposed = false;

  void update(BuildContext context, BubbleHoverTarget? target) {
    if (_disposed) return;
    if (target == null || target.text.trim().isEmpty) {
      hide();
      return;
    }
    if (_shown != null &&
        _shown!.text == target.text &&
        (_shown!.anchor.center - target.anchor.center).distance < 6) {
      return;
    }
    if (_pending != null &&
        _pending!.text == target.text &&
        (_pending!.anchor.center - target.anchor.center).distance < 6) {
      return;
    }
    _pending = target;
    _delay?.cancel();
    if (_shown != null) {
      _showNow(context, target);
      return;
    }
    _delay = Timer(const Duration(milliseconds: 240), () {
      if (_disposed || _pending != target || !context.mounted) return;
      _showNow(context, target);
    });
  }

  void _showNow(BuildContext context, BubbleHoverTarget target) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _removeEntry();
    _shown = target;
    final screen = MediaQuery.sizeOf(context);
    final dark = TgTheme.of(context).brightness == Brightness.dark;
    _entry = OverlayEntry(
      builder: (_) => _BubbleTooltipOverlay(
        anchor: target.anchor,
        text: target.text,
        screen: screen,
        dark: dark,
      ),
    );
    overlay.insert(_entry!);
  }

  void hide() {
    _pending = null;
    _delay?.cancel();
    _delay = null;
    _removeEntry();
  }

  void _removeEntry() {
    _shown = null;
    _entry?.remove();
    _entry = null;
  }

  void dispose() {
    _disposed = true;
    hide();
  }
}

class _BubbleTooltipOverlay extends StatelessWidget {
  const _BubbleTooltipOverlay({
    required this.anchor,
    required this.text,
    required this.screen,
    required this.dark,
  });

  final Rect anchor;
  final String text;
  final Size screen;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    const maxWidth = 280.0;
    const margin = 10.0;
    final placeBelow = anchor.top < 72.0;
    final centerX = anchor.center.dx
        .clamp(
          margin + 40.0,
          math.max(margin + 40.0, screen.width - margin - 40.0),
        )
        .toDouble();
    final left = (centerX - maxWidth / 2)
        .clamp(
          margin,
          math.max(margin, screen.width - maxWidth - margin),
        )
        .toDouble();

    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: left,
            top: placeBelow ? anchor.bottom + 6 : null,
            bottom: placeBelow ? null : screen.height - anchor.top + 6,
            width: maxWidth,
            child: Align(
              alignment: _horizontalAlign(centerX, left, maxWidth),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: dark
                      ? const Color(0xf018222d)
                      : const Color(0xeb202a36),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0x22ffffff),
                    width: 0.75,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x36000000),
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Text(
                    text,
                    style: Tg.text(
                      12,
                      color: const Color(0xfff4f7fb),
                    ).copyWith(height: 1.38),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Alignment _horizontalAlign(double centerX, double left, double boxWidth) {
    final rel = ((centerX - left) / boxWidth).clamp(0.0, 1.0);
    if (rel < 0.28) return Alignment.centerLeft;
    if (rel > 0.72) return Alignment.centerRight;
    return Alignment.center;
  }
}
