import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../painting/text_layout.dart';
import 'row_interaction.dart';
import '../theme/theme.dart';

/// 按 Telegram 的 TextCell 与 TextDetailCell 绘制单行操作和双行资料。
class TgDetailRow extends StatefulWidget {
  const TgDetailRow({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.leadingExtent = 48,
    this.onTap,
    this.accent = false,
    this.titleColor,
    this.divider = false,
    this.toggled,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? leading, trailing;
  final double leadingExtent;
  final VoidCallback? onTap;
  final bool accent, divider;
  final Color? titleColor;
  final bool? toggled;

  @override
  State<TgDetailRow> createState() => _TgDetailRowState();
}

class _TgDetailRowState extends State<TgDetailRow> {
  final _title = TgTextLayout(), _subtitle = TgTextLayout();
  final _highlight = ValueNotifier(false);

  @override
  void dispose() {
    _highlight.dispose();
    _title.dispose();
    _subtitle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final env = (
      scale: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    final start = widget.leading == null ? 23.0 : 23 + widget.leadingExtent;
    final end = widget.trailing == null ? 16.0 : 56.0;
    final isDetail = widget.subtitle != null;
    final height = math.max(
      isDetail ? 64.0 : 50.0,
      env.scale.scale(16) + (isDetail ? env.scale.scale(13) + 24 : 20),
    );
    final body = CustomPaint(
      size: Size(double.infinity, height),
      painter: _DetailPainter(
        widget,
        TgTheme.of(context),
        env,
        _title,
        _subtitle,
        _highlight,
        start,
        end,
      ),
      child: widget.leading == null && widget.trailing == null
          ? null
          : SizedBox(
              height: height,
              width: double.infinity,
              child: Stack(
                children: [
                  if (widget.leading case final leading?)
                    PositionedDirectional(
                      start: 20,
                      top: 0,
                      bottom: 0,
                      width: 28,
                      child: Center(child: leading),
                    ),
                  if (widget.trailing case final trailing?)
                    PositionedDirectional(
                      end: 16,
                      top: 0,
                      bottom: 0,
                      child: Center(child: trailing),
                    ),
                ],
              ),
            ),
    );
    return widget.onTap == null
        ? Semantics(
            label: widget.title,
            value: widget.subtitle,
            toggled: widget.toggled,
            child: body,
          )
        : TgRowInteraction(
            label: widget.title,
            value: widget.subtitle,
            toggled: widget.toggled,
            onTap: widget.onTap,
            highlight: _highlight,
            child: body,
          );
  }
}

class _DetailPainter extends CustomPainter {
  _DetailPainter(
    this.row,
    this.palette,
    this.env,
    this.title,
    this.subtitle,
    this.highlight,
    this.start,
    this.end,
  ) : super(repaint: highlight);

  final TgDetailRow row;
  final TgPalette palette;
  final CellEnvironment env;
  final TgTextLayout title, subtitle;
  final ValueNotifier<bool> highlight;
  final double start, end;

  @override
  void paint(Canvas canvas, Size size) {
    final rtl = env.direction == TextDirection.rtl;
    final paint = Paint()
      ..color = highlight.value ? palette.rowHighlight : palette.surface;
    canvas.drawRect(Offset.zero & size, paint);
    final width = size.width - start - end;
    title.layout(
      row.title,
      Tg.text(16, color: row.titleColor ?? (row.accent ? palette.accentText : palette.primaryText)),
      env,
      width,
    );
    final detail = row.subtitle;
    if (detail != null) {
      subtitle.layout(
        detail,
        Tg.text(13, color: palette.secondaryText),
        env,
        width,
      );
    }
    final y =
        (size.height -
            title.height -
            (detail == null ? 0 : subtitle.height + 3)) /
        2;
    title.paint(
      canvas,
      Offset(rtl ? size.width - start - title.width : start, y),
    );
    if (detail != null) {
      subtitle.paint(
        canvas,
        Offset(
          rtl ? size.width - start - subtitle.width : start,
          y + title.height + 3,
        ),
      );
    }
    if (row.divider) {
      paint
        ..color = palette.divider
        ..strokeWidth = 0;
      canvas.drawLine(
        Offset(rtl ? 0 : start, size.height - .5),
        Offset(rtl ? size.width - start : size.width, size.height - .5),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DetailPainter old) =>
      old.row != row ||
      old.env != env ||
      old.palette != palette ||
      old.start != start ||
      old.end != end;
}
