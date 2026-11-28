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
    required super.delegate,
    super.key,
  });

  final HistoryRows rows;
  final Strings strings;
  final DateTime now;
  final Animation<double> opacity;
  final TgServiceLabelSurface? surface;

  void _configure(BuildContext context, RenderHistorySliver sliver) =>
      sliver.configure(rows, strings, now, (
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
  double? _labelY, _coveredDateBottom;
  final _clipLayer = LayerHandle<ClipRectLayer>();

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
    CellEnvironment environment,
  ) {
    if (_environment == environment &&
        _rows == rows &&
        _strings.locale == strings.locale) {
      return;
    }
    _rows = rows;
    _strings = strings;
    _now = now;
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
    _clipLayer.layer = null;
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
    _labelY = _coveredDateBottom = null;
    if (geometry!.paintExtent == 0) return;

    // 跳过顶边上方缓存的行，不遍历历史记录。
    var child = lastChild;
    while (child != null && _bottom(child) <= 0) {
      child = childBefore(child);
    }
    if (child == null || indexOf(child) >= _rows.length) return;
    final row = _rows[indexOf(child)];
    final top = _bottom(child) - child.size.height;
    if (top > 0) return;
    _layoutLabel(row.date);
    _labelY = TgServiceLabelLayout.floatingOffset;
    if (row.isDate) {
      // 日期行越过顶边后由浮动副本接替，列表项仍保留朗读标题。
      _coveredDateBottom = _bottom(child).clamp(0.0, geometry!.paintExtent);
      return;
    }

    child = childBefore(child);
    while (child != null) {
      final nextTop = _bottom(child) - child.size.height;
      if (nextTop >= _labelHeight) break;
      if (_rows[indexOf(child)].isDate) {
        _labelY = _labelY! + nextTop - _labelHeight;
        break;
      }
      child = childBefore(child);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final covered = _coveredDateBottom;
    if (covered == null) {
      _clipLayer.layer = null;
      super.paint(context, offset);
    } else {
      _clipLayer.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Rect.fromLTRB(
          0,
          covered,
          constraints.crossAxisExtent,
          geometry!.paintExtent,
        ),
        super.paint,
        oldLayer: _clipLayer.layer,
      );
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
