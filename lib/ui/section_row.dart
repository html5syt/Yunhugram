import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import 'painting/cell_image.dart';
import 'painting/text_layout.dart';
import 'row_interaction.dart';
import 'theme.dart';

const _height = 32.0;
const _inset = 16.0;
const _fontSize = 14.0;
const _arrowSize = 20.0;
const _gap = 8.0;

/// 原版灰色分区行；支持折叠和行尾补充文字，占满列表提供的宽度。
class TgSectionRow extends StatefulWidget {
  const TgSectionRow({
    required this.title,
    this.trailing,
    this.expanded,
    this.onTap,
    super.key,
  }) : assert((expanded == null) == (onTap == null));

  final String title;
  final String? trailing;
  final bool? expanded;
  final VoidCallback? onTap;

  @override
  State<TgSectionRow> createState() => _TgSectionRowState();
}

class _TgSectionRowState extends State<TgSectionRow>
    with SingleTickerProviderStateMixin {
  final _title = TgTextLayout(), _trailing = TgTextLayout();
  final _highlight = ValueNotifier(false), _imageVersion = ValueNotifier(0);
  late final _arrow = TgCellImage(() => _imageVersion.value++);
  late final _rotation = AnimationController(vsync: this, value: _target);
  late final _repaint = Listenable.merge([
    _highlight,
    _imageVersion,
    _rotation,
  ]);
  bool _reduceMotion = false;

  double get _target => widget.expanded == true ? 1 : 0;

  void _bindArrow() => _arrow.bind(
    widget.expanded == null
        ? null
        : const AssetImage('assets/telegram/msg_arrowright.webp'),
    createLocalImageConfiguration(context),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _rotation.value = _target;
    _bindArrow();
  }

  @override
  void didUpdateWidget(covariant TgSectionRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded == widget.expanded) return;
    if ((oldWidget.expanded == null) != (widget.expanded == null)) {
      _bindArrow();
      _highlight.value = false;
    }
    if (_reduceMotion ||
        oldWidget.expanded == null ||
        widget.expanded == null) {
      _rotation.value = _target;
    } else {
      _rotation.animateTo(
        _target,
        duration: Tg.duration,
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final surface = CustomPaint(
      painter: _SectionPainter(
        labels: (widget.title, widget.trailing),
        env: (
          scale: scale,
          direction: Directionality.of(context),
          locale: Localizations.maybeLocaleOf(context),
        ),
        palette: TgTheme.of(context),
        layouts: (_title, _trailing),
        arrow: widget.expanded == null ? null : _arrow,
        rotation: _rotation,
        highlight: _highlight,
        repaint: _repaint,
      ),
      size: Size(
        double.infinity,
        math.max(_height, scale.scale(_fontSize) + 12),
      ),
    );
    final onTap = widget.onTap;
    return onTap == null
        ? Semantics(
            header: true,
            label: widget.title,
            value: widget.trailing,
            child: surface,
          )
        : TgRowInteraction(
            label: widget.title,
            value: widget.trailing,
            expanded: widget.expanded,
            onTap: onTap,
            highlight: _highlight,
            child: surface,
          );
  }

  @override
  void dispose() {
    _arrow.unbind();
    _rotation.dispose();
    _imageVersion.dispose();
    _highlight.dispose();
    _title.dispose();
    _trailing.dispose();
    super.dispose();
  }
}

class _SectionPainter extends CustomPainter {
  _SectionPainter({
    required this.labels,
    required this.env,
    required this.palette,
    required this.layouts,
    required this.arrow,
    required this.rotation,
    required this.highlight,
    required Listenable repaint,
  }) : _titleStyle = Tg.text(
         _fontSize,
         color: palette.sectionText,
         weight: FontWeight.w500,
       ),
       _trailingStyle = Tg.text(_fontSize, color: palette.sectionText),
       super(repaint: repaint);

  final (String, String?) labels;
  final CellEnvironment env;
  final TgPalette palette;
  final (TgTextLayout, TgTextLayout) layouts;
  final TgCellImage? arrow;
  final Animation<double> rotation;
  final ValueListenable<bool> highlight;
  final TextStyle _titleStyle, _trailingStyle;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, _paint..color = palette.sectionBackground);
    if (highlight.value) {
      canvas.drawRect(bounds, _paint..color = palette.rowHighlight);
    }
    final ltr = env.direction == TextDirection.ltr;
    double x(double start, double width) =>
        ltr ? start : size.width - start - width;
    final inset = math.min(_inset, size.width / 4);
    final available = size.width - inset * 2;
    var leading = 0.0;
    if (arrow != null && available >= _arrowSize) {
      final center = Offset(
        x(inset, _arrowSize) + _arrowSize / 2,
        size.height / 2,
      );
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(
        ltr
            ? rotation.value * math.pi / 2
            : math.pi - rotation.value * math.pi / 2,
      );
      arrow!.paint(
        canvas,
        Rect.fromCenter(
          center: Offset.zero,
          width: _arrowSize,
          height: _arrowSize,
        ),
        tint: palette.sectionText,
      );
      canvas.restore();
      leading = _arrowSize + _gap;
    }

    final labelWidth = available - leading;
    if (labelWidth <= 0) return;
    var titleWidth = labelWidth;
    if (labels.$2 case final text? when labelWidth > _gap) {
      final trailing = layouts.$2;
      trailing.layout(text, _trailingStyle, env, (labelWidth - _gap) / 2);
      final start = size.width - inset - trailing.width;
      trailing.paint(
        canvas,
        Offset(x(start, trailing.width), (size.height - trailing.height) / 2),
      );
      titleWidth -= trailing.width + _gap;
    }
    final title = layouts.$1;
    title.layout(labels.$1, _titleStyle, env, titleWidth);
    title.paint(
      canvas,
      Offset(x(inset + leading, title.width), (size.height - title.height) / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _SectionPainter oldDelegate) =>
      labels != oldDelegate.labels ||
      env != oldDelegate.env ||
      palette != oldDelegate.palette ||
      arrow != oldDelegate.arrow;
}
