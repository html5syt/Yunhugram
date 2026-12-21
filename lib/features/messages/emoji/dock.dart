import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../../ui/button.dart';
import '../../../ui/platform.dart';

/// 输入栏表情和键盘按钮使用 Telegram 原版的两段过渡动画。
class ChatEmojiToggle extends StatefulWidget {
  const ChatEmojiToggle({
    required this.open,
    required this.color,
    required this.label,
    required this.onTap,
    super.key,
  });

  final bool open;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  State<ChatEmojiToggle> createState() => _ChatEmojiToggleState();
}

class _ChatEmojiToggleState extends State<ChatEmojiToggle>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(vsync: this);
  late bool _target = !widget.open;
  bool _play = false;

  @override
  void didUpdateWidget(covariant ChatEmojiToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open != widget.open) {
      _target = widget.open;
      _play = true;
      _animation.stop();
      _animation.value = 0;
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asset = _target ? 'smile_to_keyboard' : 'keyboard_to_smile';
    final desktop = tgIsDesktopLayout(context);
    return SizedBox(
      width: desktop ? 40 : 42,
      height: desktop ? 46 : 44,
      child: TgButton(
        label: widget.label,
        padding: EdgeInsets.zero,
        onPressed: widget.onTap,
        child: ColorFiltered(
          colorFilter: ColorFilter.mode(widget.color, BlendMode.srcIn),
          child: Center(
            child: Lottie.asset(
              'assets/telegram/$asset.json',
              key: ValueKey(asset),
              controller: _animation,
              onLoaded: (composition) {
                _animation.duration = composition.duration;
                if (_play) {
                  _play = false;
                  if (MediaQuery.disableAnimationsOf(context)) {
                    _animation.value = 1;
                  } else {
                    _animation.forward(from: 0);
                  }
                }
              },
              width: desktop ? 28 : 32,
              height: desktop ? 28 : 32,
            ),
          ),
        ),
      ),
    );
  }
}

/// 将表情面板与输入法的占位合并，避免切换时重复抬高聊天内容。
class ChatEmojiDock extends StatelessWidget {
  const ChatEmojiDock({
    required this.open,
    required this.height,
    required this.maxHeight,
    required this.searching,
    required this.panel,
    required this.child,
    required this.onClose,
    super.key,
  });

  final bool open, searching;
  final double height, maxHeight;
  final Widget panel, child;
  final VoidCallback onClose;

  static const _duration = Duration(milliseconds: 250);
  static const _curve = Cubic(.2, 0, 0, 1);

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope<Object?>(
      canPop: !open,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && open) onClose();
      },
      child: CallbackShortcuts(
        bindings: {
          if (open) const SingleActivator(LogicalKeyboardKey.escape): onClose,
        },
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: searching ? 1 : 0),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : _duration,
            curve: _curve,
            child: child,
            builder: (context, expansion, history) =>
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: open ? 1 : 0),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : _duration,
                  curve: _curve,
                  builder: (context, progress, _) {
                    final topPad = MediaQuery.paddingOf(context).top;
                    // 搜索展开时保留系统键盘高度，同时确保顶部留出标题栏与输入区空间，避免表情面板被顶出屏幕或被输入法遮挡。
                    final keyboard = inset * expansion;
                    final minChatRoom = topPad + (searching ? 120.0 : 96.0);
                    final available = (maxHeight - keyboard - minChatRoom)
                        .clamp(0.0, maxHeight);
                    final targetHeight = searching
                        ? (height + 96 * expansion)
                        : height;
                    final panelHeight = targetHeight.clamp(0.0, available);
                    final occupied = panelHeight * progress;
                    final bottomSpace =
                        keyboard +
                        (inset - keyboard - occupied).clamp(0.0, inset);
                    return Column(
                      children: [
                        Expanded(
                          child: MediaQuery.removeViewInsets(
                            context: context,
                            removeBottom: true,
                            child: history!,
                          ),
                        ),
                        if (occupied > 0)
                          ClipRect(
                            child: Align(
                              alignment: Alignment.topCenter,
                              heightFactor: progress,
                              child: SizedBox(
                                height: panelHeight,
                                child: MediaQuery.removePadding(
                                  context: context,
                                  removeBottom: bottomSpace > 0,
                                  child: IgnorePointer(
                                    ignoring: !open,
                                    child: panel,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        SizedBox(height: bottomSpace),
                      ],
                    );
                  },
                ),
          ),
        ),
      ),
    );
  }
}
