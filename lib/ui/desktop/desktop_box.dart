import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../motion.dart';
import '../page_route.dart';
import '../platform.dart';
import '../theme/theme.dart';

/// 复刻 Telegram Desktop 居中圆角弹窗容器（对照 `lib-ui-layers.style` `boxRadius: 8px`、`boxDuration: 200ms`）。
/// 内部自带独立路由栈，桌面端打开群资料、成员列表、机器人、标签或编辑页时不再以竖屏全屏覆盖整个窗口。
Future<T?> showTgDesktopBox<T>(
  BuildContext context,
  WidgetBuilder builder, {
  double maxWidth = 440,
  double maxHeight = 640,
  bool shrinkWrap = false,
  String label = 'Dialog',
}) {
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: true).context,
  );
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: label,
    barrierColor: const Color(0x66000000),
    transitionDuration: TgMotion.of(context, TgMotion.modal),
    pageBuilder: (dialogContext, _, _) => themes.wrap(
      _TgDesktopBoxShell(
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        shrinkWrap: shrinkWrap,
        onClose: () => Navigator.of(dialogContext).maybePop(),
        child: builder(dialogContext),
      ),
    ),
    transitionBuilder: (_, animation, _, child) =>
        TgMotion.boxTransition(animation, child, desktop: true),
  );
}

/// 自适应打开子页面：移动端/竖屏推入完整页面，桌面端/横屏以 Telegram Desktop 居中圆角弹窗承载。
Future<T?> pushTgAdaptivePage<T>(
  BuildContext context,
  WidgetBuilder builder, {
  double desktopWidth = 440,
  double desktopHeight = 640,
  String label = 'Dialog',
}) {
  if (tgIsDesktopLayout(context)) {
    return showTgDesktopBox<T>(
      context,
      builder,
      maxWidth: desktopWidth,
      maxHeight: desktopHeight,
      label: label,
    );
  }
  return pushTgPage<T>(context, builder);
}

class _TgDesktopBoxShell extends StatelessWidget {
  const _TgDesktopBoxShell({
    required this.maxWidth,
    required this.maxHeight,
    required this.shrinkWrap,
    required this.onClose,
    required this.child,
  });

  final double maxWidth, maxHeight;
  final bool shrinkWrap;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final w = math.min(maxWidth, math.max(300.0, size.width - 48));
    final h = math.min(maxHeight, math.max(320.0, size.height - 64));
    final dark = palette.brightness == Brightness.dark;
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: dark
              ? const Color(0x22ffffff)
              : const Color(0x14000000),
          width: 0.75,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x4d000000),
            blurRadius: 32,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: child,
      ),
    );
    return Center(
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): onClose,
        },
        child: Focus(
          autofocus: true,
          child: shrinkWrap
              ? ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: w, maxHeight: h),
                  child: box,
                )
              : SizedBox(width: w, height: h, child: box),
        ),
      ),
    );
  }
}
