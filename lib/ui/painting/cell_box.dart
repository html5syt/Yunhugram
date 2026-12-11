import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';

/// 列表行不创建子控件，自行处理点击和读屏操作。
abstract class TgCellBox extends RenderBox {
  final _tap = TapGestureRecognizer();
  final _longPress = LongPressGestureRecognizer();

  void setActions(
    VoidCallback? tap,
    VoidCallback? longPress, {
    ValueChanged<Offset>? onSecondaryAt,
  }) {
    final changed =
        (_tap.onTap == null) != (tap == null) ||
        (_longPress.onLongPress == null) != (longPress == null);
    _tap.onTap = tap;
    _tap.onSecondaryTapUp = onSecondaryAt != null
        ? (details) => onSecondaryAt(details.globalPosition)
        : (longPress == null ? null : (_) => longPress());
    _longPress.onLongPress = longPress;
    if (changed) markNeedsSemanticsUpdate();
  }

  @override
  bool hitTestSelf(Offset position) =>
      _tap.onTap != null ||
      _tap.onSecondaryTapUp != null ||
      _longPress.onLongPress != null;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent) {
      _tap.addPointer(event);
      _longPress.addPointer(event);
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config.isSemanticBoundary = true;
    if (_tap.onTap != null) {
      config.isButton = true;
      config.onTap = () => _tap.onTap?.call();
    }
    if (_longPress.onLongPress != null) {
      config.onLongPress = () => _longPress.onLongPress?.call();
    }
  }

  @override
  void dispose() {
    _tap.dispose();
    _longPress.dispose();
    super.dispose();
  }
}
