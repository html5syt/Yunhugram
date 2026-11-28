import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import '../../l10n/calendar.dart';
import '../../l10n/strings.dart';
import '../../ui/painting/text_layout.dart';
import '../../ui/service_label.dart';
import 'history_rows.dart';

/// 倒序聊天列表在消息上方绘制浮动日期，不再叠一层列表或日期组件。
class HistorySliver extends SliverList {
  const HistorySliver({
    required this.rows,
    required this.strings,
    required this.now,
    required this.opacity,
    required this.surface,
    required this.topObstruction,
    required super.delegate,
    super.key,
  });

  final HistoryRows rows;
  final Strings strings;
  final DateTime now;
  final Animation<double> opacity;
  final TgServiceLabelSurface? surface;
  final double topObstruction;

  void _configure(BuildContext context, RenderHistorySliver sliver) =>
      sliver.configure(rows, strings, now, topObstruction, (
        scale: MediaQuery.textScalerOf(context),
        direction: Directionality.of(context),
        locale: Localizations.maybeLocaleOf(context),
      ));

  @override
  RenderHistorySliver createRenderObject(BuildContext context) {
    final sliver = RenderHistorySliver(
      opacity,
      childManager: context as SliverMultiBoxAdaptorElement,
    );
    sliver.surface = surface;
    _configure(context, sliver);
    return sliver;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderHistorySliver renderObject,
  ) {
    renderObject.opacity = opacity;
    renderObject.surface = surface;
    _configure(context, renderObject);
  }
}

/// 布局时找日期，淡入淡出时只更新绘制。
class RenderHistorySliver extends RenderSliverList {
  RenderHistorySliver(this._opacity, {required super.childManager});

  final _label = TgServiceLabelLayout();
  late HistoryRows _rows;
  late Strings _strings;
  late DateTime _now;
  CellEnvironment? _environment;
  Animation<double> _opacity;
  TgServiceLabelSurface? _surface;
  DateTime? _date;
  double _labelWidth = 0, _labelHeight = 0;
  double _topObstruction = 0;
  double? _labelY;
  RenderBox? _coveredDate;

  set opacity(Animation<double> value) {
    if (_opacity == value) return;
    if (attached) _opacity.removeListener(markNeedsPaint);
    _opacity = value;
    if (attached) _opacity.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  set surface(TgServiceLabelSurface? value) {
    if (_surface == value) return;
    if (attached) _surface?.removeListener(markNeedsPaint);
    _surface = value;
    if (attached) _surface?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  void configure(
    HistoryRows rows,
    Strings strings,
    DateTime now,
    double topObstruction,
    CellEnvironment environment,
  ) {
    if (_environment == environment &&
        _rows == rows &&
        _topObstruction == topObstruction &&
        _strings.locale == strings.locale) {
      return;
    }
    _rows = rows;
    _strings = strings;
    _now = now;
    _topObstruction = topObstruction;
    _environment = environment;
    _date = null;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _opacity.addListener(markNeedsPaint);
    _surface?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _opacity.removeListener(markNeedsPaint);
    _surface?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  /// 反向列表的布局坐标从底边起算，转为从上向下的绘制坐标。
  double _bottom(RenderBox child) =>
      geometry!.paintExtent - childMainAxisPosition(child);

  void _layoutLabel(DateTime date) {
    final width = constraints.crossAxisExtent;
    if (_date == date && _labelWidth == width) return;
    _date = date;
    _labelWidth = width;
    _labelHeight = _label
        .layout(
          chatDateLabel(_strings, date, _now),
          _environment!,
          BoxConstraints.tightFor(width: width),
        )
        .height;
  }

  @override
  void performLayout() {
    super.performLayout();
    _labelY = null;
    _coveredDate = null;
    final extent = geometry!.paintExtent;
    if (extent == 0) return;

    // 倒序列表从底部排起。内容短时，列表绘制顶边可能还未到顶栏下边。
    final anchor =
        _topObstruction - (constraints.remainingPaintExtent - extent);
    if (anchor < 0 || anchor >= extent) return;
    var child = lastChild;
    while (child != null && _bottom(child) <= anchor) {
      child = childBefore(child);
    }
    if (child == null || indexOf(child) >= _rows.length) return;
    final row = _rows[indexOf(child)];
    final top = _bottom(child) - child.size.height;
    if (top > anchor) return;
    _layoutLabel(row.date);
    _labelY = anchor + TgServiceLabelLayout.floatingOffset;
    if (row.isDate) {
      // 只隐藏被接替的日期行，其他消息仍可画到顶栏下方。
      _coveredDate = child;
      return;
    }

    child = childBefore(child);
    while (child != null) {
      final nextTop = _bottom(child) - child.size.height;
      if (nextTop >= anchor + _labelHeight) break;
      if (_rows[indexOf(child)].isDate) {
        _labelY = _labelY! + nextTop - anchor - _labelHeight;
        break;
      }
      child = childBefore(child);
    }
  }

  /// 日期行仍在列表中供朗读，绘制时只跳过由浮动副本接替的一行。
  void _paintWithoutDate(
    PaintingContext context,
    Offset offset,
    RenderBox date,
  ) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child == date) continue;
      final height = paintExtentOf(child);
      final position = childMainAxisPosition(child);
      if (position < constraints.remainingPaintExtent &&
          position + height > 0) {
        context.paintChild(
          child,
          offset +
              Offset(childCrossAxisPosition(child), _bottom(child) - height),
        );
      }
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final covered = _coveredDate;
    if (covered == null) {
      super.paint(context, offset);
    } else {
      _paintWithoutDate(context, offset, covered);
    }
    final y = _labelY;
    final opacity = covered == null ? _opacity.value : 1.0;
    if (y != null && opacity > 0) {
      // 暂无按日期定位的历史接口，浮动日期只显示，不响应点击。
      _label.paint(
        context.canvas,
        this,
        offset,
        surface: _surface,
        floatingY: y,
        opacity: opacity,
      );
    }
  }
}
