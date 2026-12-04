import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';
import 'package:vector_graphics/vector_graphics.dart';

import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';

/// 平时显示 Telegram 的资料相机图标，选图时播放相机动画。
class ProfilePhotoIcon extends StatefulWidget {
  const ProfilePhotoIcon({
    required this.play,
    required this.uploading,
    super.key,
  });
  final int play;
  final bool uploading;

  @override
  State<ProfilePhotoIcon> createState() => _ProfilePhotoIconState();
}

class _ProfilePhotoIconState extends State<ProfilePhotoIcon>
    with SingleTickerProviderStateMixin {
  int _finished = 0;
  AnimationController? _animation;

  @override
  void didUpdateWidget(covariant ProfilePhotoIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.uploading && !oldWidget.uploading) {
      _finished = widget.play;
      _animation?.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = TgTheme.of(context).accentText;
    if (widget.uploading) return const TgProgress(size: 24);
    if (widget.play == _finished || MediaQuery.disableAnimationsOf(context)) {
      return VectorGraphic(
        loader: const AssetBytesLoader(
          'assets/telegram/outline_profile_photo.vec',
        ),
        width: 24,
        height: 24,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      );
    }
    final play = widget.play;
    final animation = _animation ??= AnimationController(vsync: this);
    return ColorFiltered(
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      child: Lottie.asset(
        'assets/telegram/camera_outline.json',
        key: ValueKey(play),
        width: 24,
        height: 24,
        controller: animation,
        repeat: false,
        onLoaded: (composition) {
          if (!mounted || play != widget.play || widget.uploading) return;
          animation.duration = composition.duration;
          animation.forward(from: 0).then((_) {
            if (mounted && play == widget.play && !widget.uploading) {
              setState(() => _finished = play);
            }
          });
        },
      ),
    );
  }

  @override
  void dispose() {
    _animation?.dispose();
    super.dispose();
  }
}
