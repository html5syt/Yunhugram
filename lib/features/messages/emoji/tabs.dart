import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';

/// 分类切换时播放 Telegram 对应的原版图标动画。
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
            child: TgButton(
              label: labels[index],
              padding: const EdgeInsets.all(3),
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
                    ? TgIcon(name, color: color, size: 18)
                    : ColorFiltered(
                        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
                        child: Lottie.asset(
                          'assets/telegram/$name.json',
                          key: ValueKey(active),
                          animate:
                              active &&
                              !MediaQuery.disableAnimationsOf(context),
                          repeat: false,
                          width: 30,
                          height: 30,
                          fit: BoxFit.contain,
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
