import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../ui/avatar.dart';
import '../../ui/theme.dart';
import '../../l10n/strings.dart';

/// Telegram 主页资料头的居中头像、昵称和次要说明。
class ProfileHeading extends StatelessWidget {
  const ProfileHeading({required this.user, required this.strings, super.key});
  final Map<String, dynamic> user;
  final Strings strings;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final name = user['name'] as String;
    final id = user['id'] as String;
    return ColoredBox(
      color: palette.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(23, 4, 23, 18),
        child: Column(
          children: [
            TgAvatar(
              id: id,
              name: name,
              url: user['avatarUrl'] as String,
              size: 138,
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    name,
                    key: const ValueKey('profile_name'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Tg.text(
                      20,
                      color: palette.primaryText,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
                if (user['isVip'] == true)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 5),
                    child: Semantics(
                      label: strings('membership'),
                      child: TgIcon(
                        'msg_premium_prolfilestar',
                        size: 20,
                        color: palette.accentText,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${strings('accountId')} $id',
              style: Tg.text(14, color: palette.secondaryText),
            ),
          ],
        ),
      ),
    );
  }
}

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
