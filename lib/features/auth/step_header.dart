import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../ui/theme.dart';

/// 登录步骤共用的插画、标题和说明。标题可独立调整上下间距。
class AuthStepHeader extends StatelessWidget {
  const AuthStepHeader({
    required this.title,
    required this.description,
    this.illustration,
    this.titleGap = 0,
    this.descriptionGap = 8,
    this.textInset = 0,
    super.key,
  });

  static const noticeColor = Color(0xff757575);

  final String title;
  final InlineSpan description;
  final Widget? illustration;
  final double titleGap, descriptionGap, textInset;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ?illustration,
      Padding(
        padding: EdgeInsets.fromLTRB(textInset, titleGap, textInset, 0),
        child: Column(
          spacing: descriptionGap,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: Tg.text(18, weight: FontWeight.w500),
            ),
            Text.rich(
              description,
              textAlign: TextAlign.center,
              style: Tg.text(14, color: noticeColor),
            ),
          ],
        ),
      ),
    ],
  );
}

/// 直接绘制原版动画文件。装饰插画不朗读，也不循环播放。
class AuthStepIllustration extends StatelessWidget {
  const AuthStepIllustration(this.asset, this.size, {super.key});

  final String asset;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Lottie.asset(
      'assets/telegram/$asset.json',
      width: size,
      height: size,
      repeat: false,
      animate: !MediaQuery.disableAnimationsOf(context),
    ),
  );
}
