import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../l10n/strings.dart';
import '../../ui/theme/theme.dart';
import 'step_header.dart';

/// 沿用原版短信页的插画、标题和号码提示。
class AuthSmsHeader extends StatelessWidget {
  const AuthSmsHeader({required this.strings, required this.phone, super.key});

  final Strings strings;
  final String phone;

  @override
  Widget build(BuildContext context) {
    final [before, after] = strings('smsDestination').split('{phone}');
    final palette = TgTheme.of(context);
    return AuthStepHeader(
      illustration: AuthStepIllustration(
        'sms_incoming_info',
        64,
        delegates: LottieDelegates(
          values: [
            ValueDelegate.color(const [
              'Bubble',
              '**',
            ], value: palette.floating.fill),
            ValueDelegate.color(const [
              'Phone',
              '**',
            ], value: palette.primaryText),
          ],
        ),
      ),
      title: strings('checkSms'),
      titleGap: 18,
      descriptionGap: 17,
      description: TextSpan(
        children: [
          TextSpan(text: before),
          TextSpan(
            text: phone.replaceAll(' ', '\u00a0'),
            style: Tg.text(
              14,
              color: palette.stepDescription,
              weight: FontWeight.w500,
            ),
          ),
          TextSpan(text: after),
        ],
      ),
    );
  }
}
