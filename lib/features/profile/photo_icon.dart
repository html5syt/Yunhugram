import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../ui/theme.dart';

/// 复用 Telegram 的相机图层动画，只在操作时播放，平时停在原版第 85 帧。
class ProfilePhotoIcon extends StatefulWidget {
  const ProfilePhotoIcon({required this.play, super.key});
  final int play;

  @override
  State<ProfilePhotoIcon> createState() => _ProfilePhotoIconState();
}

class _ProfilePhotoIconState extends State<ProfilePhotoIcon>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(vsync: this);
  double _rest = 1;

  @override
  void didUpdateWidget(covariant ProfilePhotoIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.play != widget.play &&
        _animation.duration != null &&
        !MediaQuery.disableAnimationsOf(context)) {
      _animation.value = 0;
      _animation.animateTo(_rest);
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ColorFiltered(
      colorFilter: ColorFilter.mode(
        TgTheme.of(context).accentText,
        BlendMode.srcIn,
      ),
      child: Lottie.asset(
        'assets/telegram/camera_outline.json',
        width: 30,
        height: 30,
        controller: _animation,
        repeat: false,
        onLoaded: (composition) {
          if (!mounted) return;
          _rest = (85 / composition.durationFrames).clamp(0.0, 1.0);
          _animation
            ..duration = composition.duration
            ..value = _rest;
        },
      ),
    ),
  );
}
