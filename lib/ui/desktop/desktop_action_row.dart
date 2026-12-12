import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../painting/cell_image.dart';
import '../painting/desktop_text.dart';
import '../painting/text_layout.dart';
import '../controls/menu_glyphs.dart';
import '../controls/row_interaction.dart';

/// 自绘桌面操作行。菜单、邀请入口等可共用文字排版和图标。
class TgDesktopActionRow extends StatefulWidget {
  const TgDesktopActionRow({
    required this.title,
    required this.onTap,
    required this.ink,
    required this.hover,
    this.icon,
    this.glyph,
    this.iconColor,
    this.hotIconColor,
    this.hotInk,
    this.trailingInset = rightInset,
    this.focusNode,
    super.key,
  });

  static const height = 34.0;
  static const textInset = 54.0;
  static const rightInset = 23.0;
  static const fontSize = 13.0;

  static double scaledHeight(TextScaler scale) =>
      math.max(height, scale.scale(fontSize) + 16);

  final String title;
  final VoidCallback onTap;
  final Color ink, hover;
  final AssetImage? icon;
  final TgMenuGlyph? glyph;
  final Color? iconColor, hotIconColor, hotInk;
  final double trailingInset;
  final FocusNode? focusNode;

  @override
  State<TgDesktopActionRow> createState() => _TgDesktopActionRowState();
}

class _TgDesktopActionRowState extends State<TgDesktopActionRow> {
  final _label = TgTextLayout();
  final _highlight = ValueNotifier(false), _hover = ValueNotifier(false);
  final _imageVersion = ValueNotifier(0);
  late final _icon = TgCellImage(() => _imageVersion.value++);
  late final _repaint = Listenable.merge([_highlight, _hover, _imageVersion]);

  void _bindIcon() =>
      _icon.bind(widget.icon, createLocalImageConfiguration(context));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindIcon();
  }

  @override
  void didUpdateWidget(TgDesktopActionRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.icon != widget.icon) _bindIcon();
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    return MouseRegion(
      onEnter: (_) => _hover.value = true,
      onExit: (_) => _hover.value = false,
      child: TgRowInteraction(
        label: widget.title,
        onTap: widget.onTap,
        highlight: _highlight,
        focusNode: widget.focusNode,
        child: CustomPaint(
          size: Size(double.infinity, TgDesktopActionRow.scaledHeight(scale)),
          painter: _ActionPainter(
            row: widget,
            env: (
              scale: scale,
              direction: Directionality.of(context),
              locale: Localizations.maybeLocaleOf(context),
            ),
            label: _label,
            icon: _icon,
            active: () => _highlight.value || _hover.value,
            repaint: _repaint,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _icon.unbind();
    _label.dispose();
    _imageVersion.dispose();
    _highlight.dispose();
    _hover.dispose();
    super.dispose();
  }
}

class _ActionPainter extends CustomPainter {
  _ActionPainter({
    required this.row,
    required this.env,
    required this.label,
    required this.icon,
    required this.active,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final TgDesktopActionRow row;
  final CellEnvironment env;
  final TgTextLayout label;
  final TgCellImage icon;
  final bool Function() active;
  final _paint = Paint();
  late final _style = tgDesktopText(TgDesktopActionRow.fontSize, row.ink);

  @override
  void paint(Canvas canvas, Size size) {
    final selected = active();
    if (selected) {
      canvas.drawRect(Offset.zero & size, _paint..color = row.hover);
    }
    double x(double start, double width) =>
        env.direction == TextDirection.ltr ? start : size.width - start - width;
    final hasLeading = row.glyph != null || row.icon != null;
    final start = hasLeading ? TgDesktopActionRow.textInset : 16.0;
    final tint = (selected ? row.hotIconColor : null) ?? row.iconColor ?? row.ink;
    if (row.glyph case final glyph?) {
      paintTgMenuGlyph(
        canvas,
        Rect.fromLTWH(x(17, 20), (size.height - 20) / 2, 20, 20),
        glyph,
        tint,
      );
    } else if (row.icon != null) {
      icon.paint(
        canvas,
        Rect.fromLTWH(x(17, 20), (size.height - 20) / 2, 20, 20),
        tint: tint,
      );
    }
    label.layout(
      row.title,
      _style,
      env,
      size.width - start - row.trailingInset,
    );
    label.paint(
      canvas,
      Offset(x(start, label.width), (size.height - label.height) / 2),
      color: selected ? row.hotInk : null,
    );
  }

  @override
  bool shouldRepaint(_ActionPainter oldDelegate) =>
      row != oldDelegate.row || env != oldDelegate.env;
}
