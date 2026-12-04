import 'package:flutter/widgets.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/outline_field.dart';
import 'step_transition.dart';

/// 输入内容由表单持有，退出登录页时释放。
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
    required this.enabled,
    required this.acceptsAutofill,
    required this.strings,
    required this.step,
    required this.onNext,
    super.key,
  });
  final AuthFormData form;
  final bool enabled, acceptsAutofill;
  final Strings strings;
  final AuthStep step;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    void submit(String _) => onNext();
    return Column(
      spacing: 14,
      children: [
        if (step == AuthStep.email) ...[
          TgOutlineField(
            controller: form.email,
            label: s('email'),
            enabled: enabled,
            keyboardType: TextInputType.emailAddress,
            autofillHints: acceptsAutofill
                ? const [AutofillHints.username]
                : null,
          ),
          TgOutlineField(
            controller: form.password,
            label: s('password'),
            enabled: enabled,
            password: true,
            autofillHints: acceptsAutofill
                ? const [AutofillHints.password]
                : null,
            onSubmitted: enabled ? submit : null,
          ),
        ] else if (!step.code)
          TgOutlineField(
            controller: form.mobile,
            label: s('phone'),
            enabled: enabled,
            keyboardType: TextInputType.phone,
            autofillHints: acceptsAutofill
                ? const [AutofillHints.telephoneNumber]
                : null,
            onSubmitted: enabled ? submit : null,
          )
        else ...[
          TgOutlineField(
            controller: form.sms,
            label: s('code'),
            enabled: enabled,
            keyboardType: TextInputType.number,
            autofillHints: acceptsAutofill
                ? const [AutofillHints.oneTimeCode]
                : null,
            onSubmitted: enabled && !step.registering ? submit : null,
          ),
          if (step.registering) ...[
            TgOutlineField(
              controller: form.name,
              label: s('nickname'),
              enabled: enabled,
            ),
            TgOutlineField(
              controller: form.invite,
              label: s('inviteCode'),
              enabled: enabled,
              onSubmitted: enabled ? submit : null,
            ),
          ],
        ],
      ],
    );
  }
}
