import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/controls/outline_field.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import '../auth/captcha_panel.dart';
import '../auth/sms_header.dart';
import '../auth/step_header.dart';
import 'subpage.dart';

enum _PhoneStep { intro, number, code }

/// 绑定或更换号码，复用登录的人机验证和短信插画。
class ProfilePhonePage extends StatefulWidget {
  const ProfilePhonePage({
    required this.client,
    required this.strings,
    required this.phone,
    required this.onSaved,
    super.key,
  });

  final CoreClient client;
  final Strings strings;
  final String phone;
  final ValueChanged<Map<String, dynamic>> onSaved;

  @override
  State<ProfilePhonePage> createState() => _ProfilePhonePageState();
}

class _ProfilePhonePageState extends State<ProfilePhonePage> {
  final _number = TextEditingController(), _code = TextEditingController();
  var _step = _PhoneStep.intro;
  var _busy = false;
  String? _error, _sentTo;
  DateTime? _sentAt;
  Strings get _s => widget.strings;

  @override
  void dispose() {
    _number.dispose();
    _code.dispose();
    super.dispose();
  }

  void _go(_PhoneStep step) => setState(() {
    FocusScope.of(context).unfocus();
    _step = step;
    _error = null;
  });

  Future<void> _send() async {
    if (_busy) return;
    final number = _number.text.trim();
    if (!RegExp(r'^\+?[0-9]{7,15}$').hasMatch(number)) {
      setState(() => _error = _s('phoneInvalid'));
      return;
    }
    if (number == widget.phone) {
      setState(() => _error = _s('phoneUnchanged'));
      return;
    }
    if (_sentTo == number &&
        DateTime.now().difference(_sentAt!) < const Duration(seconds: 60)) {
      _go(_PhoneStep.code);
      return;
    }
    await _run(() async {
      final answer = await showTgPanel<Map<String, dynamic>>(
        context,
        (_) => CaptchaPanel(client: widget.client, strings: _s),
        label: _s('verify'),
      );
      if (answer == null || !mounted) return;
      await widget.client.request('sendCode', {'mobile': number, ...answer});
      if (!mounted) return;
      _sentAt = DateTime.now();
      _sentTo = number;
      _code.clear();
      _go(_PhoneStep.code);
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    final code = _code.text.trim();
    if (code.isEmpty) {
      setState(() => _error = _s('codeRequired'));
      return;
    }
    await _run(() async {
      final result = await widget.client.request('setProfilePhone', {
        'phone': _sentTo,
        'captcha': code,
      });
      if (!mounted) return;
      widget.onSaved(result['user'] as Map<String, dynamic>);
      Navigator.pop(context);
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ClientError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final hasPhone = widget.phone.isNotEmpty;
    final title = _s(hasPhone ? 'changeProfilePhone' : 'bindProfilePhone');
    final isCode = _step == _PhoneStep.code;
    final isIntro = _step == _PhoneStep.intro;
    final VoidCallback action = isIntro
        ? () => _go(_PhoneStep.number)
        : (isCode ? _save : _send);
    return PopScope(
      canPop: !_busy,
      child: ProfileSubpage(
        title: title,
        strings: _s,
        body: ColoredBox(
          color: palette.surface,
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 300),
            switchInCurve: Curves.easeInOutSine,
            switchOutCurve: Curves.easeInOutSine,
            child: Align(
              key: ValueKey(_step),
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                  children: [
                    if (isCode)
                      AuthSmsHeader(strings: _s, phone: _sentTo!)
                    else
                      AuthStepHeader(
                        illustration: AuthStepIllustration(
                          isIntro ? 'utyan_change_number' : 'phone_flash_call',
                          isIntro ? 200 : 120,
                        ),
                        title: isIntro ? title : _s('phone'),
                        titleGap: 16,
                        description: TextSpan(
                          text: isIntro && hasPhone
                              ? widget.phone
                              : _s('phoneIntro'),
                        ),
                      ),
                    const SizedBox(height: 24),
                    if (!isIntro)
                      TgOutlineField(
                        controller: isCode ? _code : _number,
                        label: _s(isCode ? 'code' : 'phone'),
                        keyboardType: isCode
                            ? TextInputType.number
                            : TextInputType.phone,
                        autofillHints: [
                          isCode
                              ? AutofillHints.oneTimeCode
                              : AutofillHints.telephoneNumber,
                        ],
                        enabled: !_busy,
                        onSubmitted: (_) => action(),
                      ),
                    if (_error case final error?)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          error,
                          style: Tg.text(15, color: palette.errorText),
                        ),
                      ),
                    const SizedBox(height: 16),
                    if (_busy)
                      const Center(child: TgProgress())
                    else
                      TgTextButton(
                        _s(
                          isIntro ? 'next' : (isCode ? 'confirm' : 'sendCode'),
                        ),
                        filled: true,
                        onPressed: action,
                      ),
                    if (isCode)
                      TgTextButton(
                        _s('editPhone'),
                        onPressed: _busy ? null : () => _go(_PhoneStep.number),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
