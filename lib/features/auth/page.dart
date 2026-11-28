import 'package:flutter/widgets.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/floating_button.dart';
import '../../ui/theme.dart';
import 'captcha_panel.dart';
import 'controller.dart';
import 'form.dart';
import 'form_viewport.dart';
import 'sms_header.dart';
import 'step_header.dart';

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
  Widget build(BuildContext context) {
    final allowMailIllustration = showAuthEmailIllustration(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ListenableBuilder(
          listenable: _auth,
          builder: (context, _) =>
              _buildStep(allowMailIllustration, TgTheme.of(context)),
        ),
      ),
    );
  }

  Widget _buildStep(bool allowMailIllustration, TgPalette palette) {
    final s = widget.strings;
    final phone = _auth.mode == LoginMode.phone;
    final disabled = _auth.busy || _auth.sending;
    final centered = phone && !_codeStage;
    final action = centered
        ? 'sendCode'
        : (_auth.registering ? 'createAccount' : 'login');
    final showMail = !phone && allowMailIllustration;
    return Stack(
      children: [
        Positioned.fill(
          child: AutofillGroup(
            child: AuthFormViewport(
              key: ValueKey((_auth.mode, _codeStage, _auth.registering)),
              centered: centered,
              topMargin: _codeStage ? 56 : (showMail ? 30 : 46),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(phone: phone, showMail: showMail),
                  SizedBox(height: _codeStage ? 32 : 24),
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
                        style: Tg.text(14, color: palette.errorText),
                      ),
                    ),
                  if (_auth.info case final info?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        info,
                        style: Tg.text(14, color: palette.accentText),
                      ),
                    ),
                  ..._buildLinks(phone: phone, disabled: disabled),
                ],
              ),
            ),
          ),
        ),
        PositionedDirectional(
          top: 0,
          end: 0,
          child: TgTextButton(
            s.locale.languageCode == 'zh' ? 'English' : '中文',
            onPressed: widget.onLanguage,
          ),
        ),
        PositionedDirectional(
          end: TgFloatingButton.endMargin,
          bottom: TgFloatingButton.bottomMargin,
          child: TgFloatingButton(
            key: const ValueKey('auth_next'),
            glyph: paintTgLoginArrow,
            diameter: 56,
            label: s(action),
            loading: disabled,
            onPressed: _next,
          ),
        ),
      ],
    );
  }

  Widget _buildHeader({required bool phone, required bool showMail}) {
    final s = widget.strings;
    if (_codeStage) {
      return AuthSmsHeader(strings: s, phone: _form.mobile.text.trim());
    }
    return AuthStepHeader(
      illustration: showMail
          ? const AuthStepIllustration('tsv_setup_mail', 120)
          : null,
      title: s(
        _auth.registering ? 'register' : (phone ? 'phoneLogin' : 'emailLogin'),
      ),
      titleGap: showMail ? 16 : 0,
      textInset: 16,
      description: TextSpan(text: s(phone ? 'phoneIntro' : 'emailIntro')),
    );
  }

  List<Widget> _buildLinks({required bool phone, required bool disabled}) {
    final s = widget.strings;
    if (_codeStage) {
      return [
        TgTextButton(
          _auth.cooldown > 0
              ? '${_auth.cooldown} ${s('seconds')}'
              : s('sendCode'),
          onPressed: disabled || _auth.cooldown > 0 ? null : _send,
        ),
        TgTextButton(
          s('editPhone'),
          onPressed: disabled
              ? null
              : () {
                  _form.sms.clear();
                  setState(() => _codeStage = false);
                },
        ),
      ];
    }
    return [
      if (!_auth.registering)
        TgTextButton(
          s(phone ? 'useEmail' : 'usePhone'),
          onPressed: disabled
              ? null
              : () {
                  _form.password.clear();
                  _auth.changeMode(phone ? LoginMode.email : LoginMode.phone);
                },
        ),
      TgTextButton(
        s(_auth.registering ? 'backToLogin' : 'register'),
        onPressed: disabled ? null : _auth.toggleRegistration,
      ),
    ];
  }
}
