import 'package:flutter/widgets.dart';

/// 以淡入和缩放切换搜索，原列表仍保留滚动位置。
class HomeSearchMotion extends StatelessWidget {
  const HomeSearchMotion({
    required this.active,
    required this.contacts,
    required this.browse,
    required this.results,
    super.key,
  });

  static const _easeOut = Cubic(0, 0, .58, 1);
  static const _easeOutQuint = Cubic(.23, 1, .32, 1);

  final bool active, contacts;
  final Widget browse, results;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: active ? 1.0 : 0.0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Duration(milliseconds: contacts ? 380 : 200),
    curve: contacts
        ? _easeOutQuint
        : active
        ? _easeOut
        : const Interval(.1, 1, curve: _easeOut),
    builder: (context, progress, _) => Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: progress == 1,
          child: Opacity(
            opacity: 1 - progress,
            child: Transform.scale(
              scale: contacts ? 1 : 1 - .05 * progress,
              child: _interactive(!active, browse),
            ),
          ),
        ),
        if (active || progress > 0)
          ClipRect(
            child: Opacity(
              opacity: progress,
              child: Transform.scale(
                scale: contacts ? 1 : 1 + .05 * (1 - progress),
                child: _interactive(active, results),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _interactive(bool enabled, Widget child) => IgnorePointer(
    ignoring: !enabled,
    child: ExcludeSemantics(
      excluding: !enabled,
      child: ExcludeFocus(
        excluding: !enabled,
        child: TickerMode(enabled: enabled, child: child),
      ),
    ),
  );
}
