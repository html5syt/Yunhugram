import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/page_route.dart';
import '../../ui/theme/theme.dart';
import 'heading.dart';

/// 本人资料、群资料和私聊资料共用三段式头像展开/收起交互层（1:1 对照 Telegram `ProfileActivity`）。
class ProfileScrollHeading extends StatefulWidget {
  const ProfileScrollHeading({
    required this.user,
    required this.strings,
    required this.scroll,
    required this.child,
    this.toolbar,
    this.toolbarBuilder,
    this.onExpandedAvatarTap,
    this.enableHero = true,
    super.key,
  }) : assert(toolbar != null || toolbarBuilder != null);

  final Map<String, dynamic> user;
  final Strings strings;
  final ScrollController scroll;
  final Widget child;
  final Widget? toolbar;
  final Widget Function(BuildContext context, Color iconColor, double expand)?
  toolbarBuilder;
  final VoidCallback? onExpandedAvatarTap;
  final bool enableHero;

  @override
  State<ProfileScrollHeading> createState() => _ProfileScrollHeadingState();
}

class _ProfileScrollHeadingState extends State<ProfileScrollHeading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expand = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    reverseDuration: const Duration(milliseconds: 260),
  );
  bool _settlingScroll = false;
  bool _headerDragging = false;
  bool _startedExpanded = false;

  @override
  void dispose() {
    _expand.dispose();
    super.dispose();
  }

  void _animateExpand(bool open) {
    final target = open ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _expand.value = target;
    } else {
      _expand.animateTo(target, curve: tgPageCurve);
    }
  }

  void _onAvatarTap() {
    if (_expand.value >= 0.85) {
      final onExpanded = widget.onExpandedAvatarTap;
      if (onExpanded != null) {
        onExpanded();
      } else {
        _animateExpand(false);
      }
      return;
    }
    _animateExpand(true);
  }

  bool _onScrollNotification(ScrollNotification event) {
    if (event.depth != 0) return false;
    // 顶部继续下拉时实时推动头像由圆展开为全宽方形。
    if (event is OverscrollNotification && event.overscroll < 0) {
      if (widget.scroll.hasClients && widget.scroll.offset <= 0.5) {
        final delta = (-event.overscroll) / 160.0;
        _expand.value = (_expand.value + delta).clamp(0.0, 1.0);
      }
      return false;
    }
    // 已展开状态下向上滚动列表，平滑收起头像回圆形态。
    if (event is ScrollUpdateNotification &&
        (event.scrollDelta ?? 0) > 0 &&
        _expand.value > 0.01 &&
        !_headerDragging) {
      _animateExpand(false);
      return false;
    }
    if (event is ScrollEndNotification) {
      if (_expand.value > 0.01 && _expand.value < 0.99 && !_headerDragging) {
        _animateExpand(_expand.value >= 0.33);
        return false;
      }
      // 中途松手时按 ProfileActivity.settleHeader 自动吸附至完全展开或完全收进顶栏。
      if (_expand.value < 0.01 && widget.scroll.hasClients && !_settlingScroll) {
        final offset = widget.scroll.offset;
        const limit = ProfileHeading.expandedHeight;
        if (offset > 2 && offset < limit - 2) {
          final target = offset < limit * 0.4 ? 0.0 : limit;
          _settlingScroll = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !widget.scroll.hasClients) {
              _settlingScroll = false;
              return;
            }
            if (MediaQuery.disableAnimationsOf(context)) {
              widget.scroll.jumpTo(target);
              _settlingScroll = false;
            } else {
              widget.scroll
                  .animateTo(
                    target,
                    duration: const Duration(milliseconds: 220),
                    curve: tgPageCurve,
                  )
                  .whenComplete(() => _settlingScroll = false);
            }
          });
        }
      }
    }
    return false;
  }

  void _onHeaderDragStart(DragStartDetails _) {
    _headerDragging = true;
    _startedExpanded = _expand.value >= 0.5;
  }

  void _onHeaderDragUpdate(DragUpdateDetails details) {
    final dy = details.primaryDelta ?? 0;
    if (dy == 0) return;
    if (_expand.value > 0 || (dy > 0 && (!widget.scroll.hasClients || widget.scroll.offset <= 0.5))) {
      _expand.value = (_expand.value + dy / 160.0).clamp(0.0, 1.0);
    }
  }

  void _onHeaderDragEnd(DragEndDetails details) {
    _headerDragging = false;
    final vel = details.primaryVelocity ?? 0;
    if (vel > 450) {
      _animateExpand(true);
    } else if (vel < -450) {
      _animateExpand(false);
    } else {
      final threshold = _startedExpanded ? 0.67 : 0.33;
      _animateExpand(_expand.value >= threshold);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final fullHeight = ProfileHeading.fullExpandHeight(constraints.maxWidth);
        final extraShift = fullHeight - (Tg.barHeight + ProfileHeading.expandedHeight);
        return NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _expand,
                  child: widget.child,
                  builder: (_, child) => Transform.translate(
                    offset: Offset(0, extraShift * _expand.value),
                    child: child,
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragStart: _onHeaderDragStart,
                  onVerticalDragUpdate: _onHeaderDragUpdate,
                  onVerticalDragEnd: _onHeaderDragEnd,
                  onVerticalDragCancel: () {
                    _headerDragging = false;
                    _animateExpand(_expand.value >= 0.5);
                  },
                  child: RepaintBoundary(
                    child: ProfileHeading(
                      user: widget.user,
                      strings: widget.strings,
                      scroll: widget.scroll,
                      expand: _expand,
                      onAvatarTap: _onAvatarTap,
                      enableHero: widget.enableHero,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: widget.toolbarBuilder != null
                    ? AnimatedBuilder(
                        animation: _expand,
                        builder: (context, _) {
                          final v = _expand.value;
                          final color = Color.lerp(
                            palette.bar.icon,
                            const Color(0xffffffff),
                            v,
                          )!;
                          return widget.toolbarBuilder!(context, color, v);
                        },
                      )
                    : widget.toolbar!,
              ),
            ],
          ),
        );
      },
    );
  }
}

class ProfileHeadingSpace extends SizedBox {
  const ProfileHeadingSpace({super.key})
    : super(height: Tg.barHeight + ProfileHeading.expandedHeight);
}

/// 内容较少时也保留头像完全收拢所需的滚动距离。
class ProfileHeadingFooter extends StatelessWidget {
  const ProfileHeadingFooter({this.minimum = 0, super.key});
  final double minimum;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (_, constraints) => SliverToBoxAdapter(
      child: SizedBox(
        height: math.max(
          minimum,
          constraints.viewportMainAxisExtent +
              ProfileHeading.expandedHeight -
              constraints.precedingScrollExtent,
        ),
      ),
    ),
  );
}
