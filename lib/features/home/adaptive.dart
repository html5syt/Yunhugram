import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../ui/page_route.dart';
import '../../ui/platform.dart';
import 'desktop_sidebar.dart';
import '../../ui/theme/theme.dart';

/// 栏宽和双栏切换条件取自桌面版 Telegram 的 `window.style` 和 `core_settings.h`。
class HomeAdaptive extends StatefulWidget {
  const HomeAdaptive({
    required this.left,
    required this.details,
    required this.placeholder,
    required this.selected,
    required this.searching,
    required this.onBack,
    this.detailsUseWindowInsets = false,
    super.key,
  });
  final Widget left, placeholder;
  final Widget Function(bool back) details;
  final bool selected, searching, detailsUseWindowInsets;
  final VoidCallback onBack;
  static double leftMinimumFor({required bool desktop}) =>
      desktop ? 260.0 + DesktopSidebar.width : 260.0;
  static const _mainMinimum = 380.0;
  static bool isWide(double width, {required bool desktop}) =>
      desktop && width >= leftMinimumFor(desktop: true) + _mainMinimum;

  @override
  State<HomeAdaptive> createState() => _HomeAdaptiveState();
}

class _HomeAdaptiveState extends State<HomeAdaptive> {
  double _ratio = 5 / 14;
  double? _dragStartX;
  double? _dragStartLeft;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final desktop = tgIsDesktopLayout(context);
        final wide = HomeAdaptive.isWide(width, desktop: desktop);
        final list = _HomeInsets(bottom: wide, child: widget.left);
        final detail = widget.selected ? widget.details(!wide) : null;
        final pane = detail == null
            ? null
            : widget.detailsUseWindowInsets
            ? detail
            : _HomeInsets(key: detail.key, bottom: true, child: detail);
        return PopScope(
          canPop: !widget.searching && (wide || !widget.selected),
          onPopInvokedWithResult: (popped, result) {
            if (!popped) widget.onBack();
          },
          child: wide
              ? _split(width, desktop, list, pane, TgTheme.of(context).divider)
              : _SingleColumn(list: list, detail: pane),
        );
      },
    ),
  );

  Widget _split(
    double width,
    bool desktop,
    Widget list,
    Widget? pane,
    Color divider,
  ) {
    final leftMin = HomeAdaptive.leftMinimumFor(desktop: desktop);
    final left = math
        .max(leftMin, width * _ratio)
        .clamp(leftMin, width - HomeAdaptive._mainMinimum)
        .toDouble();
    return Stack(
      children: [
        Row(
          children: [
            SizedBox(width: left, child: list),
            Expanded(
              child:
                  pane ?? _HomeInsets(bottom: true, child: widget.placeholder),
            ),
          ],
        ),
        Positioned(
          left: left - 3,
          top: 0,
          bottom: 0,
          width: 6,
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              key: const ValueKey('home_split_divider'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) {
                _dragStartX = d.globalPosition.dx;
                _dragStartLeft = left;
              },
              onHorizontalDragUpdate: (d) {
                final startX = _dragStartX;
                final startLeft = _dragStartLeft;
                if (startX == null || startLeft == null) return;
                final nextLeft = (startLeft + (d.globalPosition.dx - startX))
                    .clamp(leftMin, width - HomeAdaptive._mainMinimum);
                setState(() => _ratio = nextLeft / width);
              },
              onHorizontalDragEnd: (_) {
                _dragStartX = null;
                _dragStartLeft = null;
              },
              onHorizontalDragCancel: () {
                _dragStartX = null;
                _dragStartLeft = null;
              },
              child: Align(
                alignment: Alignment.center,
                child: SizedBox(
                  width: 1,
                  height: double.infinity,
                  child: ColoredBox(color: divider),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 列表和设置自行避开系统栏，聊天可在窗口边缘单独绘制壁纸。
class _HomeInsets extends StatelessWidget {
  const _HomeInsets({required this.bottom, required this.child, super.key});
  final bool bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    left: false,
    right: false,
    bottom: bottom,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: child,
      ),
    ),
  );
}

/// 打开聊天后，保留列表和滚动位置，暂停列表动画并禁止操作列表。
class _SingleColumn extends StatelessWidget {
  const _SingleColumn({required this.list, this.detail});
  final Widget list;
  final Widget? detail;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      IgnorePointer(
        ignoring: detail != null,
        child: ExcludeSemantics(
          excluding: detail != null,
          child: ExcludeFocus(
            excluding: detail != null,
            child: TickerMode(enabled: detail == null, child: list),
          ),
        ),
      ),
      ClipRect(
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : tgPageDuration,
          layoutBuilder: (active, previous) => Stack(
            fit: StackFit.expand,
            children: [
              for (final item in previous)
                IgnorePointer(
                  child: ExcludeSemantics(child: ExcludeFocus(child: item)),
                ),
              ?active,
            ],
          ),
          transitionBuilder: (child, animation) =>
              TgPageMotion(animation: animation, child: child),
          child: detail,
        ),
      ),
    ],
  );
}
