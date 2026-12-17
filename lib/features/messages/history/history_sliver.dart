import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import '../../../l10n/calendar.dart';
import '../../../l10n/strings.dart';
import '../../../ui/desktop/desktop_chat_metrics.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/service_label.dart';
import '../../../ui/theme/preferences.dart';
import '../message.dart';
import 'history_avatars.dart';
import 'history_rows.dart';
import 'history_top_layer.dart';

/// 倒序排列消息，布局时为顶部绘制层确定浮动日期。
class HistorySliver extends SliverList {
  const HistorySliver({
    required this.rows,
    required this.strings,
    required this.now,
    required this.floatingDate,
    required this.surface,
    required this.topObstruction,
    required this.desktop,
    required this.group,
    this.selfSender,
    this.onTapAvatar,
    required super.delegate,
    super.key,
  });

  final HistoryRows rows;
  final Strings strings;
  final DateTime now;
  final HistoryFloatingDate floatingDate;
  final TgServiceLabelSurface? surface;
  final double topObstruction;
  final bool desktop, group;
  final HistoryAvatarSender? selfSender;
  final ValueChanged<ChatMessage>? onTapAvatar;

  void _configure(BuildContext context, RenderHistorySliver sliver) =>
      sliver.configure(
        rows,
        strings,
        now,
        topObstruction,
        group,
        desktop ? createLocalImageConfiguration(context) : null,
        (
          scale: MediaQuery.textScalerOf(context),
          direction: Directionality.of(context),
          locale: Localizations.maybeLocaleOf(context),
        ),
        alignLeftWide: TgPreferences.of(context).alignMessagesLeftWide,
        selfSender: selfSender,
        onTapAvatar: onTapAvatar,
      );

  @override
  RenderHistorySliver createRenderObject(BuildContext context) {
    final sliver = RenderHistorySliver(
      floatingDate,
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
    renderObject.floatingDate = floatingDate;
    renderObject.surface = surface;
    _configure(context, renderObject);
  }
}

/// 管理日期行与浮动副本的交接，消息仍可滚入顶栏背后。
class RenderHistorySliver extends RenderSliverList {
  RenderHistorySliver(this._floatingDate, {required super.childManager});

  HistoryFloatingDate _floatingDate;
  late HistoryRows _rows;
  late Strings _strings;
  late DateTime _now;
  CellEnvironment? _environment;
  TgServiceLabelSurface? _surface;
  DateTime? _date;
  double _labelWidth = 0, _labelHeight = 0;
  double _topObstruction = 0;
  double _dateClipTop = 0;
  RenderBox? _coveredDate;
  bool _desktop = false;
  bool _group = false;
  bool _alignLeftWide = false;
  HistoryAvatarSender? _selfSender;
  ValueChanged<ChatMessage>? _onTapAvatar;
  ChatMessage? _pressedAvatarMessage;
  Offset? _pressedAvatarGlobal;
  ImageConfiguration? _avatarConfig;
  DesktopHistoryAvatars? _avatars;

  set floatingDate(HistoryFloatingDate value) {
    if (_floatingDate == value) return;
    _floatingDate = value;
    _date = null;
    markNeedsLayout();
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
    bool group,
    ImageConfiguration? avatarConfig,
    CellEnvironment environment, {
    bool alignLeftWide = false,
    HistoryAvatarSender? selfSender,
    ValueChanged<ChatMessage>? onTapAvatar,
  }) {
    _onTapAvatar = onTapAvatar;
    if (_environment == environment &&
        _rows == rows &&
        _avatarConfig == avatarConfig &&
        _group == group &&
        _alignLeftWide == alignLeftWide &&
        _selfSender == selfSender &&
        _topObstruction == topObstruction &&
        _strings.locale == strings.locale) {
      return;
    }
    _rows = rows;
    _desktop = avatarConfig != null;
    _avatarConfig = avatarConfig;
    _group = group;
    _alignLeftWide = alignLeftWide;
    _selfSender = selfSender;
    if (!_desktop) {
      _avatars?.clear();
      _avatars = null;
    }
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
    _surface?.addListener(markNeedsPaint);
    if (_avatars != null) markNeedsLayout();
  }

  @override
  void detach() {
    _surface?.removeListener(markNeedsPaint);
    _avatars?.clear();
    super.detach();
  }

  /// 反向列表的布局坐标从底边起算，转为从上向下的绘制坐标。
  double _bottom(RenderBox child) =>
      geometry!.paintExtent - childMainAxisPosition(child);

  void _layoutLabel(DateTime date) {
    final width = constraints.crossAxisExtent;
    if (_date == date && _labelWidth == width) return;
    _date = date;
    _labelWidth = width;
    _labelHeight = _floatingDate.layout(
      (_desktop ? desktopChatDateLabel : chatDateLabel)(_strings, date, _now),
      _environment!,
      width,
      desktop: _desktop,
    );
  }

  @override
  void performLayout() {
    super.performLayout();
    _coveredDate = null;
    // 内容短时，反向列表的绘制顶边可能还未到顶栏下边。
    final extent = geometry!.paintExtent;
    _dateClipTop =
        _topObstruction - (constraints.remainingPaintExtent - extent);
    _floatingDate.topDay = null;
    _floatingDate.value = _placeDate(extent);
    if (_avatarConfig case final config?) {
      (_avatars ??= DesktopHistoryAvatars(markNeedsPaint)).layout(
        this,
        _rows,
        _group,
        config,
        _environment!,
        alignLeftWide: _alignLeftWide,
        selfSender: _selfSender,
      );
    }
  }

