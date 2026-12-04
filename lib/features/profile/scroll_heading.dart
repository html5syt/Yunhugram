import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/theme/theme.dart';
import 'heading.dart';

/// 本人资料、群资料和私聊资料共用头像收拢的绘制层。
class ProfileScrollHeading extends StatelessWidget {
  const ProfileScrollHeading({
    required this.user,
    required this.strings,
    required this.scroll,
    required this.toolbar,
    required this.child,
    super.key,
  });

  final Map<String, dynamic> user;
  final Strings strings;
  final ScrollController scroll;
  final Widget toolbar, child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: child),
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: RepaintBoundary(
          child: ProfileHeading(user: user, strings: strings, scroll: scroll),
        ),
      ),
      Positioned(top: 0, left: 0, right: 0, child: toolbar),
    ],
  );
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
