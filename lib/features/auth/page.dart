import 'package:flutter/widgets.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/bar.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/controls/floating_button.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import 'captcha_panel.dart';
import 'controller.dart';
import 'form.dart';
import 'form_viewport.dart';
import 'sms_header.dart';
import 'step_header.dart';
import 'step_transition.dart';

/// 用于登录和手机号注册。宽屏限制表单宽度，键盘出现时表单仍可滚动。
class AuthPage extends StatefulWidget {
  const AuthPage({
    required this.client,
    required this.strings,
    required this.onAuthenticated,
    required this.onLanguage,
    this.canCancel = false,
    super.key,
  });
  final CoreClient client;
  final Strings strings;
  final Future<void> Function(Map<String, dynamic>) onAuthenticated;
  final VoidCallback onLanguage;
  final bool canCancel;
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
    final showIllustration = showAuthEntryIllustration(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ListenableBuilder(
          listenable: _auth,
          builder: (context, _) {
            final step = _buildStep(showIllustration, TgTheme.of(context));
            if (!widget.canCancel) return step;
            final canPop = !_auth.busy && !_auth.sending;
            return PopScope(
              canPop: canPop,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  step,
                  if (canPop)
                    PositionedDirectional(
                      start: 0,
                      top: 0,
                      child: TgBarButton(
                        'ic_ab_back',
                        width: 56,
                        label: widget.strings('back'),
                        onTap: () {
                          if (!_auth.busy && !_auth.sending) {
                            Navigator.maybePop(context);
                          }
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  AuthStep get _step {
    if (_auth.mode == LoginMode.email) return AuthStep.email;
    if (_auth.registering) {
      return _codeStage ? AuthStep.registerCode : AuthStep.registerPhone;
    }
    return _codeStage ? AuthStep.phoneCode : AuthStep.phone;
  }

  Widget _buildStep(bool showIllustration, TgPalette palette) {
    final s = widget.strings;
    final step = _step;
    final busy = _auth.busy || _auth.sending;
    final action = step.phoneEntry
        ? 'sendCode'
        : (step.registering ? 'createAccount' : 'login');
    return AuthStepTransition(
      step: step,
      form: (page, interactive) => _buildForm(
        page,
        palette: palette,
        showIllustration: !page.code && showIllustration,
        interactive: interactive,
        busy: busy,
      ),
      language: TgTextButton(
        s.locale.languageCode == 'zh' ? 'English' : '中文',
        onPressed: widget.onLanguage,
      ),
      action: (interactive) => TgFloatingButton(
        key: const ValueKey('auth_next'),
        glyph: paintTgLoginArrow,
        diameter: AuthStepTransition.actionExtent,
        label: s(action),
        loading: busy,
        onPressed: interactive ? _next : null,
      ),
    );
  }

  Widget _buildForm(
    AuthStep step, {
    required TgPalette palette,
    required bool showIllustration,
    required bool interactive,
    required bool busy,
  }) => AuthFormViewport(
    centered: step.phoneEntry && !tgIsDesktopLayout(context),
    topMargin: step.code ? 56 : (showIllustration ? 30 : 46),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(step, showIllustration: showIllustration),
        SizedBox(height: step.code ? 32 : 24),
        AuthFields(
          form: _form,
          enabled: interactive && !busy,
          acceptsAutofill: interactive,
          strings: widget.strings,
          step: step,
          onNext: _next,
        ),
        if (_auth.error case final error? when step == _step)
          _message(error, palette.errorText),
        if (_auth.info case final info? when step == _step)
          _message(info, palette.accentText),
        ..._buildLinks(step, disabled: busy || !interactive),
      ],
    ),
  );

  Widget _message(String text, Color color) => Semantics(
    liveRegion: true,
    child: Text(text, style: Tg.text(14, color: color)),
  );

  Widget _buildHeader(AuthStep step, {required bool showIllustration}) {
    final s = widget.strings;
    if (step.code) {
      return AuthSmsHeader(strings: s, phone: _form.mobile.text.trim());
    }
    return AuthStepHeader(
      illustration: showIllustration
          ? AuthStepIllustration(
              step.phoneEntry ? 'phone_flash_call' : 'tsv_setup_mail',
              120,
            )
          : null,
      title: s(
        step.registering
            ? 'register'
            : (step.phoneEntry ? 'phoneLogin' : 'emailLogin'),
      ),
      titleGap: showIllustration ? 16 : 0,
      textInset: 16,
      description: TextSpan(
        text: s(step.phoneEntry ? 'phoneIntro' : 'emailIntro'),
      ),
    );
  }

  List<Widget> _buildLinks(AuthStep step, {required bool disabled}) {
    final s = widget.strings;
    if (step.code) {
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
                  FocusScope.of(context).unfocus();
                  _form.sms.clear();
                  setState(() => _codeStage = false);
                },
        ),
      ];
    }
    return [
      if (!step.registering)
        TgTextButton(
          s(step.phoneEntry ? 'useEmail' : 'usePhone'),
          onPressed: disabled
              ? null
              : () {
                  FocusScope.of(context).unfocus();
                  _form.password.clear();
                  _auth.changeMode(
                    step.phoneEntry ? LoginMode.email : LoginMode.phone,
                  );
                },
        ),
      TgTextButton(
        s(step.registering ? 'backToLogin' : 'register'),
        onPressed: disabled
            ? null
            : () {
                FocusScope.of(context).unfocus();
                _form.password.clear();
                _auth.toggleRegistration();
              },
      ),
    ];
  }
}
