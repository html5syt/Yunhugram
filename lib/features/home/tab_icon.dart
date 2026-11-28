import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';
import '../../ui/theme.dart';

/// Android GlassTabView 中的原始矢量动画；未选中使用首帧。
class HomeTabIcon extends StatefulWidget {
  const HomeTabIcon({
    required this.index,
    required this.selected,
    required this.animate,
    super.key,
  });
  final int index;
  final bool selected, animate;
  @override
  State<HomeTabIcon> createState() => _HomeTabIconState();
}

class _HomeTabIconState extends State<HomeTabIcon>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void initState() {
    super.initState();
    if (widget.index <= 1) {
      _controller = AnimationController(
        vsync: this,
        value: widget.selected ? 1 : 0,
      );
    }
  }

  @override
  void didUpdateWidget(covariant HomeTabIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index > 1 ||
        (oldWidget.selected == widget.selected &&
            oldWidget.animate == widget.animate)) {
      return;
    }
    final animation = _controller!;
    if (!widget.animate || animation.duration == null) {
      animation.value = widget.selected ? 1 : 0;
    } else if (widget.selected) {
      animation.forward(from: 0);
    } else {
      animation.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.selected ? const Color(0xff1a91e6) : Tg.foreground;
    return switch (widget.index) {
      0 || 1 => ColorFiltered(
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        child: Lottie.asset(
          'assets/telegram/tab_${widget.index == 0 ? 'chats' : 'contacts'}.json',
          controller: _controller,
          onLoaded: (composition) =>
              _controller?.duration = composition.duration,
          width: 24,
          height: 24,
        ),
      ),
      2 => TgIcon('msg_groups', color: color),
      _ => TgIcon('msg_search', color: color),
    };
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
}