  HistoryDatePlacement? _placeDate(double extent) {
    final anchor = _dateClipTop;
    if (anchor < 0 || anchor >= extent) return null;
    var child = lastChild;
    while (child != null && _bottom(child) <= anchor) {
      child = childBefore(child);
    }
    if (child == null || indexOf(child) >= _rows.length) return null;
    final row = _rows[indexOf(child)];
    final top = _bottom(child) - child.size.height;
    if (top > anchor) return null;
    _floatingDate.topDay = row.date;
    _layoutLabel(row.date);
    if (_desktop) return _placeDesktopDate(child, row, anchor, top);
    if (row.isDate) {
      _coveredDate = child;
      return (shift: 0, replacesRow: true);
    }

    for (
      child = childBefore(child);
      child != null;
      child = childBefore(child)
    ) {
      final nextTop = _bottom(child) - child.size.height;
      if (nextTop >= anchor + _labelHeight) break;
      final index = indexOf(child);
      if (_rows[index].isDate) {
        // 最早的日期出现时直接让位，其他日期逐步推走浮动副本。
        if (index == _rows.length - 1) return null;
        return (shift: nextTop - anchor - _labelHeight, replacesRow: false);
      }
    }
    return (shift: 0, replacesRow: false);
  }

  /// 日期不能盖住下一天。只查找与标签高度相交的下方消息。
  HistoryDatePlacement? _placeDesktopDate(
    RenderBox child,
    HistoryRow row,
    double anchor,
    double top,
  ) {
    const bottomMargin = TgServiceLabelLayout.desktopMarginBottom;
    final limit =
        anchor +
        _labelHeight -
        bottomMargin +
        TgDesktopChatMetrics.messageBottom;
    var bottom = _bottom(child);
    var next = childBefore(child);
    while (bottom < limit &&
        next != null &&
        _rows[indexOf(next)].date == row.date) {
      bottom = _bottom(next);
      next = childBefore(next);
    }
    final shift = bottom < limit ? bottom - limit : 0.0;
    if (row.isDate) _coveredDate = child;
    final pillHeight =
        _labelHeight - TgServiceLabelLayout.desktopMarginTop - bottomMargin;
    return (
      shift: shift,
      replacesRow: row.isDate && anchor + shift < top + pillHeight,
    );
  }

  @override
  bool hitTest(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final avatars = _avatars;
    if (_onTapAvatar != null &&
        avatars != null &&
        !avatars.isEmpty &&
        geometry != null &&
        mainAxisPosition >= 0 &&
        mainAxisPosition <= geometry!.paintExtent &&
        crossAxisPosition >= 0 &&
        crossAxisPosition <= constraints.crossAxisExtent) {
      final visual = Offset(
        crossAxisPosition,
        geometry!.paintExtent - mainAxisPosition,
      );
      final hit = avatars.messageAt(visual);
      if (hit != null) {
        _pressedAvatarMessage = hit;
        result.add(
          SliverHitTestEntry(
            this,
            mainAxisPosition: mainAxisPosition,
            crossAxisPosition: crossAxisPosition,
          ),
        );
        return true;
      }
    }
    return super.hitTest(
      result,
      mainAxisPosition: mainAxisPosition,
      crossAxisPosition: crossAxisPosition,
    );
  }

  @override
  void handleEvent(PointerEvent event, SliverHitTestEntry entry) {
    if (_onTapAvatar == null) return;
    if (event is PointerDownEvent) {
      final avatars = _avatars;
      if (avatars != null && geometry != null) {
        final visual = Offset(
          entry.crossAxisPosition,
          geometry!.paintExtent - entry.mainAxisPosition,
        );
        _pressedAvatarMessage = avatars.messageAt(visual);
        _pressedAvatarGlobal = event.position;
      }
    } else if (event is PointerUpEvent) {
      final msg = _pressedAvatarMessage;
      final start = _pressedAvatarGlobal;
      _pressedAvatarMessage = null;
      _pressedAvatarGlobal = null;
      if (msg != null &&
          start != null &&
          (event.position - start).distance < 12) {
        _onTapAvatar?.call(msg);
      }
    } else if (event is PointerCancelEvent) {
      _pressedAvatarMessage = null;
      _pressedAvatarGlobal = null;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _paintRows(context, offset);
    if (_avatars case final avatars? when !avatars.isEmpty) {
      avatars.paint(context.canvas, offset);
    }
  }

  void _paintRows(PaintingContext context, Offset offset) {
    if (_coveredDate == null && (_desktop || _dateClipTop <= 0)) {
      super.paint(context, offset);
      return;
    }
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final height = paintExtentOf(child);
      final position = childMainAxisPosition(child);
      if (position >= constraints.remainingPaintExtent ||
          position + height <= 0) {
        continue;
      }
      // 普通日期行留在列表中供朗读，绘制时跳过被接替或已离开顶部的日期。
      final bottom = _bottom(child);
      if (child == _coveredDate ||
          (bottom <= _dateClipTop &&
              indexOf(child) < _rows.length &&
              _rows[indexOf(child)].isDate)) {
        continue;
      }
      context.paintChild(
        child,
        offset + Offset(childCrossAxisPosition(child), bottom - height),
      );
    }
  }
}
