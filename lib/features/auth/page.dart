import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/floating_button.dart';
import '../../ui/theme.dart';
import 'captcha_panel.dart';
import 'controller.dart';
import 'form.dart';

/// 用于登录和手机号注册。宽屏限制表单宽度，键盘出现时表单仍可滚动。
class AuthPage extends StatefulWidget {
  const AuthPage({
    required this.client,
    required this.strings,
    required this.onAuthenticated,
    required this.onLanguage,
    super.key,
  });
  final CoreClient client;
  final Strings strings;
  final Future<void> Function(Map<String, dynamic>) onAuthenticated;
  final VoidCallback onLanguage;
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  late final _auth = AuthController(widget.client, widget.onAuthenticated);
  final _form = AuthFormData();
  bool _codeStage = false;
  @override
  void dispose() {
    _auth.dispose();
    _form.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final number = _form.mobile.text.trim();
    if (!_codeStage && _auth.codePhone == number && _auth.cooldown > 0) {
      setState(() => _codeStage = true);
      return;
    }
    final sent = await _auth.sendCode(
      number,
      widget.strings,
      () => showTgPanel<Map<String, dynamic>>(
        context,
        (_) => CaptchaPanel(client: widget.client, strings: widget.strings),
        label: widget.strings('verify'),
      ),
    );
    if (!mounted || !sent) return;
    _form.sms.clear();
    setState(() => _codeStage = true);
  }

  Future<void> _next() async {
    FocusScope.of(context).unfocus();
    if (_auth.mode == LoginMode.phone && !_codeStage) {
      await _send();
    } else {
      final wasRegistering = _auth.registering;
      await _auth.submit(_form.values(), widget.strings);
      if (mounted && wasRegistering && !_auth.registering) {
        _form.sms.clear();
        setState(() => _codeStage = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListenableBuilder(
        listenable: _auth,
        builder: (context, _) {
          final s = widget.strings;
          final phone = _auth.mode == LoginMode.phone;
          final disabled = _auth.busy || _auth.sending;
          final action = !phone || _codeStage
              ? (_auth.registering ? 'createAccount' : 'login')
              : 'sendCode';
          return Column(
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TgTextButton(
                  s.locale.languageCode == 'zh' ? 'English' : '中文',
                  onPressed: widget.onLanguage,
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(34, 30, 34, 88),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: AutofillGroup(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (_codeStage)
                                    Center(
                                      child: ExcludeSemantics(
                                        child: Lottie.asset(
                                          'assets/telegram/sms_incoming_info.json',
                                          width: 100,
                                          height: 100,
                                          repeat: false,
                                          animate:
                                              !MediaQuery.disableAnimationsOf(
                                                context,
                                              ),
                                        ),
                                      ),
                                    ),
                                  Text(
                                    s(
                                      _codeStage
                                          ? 'checkSms'
                                          : _auth.registering
                                          ? 'register'
                                          : phone
                                          ? 'phoneLogin'
                                          : 'emailLogin',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: Tg.text(18, weight: FontWeight.w500),
                                  ),
                                  if (phone)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(
                                        _codeStage
                                            ? _form.mobile.text.trim()
                                            : s('phoneIntro'),
                                        textAlign: TextAlign.center,
                                        style: Tg.text(14, color: Tg.muted),
                                      ),
                                    ),
                                  const SizedBox(height: 24),
                                  AuthFields(
                                    form: _form,
                                    auth: _auth,
                                    strings: s,
                                    codeStage: _codeStage,
                                    onNext: _next,
                                  ),
                                  if (_auth.error case final error?)
                                    Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        error,
                                        style: Tg.text(14, color: Tg.danger),
                                      ),
                                    ),
                                  if (_auth.info case final info?)
                                    Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        info,
                                        style: Tg.text(14, color: Tg.blueText),
                                      ),
                                    ),
                                  if (_codeStage) ...[
                                    TgTextButton(
                                      _auth.cooldown > 0
                                          ? '${_auth.cooldown} ${s('seconds')}'
                                          : s('sendCode'),
                                      onPressed: disabled || _auth.cooldown > 0
                                          ? null
                                          : _send,
                                    ),
                                    TgTextButton(
                                      s('editPhone'),
                                      onPressed: disabled
                                          ? null
                                          : () {
                                              _form.sms.clear();
                                              setState(
                                                () => _codeStage = false,
                                              );
                                            },
                                    ),
                                  ] else if (!_auth.registering)
                                    TgTextButton(
                                      s(phone ? 'useEmail' : 'usePhone'),
                                      onPressed: disabled
                                          ? null
                                          : () {
                                              _form.password.clear();
                                              _auth.changeMode(
                                                phone
                                                    ? LoginMode.email
                                                    : LoginMode.phone,
                                              );
                                            },
                                    ),
                                  if (!_codeStage)
                                    TgTextButton(
                                      s(
                                        _auth.registering
                                            ? 'backToLogin'
                                            : 'register',
                                      ),
                                      onPressed: disabled
                                          ? null
                                          : _auth.toggleRegistration,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      end: 16,
                      bottom: 16,
                      child: TgFloatingButton(
                        key: const ValueKey('auth_next'),
                        icon: 'msg_arrow_forward',
                        label: s(action),
                        loading: disabled,
                        onPressed: _next,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
