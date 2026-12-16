import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';

/// 分类切换时播放 Telegram 对应的原版图标动画，静止态统一停在末帧以保持横竖屏图标对齐。
class ChatEmojiTabs extends StatelessWidget {
  const ChatEmojiTabs({
    required this.labels,
    required this.selected,
    required this.dark,
    required this.onTap,
    super.key,
  });

  final List<String> labels;
  final int selected;
  final bool dark;
  final ValueChanged<int> onTap;
  static const _icons = [
    'recent',
    'smiles',
    'cat',
    'food',
    'activities',
    'travel',
    'objects',
    'other',
    'flags',
  ];

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 36,
    child: ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      itemCount: _icons.length,
      itemBuilder: (context, index) {
        final active = selected == index;
        final name = 'msg_emoji_${_icons[index]}';
        final color = active
            ? dark
                  ? const Color(0xff64b5ef)
                  : const Color(0xff5e6976)
            : dark
            ? const Color(0xff6e6e6f)
            : const Color(0xff9da4ab);
        return Semantics(
          selected: active,
          child: SizedBox(
            width: 34,
            height: 36,
            child: TgButton(
              label: labels[index],
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
              onPressed: () => onTap(index),
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : Tg.duration,
                decoration: ShapeDecoration(
                  color: active
                      ? (dark
                            ? const Color(0x0acdeaff)
                            : const Color(0xffe2e5e7))
                      : const Color(0x00000000),
                  shape: const StadiumBorder(),
                ),
                alignment: Alignment.center,
                child: index == 0
                    ? TgIcon(name, color: color, size: 19)
                    : _EmojiLottieTabIcon(
                        asset: 'assets/telegram/$name.json',
                        color: color,
                        active: active,
                      ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _EmojiLottieTabIcon extends StatefulWidget {
  const _EmojiLottieTabIcon({
    required this.asset,
    required this.color,
    required this.active,
  });

  final String asset;
  final Color color;
  final bool active;

  @override
  State<_EmojiLottieTabIcon> createState() => _EmojiLottieTabIconState();
}

class _EmojiLottieTabIconState extends State<_EmojiLottieTabIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1.0,
  );
  bool _loaded = false;

  @override
  void didUpdateWidget(_EmojiLottieTabIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active && _loaded) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    } else if (!widget.active && _controller.isAnimating) {
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColorFiltered(
    colorFilter: ColorFilter.mode(widget.color, BlendMode.srcIn),
    child: Lottie.asset(
      widget.asset,
      controller: _controller,
      repeat: false,
      width: 24,
      height: 24,
      fit: BoxFit.contain,
      onLoaded: (composition) {
        _controller.duration = composition.duration;
        _loaded = true;
        _controller.value = 1.0;
      },
    ),
  );
}
