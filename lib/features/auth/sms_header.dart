import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';

/// 沿用原版短信页的插画、标题和号码提示。插画不参与朗读。
class AuthSmsHeader extends StatelessWidget {
  const AuthSmsHeader({required this.strings, required this.phone, super.key});

  final Strings strings;
  final String phone;

  @override
  Widget build(BuildContext context) {
    final [before, after] = strings('smsDestination').split('{phone}');
    const noticeColor = Color(0xff757575);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Lottie.asset(
            'assets/telegram/sms_incoming_info.json',
            width: 64,
            height: 64,
            repeat: false,
            animate: !MediaQuery.disableAnimationsOf(context),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          strings('checkSms'),
          textAlign: TextAlign.center,
          style: Tg.text(18, weight: FontWeight.w500),
        ),
        const SizedBox(height: 17),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: before),
              TextSpan(
                text: phone.replaceAll(' ', '\u00a0'),
                style: Tg.text(14, color: noticeColor, weight: FontWeight.w500),
              ),
              TextSpan(text: after),
            ],
          ),
          textAlign: TextAlign.center,
          style: Tg.text(14, color: noticeColor),
        ),
      ],
    );
  }
}
