import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../ui/page_route.dart';
import '../../ui/theme.dart';

/// 栏宽和双栏切换条件取自桌面版 Telegram 的 `window.style` 和 `core_settings.h`。
class HomeAdaptive extends StatefulWidget {
  const HomeAdaptive({
    required this.left,
    required this.details,
    required this.placeholder,
    required this.selected,
    required this.searching,
    required this.onBack,
    super.key,
  });
  final Widget left, placeholder;
  final Widget Function(bool back) details;
  final bool selected, searching;
  final VoidCallback onBack;
  static const _leftMinimum = 260.0, _mainMinimum = 380.0;
  static bool isWide(double width) => width >= _leftMinimum + _mainMinimum;

  @override
  State<HomeAdaptive> createState() => _HomeAdaptiveState();
}

class _HomeAdaptiveState extends State<HomeAdaptive> {
  double _ratio = 5 / 14;
  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final wide = HomeAdaptive.isWide(width);
            final left = wide
                ? math
                      .max(HomeAdaptive._leftMinimum, width * _ratio)
                      .clamp(
                        HomeAdaptive._leftMinimum,
                        width - HomeAdaptive._mainMinimum,
                      )
                      .toDouble()
                : width;
            return PopScope(
              canPop: !widget.searching && (wide || !widget.selected),
              onPopInvokedWithResult: (popped, result) {
                if (!popped) widget.onBack();
              },
              child: wide
                  ? SafeArea(
                      top: false,
                      child: Stack(
                        children: [
                          Row(
                            children: [
                              SizedBox(width: left, child: widget.left),
                              Expanded(
                                child: widget.selected
                                    ? widget.details(false)
                                    : widget.placeholder,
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
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragUpdate: (d) => setState(
                                  () => _ratio =
                                      (left + d.delta.dx).clamp(
                                        HomeAdaptive._leftMinimum,
                                        width - HomeAdaptive._mainMinimum,
                                      ) /
                                      width,
                                ),
                                child: const Align(
                                  alignment: Alignment.center,
                                  child: SizedBox(
                                    width: 1,
                                    height: double.infinity,
                                    child: ColoredBox(color: Tg.divider),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : _SingleColumn(
                      list: widget.left,
                      detail: widget.selected ? widget.details(true) : null,
                    ),
            );
          },
        ),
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
          // 聊天和设置避开系统导航区，主页列表可绘制到窗口底边。
          child: detail == null ? null : SafeArea(top: false, child: detail!),
        ),
      ),
    ],
  );
}
