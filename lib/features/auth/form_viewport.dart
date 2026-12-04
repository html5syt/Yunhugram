import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../ui/platform.dart';

/// 首屏有足够高度时居中，键盘压缩视口时从顶边布局且仍能滚动。
class AuthFormViewport extends StatelessWidget {
  const AuthFormViewport({
    required this.centered,
    required this.topMargin,
    required this.child,
    super.key,
  });

  static const _sideMargin = 34.0;
  static const _bottomMargin = 88.0;
  static const _maxFormWidth = 360.0;

  final bool centered;
  final double topMargin;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        _sideMargin,
        topMargin,
        _sideMargin,
        _bottomMargin,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: centered
              ? math.max(0, constraints.maxHeight - topMargin - _bottomMargin)
              : 0,
        ),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxFormWidth),
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// 以完整窗口和系统栏判断插画是否显示，不使用键盘压缩后的可用高度。
bool showAuthEntryIllustration(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  final systemBars = MediaQuery.viewPaddingOf(context).vertical;
  if (tgIsDesktopLayout(context)) return size.height - systemBars >= 480;
  final compact = size.longestSide - systemBars <= 650;
  final landscapePhone = size.width > size.height && size.shortestSide < 600;
  return !compact && !landscapePhone;
}
