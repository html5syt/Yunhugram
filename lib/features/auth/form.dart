import 'package:flutter/widgets.dart';
import '../../l10n/strings.dart';
import '../../ui/outline_field.dart';
import 'controller.dart';

/// 输入内容随表单释放。控制器只在提交时读取密码。
class AuthFormData {
  final mobile = TextEditingController(),
      email = TextEditingController(),
      password = TextEditingController();
  final sms = TextEditingController(),
      name = TextEditingController(),
      invite = TextEditingController();
  Map<String, String> values() => {
    'mobile': mobile.text.trim(),
    'email': email.text.trim(),
    'password': password.text,
    'captcha': sms.text.trim(),
    'nickname': name.text.trim(),
    'inviteCode': invite.text.trim(),
  };
  void dispose() {
    for (final c in [mobile, email, password, sms, name, invite]) {
      c.dispose();
    }
  }
}

/// 发出短信后才显示注册资料。不限制验证码位数。
class AuthFields extends StatelessWidget {
  const AuthFields({
    required this.form,
    required this.auth,
    required this.strings,
    required this.codeStage,
    required this.onNext,
    super.key,
  });
  final AuthFormData form;
  final AuthController auth;
  final Strings strings;
  final bool codeStage;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final enabled = !auth.busy && !auth.sending;
    return Column(
      spacing: 14,
      children: [
        if (auth.mode == LoginMode.email) ...[
          TgOutlineField(
            controller: form.email,
            label: s('email'),
            enabled: enabled,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
          ),
          TgOutlineField(
            controller: form.password,
            label: s('password'),
            enabled: enabled,
            password: true,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => onNext(),
          ),
        ] else if (!codeStage)
          TgOutlineField(
            controller: form.mobile,
            label: s('phone'),
            enabled: enabled,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber],
            onSubmitted: (_) => onNext(),
          )
        else ...[
          TgOutlineField(
            controller: form.sms,
            label: s('code'),
            enabled: enabled,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            onSubmitted: auth.registering ? null : (_) => onNext(),
          ),
          if (auth.registering) ...[
            TgOutlineField(
              controller: form.name,
              label: s('nickname'),
              enabled: enabled,
            ),
            TgOutlineField(
              controller: form.invite,
              label: s('inviteCode'),
              enabled: enabled,
              onSubmitted: (_) => onNext(),
            ),
          ],
        ],
      ],
    );
  }
}
