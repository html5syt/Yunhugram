import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../button.dart';
import '../theme/theme.dart';

/// 自定义自由选择与复制区域（不使用 material/cupertino）：
/// 支持桌面端鼠标拖选、快捷键复制，以及移动端长按选词、拖动手柄调整范围与 Telegram 风格悬浮工具栏。
class TgSelectableArea extends StatefulWidget {
  const TgSelectableArea({
    required this.strings,
    required this.child,
    super.key,
  });

  final Strings strings;
  final Widget child;

  @override
  State<TgSelectableArea> createState() => _TgSelectableAreaState();
}

class _TgSelectableAreaState extends State<TgSelectableArea> {
  final _focusNode = FocusNode(debugLabel: 'TgSelectableArea');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Overlay.maybeOf(context) == null) {
      return widget.child;
    }
    final palette = TgTheme.of(context);
    return SelectableRegion(
      focusNode: _focusNode,
      selectionControls: _TgSelectionHandleControls(
        accentColor: palette.accentText,
      ),
      contextMenuBuilder: (ctx, state) => _TgSelectionMenu(
        strings: widget.strings,
        state: state,
        palette: palette,
      ),
      child: widget.child,
    );
  }
}

class _TgSelectionMenu extends StatelessWidget {
  const _TgSelectionMenu({
    required this.strings,
    required this.state,
    required this.palette,
  });

  final Strings strings;
  final SelectableRegionState state;
  final TgPalette palette;

  @override
  Widget build(BuildContext context) {
    final anchors = state.contextMenuAnchors;
    final media = MediaQuery.sizeOf(context);
    const toolbarHeight = 40.0;
    const toolbarWidth = 152.0;
    final anchor = anchors.primaryAnchor;
    final left = (anchor.dx - toolbarWidth / 2)
        .clamp(8.0, math.max(8.0, media.width - toolbarWidth - 8.0))
        .toDouble();
    final preferTop = anchor.dy - toolbarHeight - 10.0;
    final top = preferTop >= 12.0
        ? preferTop
        : math
              .min(media.height - toolbarHeight - 12.0, anchor.dy + 12.0)
              .toDouble();
    final isDark = palette.brightness == Brightness.dark;

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.panel.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.divider, width: 0.7),
              boxShadow: [
                BoxShadow(
                  color: isDark
                      ? const Color(0x66000000)
                      : const Color(0x26000000),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TgButton(
                    label: strings('copy'),
                    radius: 7,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    onPressed: () {
                      Actions.maybeInvoke(context, CopySelectionTextIntent.copy);
                      state.hideToolbar();
                    },
                    child: Text(
                      strings('copy'),
                      style: Tg.text(
                        13.5,
                        color: palette.primaryText,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ),
                  TgButton(
                    label: strings('selectAll'),
                    radius: 7,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    onPressed: () {
                      state.selectAll(SelectionChangedCause.toolbar);
                    },
                    child: Text(
                      strings('selectAll'),
                      style: Tg.text(
                        13.5,
                        color: palette.primaryText,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TgSelectionHandleControls extends TextSelectionControls {
  _TgSelectionHandleControls({required this.accentColor});

  final Color accentColor;
  static const double _handleSize = 20.0;

  @override
  Size getHandleSize(double textLineHeight) =>
      const Size(_handleSize, _handleSize);

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) =>
      switch (type) {
        TextSelectionHandleType.left => const Offset(_handleSize, 0),
        TextSelectionHandleType.right => Offset.zero,
        TextSelectionHandleType.collapsed => const Offset(_handleSize / 2, 0),
      };

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    final handle = SizedBox(
      width: _handleSize,
      height: _handleSize,
      child: CustomPaint(
        painter: _TgHandlePainter(type: type, color: accentColor),
      ),
    );
    if (onTap == null) return handle;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: handle,
    );
  }

  @override
  Widget buildToolbar(
    BuildContext context,
    Rect globalEditableRegion,
    double textLineHeight,
    Offset selectionMidpoint,
    List<TextSelectionPoint> endpoints,
    TextSelectionDelegate delegate,
    ValueListenable<ClipboardStatus>? clipboardStatus,
    Offset? lastSecondaryTapDownPosition,
  ) => const SizedBox.shrink();
}

class _TgHandlePainter extends CustomPainter {
  const _TgHandlePainter({required this.type, required this.color});

  final TextSelectionHandleType type;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    final r = size.width / 2;
    canvas.drawCircle(Offset(r, r), r * 0.82, paint);
    switch (type) {
      case TextSelectionHandleType.left:
        canvas.drawRect(Rect.fromLTWH(r, 0, r * 0.82, r), paint);
      case TextSelectionHandleType.right:
        canvas.drawRect(
          Rect.fromLTWH(size.width * 0.18, 0, r * 0.82, r),
          paint,
        );
      case TextSelectionHandleType.collapsed:
        final path = Path()
          ..moveTo(r, 0)
          ..lineTo(r + r * 0.65, r * 0.7)
          ..lineTo(r - r * 0.65, r * 0.7)
          ..close();
        canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_TgHandlePainter old) =>
      old.type != type || old.color != color;
}
