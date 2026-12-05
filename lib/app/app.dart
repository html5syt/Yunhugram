import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../features/auth/page.dart';
import '../features/home/page.dart';
import '../l10n/strings.dart';
import '../ui/button.dart';
import '../ui/dialogs.dart';
import '../ui/progress.dart';
import '../ui/platform.dart';
import '../ui/theme/theme.dart';
import '../ui/theme/window_chrome.dart';
import 'controller.dart';

/// 应用顶层只在账号状态和语言切换时重建；列表更新独立处理。
class YunhugramApp extends StatelessWidget {
  const YunhugramApp({required this.controller, super.key});
  final AppController controller;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => WidgetsApp(
      key: ValueKey((controller, controller.generation)),
      color: Tg.blue,
      debugShowCheckedModeBanner: false,
      title: 'Yunhugram',
      locale: controller.locale,
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: const [GlobalWidgetsLocalizations.delegate],
      textStyle: Tg.text(16),
      builder: (context, navigator) {
        final brightness = switch (controller.theme) {
          AppTheme.system => MediaQuery.platformBrightnessOf(context),
          AppTheme.day => Brightness.light,
          AppTheme.night => Brightness.dark,
        };
        final palette = tgAccentPalette(
          brightness,
          controller.accent,
          style: controller.themeStyle,
          desktop: tgIsDesktopLayout(context),
        );
        syncDesktopWindowChrome(palette);
        return TgTheme(
          palette: palette,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: TgTheme.barsOn(palette.surface),
            child: navigator!,
          ),
        );
      },
      onGenerateRoute: (settings) => PageRouteBuilder<void>(
        settings: settings,
        pageBuilder: (context, animation, secondary) => ListenableBuilder(
          listenable: controller,
          builder: (context, _) => _Root(controller),
        ),
      ),
    ),
  );
}

class _Root extends StatelessWidget {
  const _Root(this.controller);
  final AppController controller;
  @override
  Widget build(BuildContext context) {
    final s = Strings(controller.locale);
    final palette = TgTheme.of(context);
    Widget content;
    switch (controller.phase) {
      case AppPhase.starting:
        content = Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const TgProgress(),
              const SizedBox(height: 16),
              Text(
                s('starting'),
                style: Tg.text(16, color: palette.primaryText),
              ),
            ],
          ),
        );
      case AppPhase.login:
        content = AuthPage(
          client: controller.client!,
          strings: s,
          onAuthenticated: controller.authenticated,
          onLanguage: controller.toggleLanguage,
        );
      case AppPhase.home:
        content = HomePage(app: controller, strings: s);
      case AppPhase.error:
        content = SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      controller.error ?? s('failed'),
                      style: Tg.text(16, color: palette.errorText),
                    ),
                    const SizedBox(height: 16),
                    TgTextButton(s('retry'), onPressed: controller.initialize),
                    if (controller.client != null)
                      TgTextButton(
                        s('logoutLocal'),
                        onPressed: () async {
                          if (await confirmTg(
                            context,
                            s,
                            s('logoutLocal'),
                            s('logoutLocalDetail'),
                            action: 'logoutLocal',
                          )) {
                            await controller.clearLocal();
                          }
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
    }
    return ColoredBox(
      color: palette.surface,
      child: Column(
        children: [
          ValueListenableBuilder<String?>(
            valueListenable: controller.warning,
            builder: (context, warning, _) {
              if (warning == null) return const SizedBox.shrink();
              return SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    children: [
                      Text('! ', style: Tg.text(16, color: palette.errorText)),
                      Expanded(
                        child: Text(
                          warning,
                          style: Tg.text(14, color: palette.errorText),
                        ),
                      ),
                      TgTextButton(
                        s('dismiss'),
                        textColor: palette.accentText,
                        onPressed: () => controller.warning.value = null,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          Expanded(child: content),
        ],
      ),
    );
  }
}
