import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../features/auth/account_conflict_page.dart';
import '../features/auth/page.dart';
import '../features/home/models.dart';
import '../features/live/live_active_bars.dart';
import '../features/home/page.dart';
import '../features/messages/page.dart';
import '../l10n/strings.dart';
import '../ui/button.dart';
import '../ui/desktop/window_title_bar.dart';
import '../ui/dialogs.dart';
import '../ui/platform.dart';
import '../ui/progress.dart';
import '../ui/theme/preferences.dart';
import '../ui/theme/theme.dart';
import '../ui/theme/theme_reveal.dart';
import '../ui/theme/window_chrome.dart';
import 'controller.dart';

/// 应用顶层只在账号状态和语言切换时重建；列表更新独立处理。
class YunhugramApp extends StatelessWidget {
  const YunhugramApp({
    required this.controller,
    this.detachedPeer,
    super.key,
  });

  final AppController controller;
  final Peer? detachedPeer;

  @override
  Widget build(BuildContext context) {
    final windowTitle = detachedPeer?.title.isNotEmpty == true
        ? detachedPeer!.title
        : 'Yunhugram';
    if (detachedPeer != null && desktopWindowTitle.value != windowTitle) {
      setDesktopWindowTitle(windowTitle);
    }
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => WidgetsApp(
        key: ValueKey((controller, controller.generation)),
        color: Tg.blue,
        debugShowCheckedModeBanner: false,
        title: windowTitle,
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
          final body = defaultTargetPlatform == TargetPlatform.windows
              ? Column(
                  children: [
                    DesktopWindowTitleBar(title: windowTitle),
                    DesktopActiveCallBar(strings: Strings(controller.locale)),
                    Expanded(child: navigator!),
                  ],
                )
              : navigator!;
          final prefs = controller.preferences;
          final mq = MediaQuery.of(context);
          final content = TgPreferences(
            data: prefs,
            child: TgTheme(
              palette: palette,
              child: DefaultTextStyle(
                style: Tg.text(14, color: palette.primaryText),
                child: AnnotatedRegion<SystemUiOverlayStyle>(
                  value: TgTheme.barsOn(palette.surface),
                  child: TgThemeRevealHost(
                    brightness: brightness,
                    child: body,
                  ),
                ),
              ),
            ),
          );
          final disableAnim = prefs.animationsDisabled || mq.disableAnimations;
          final scaled = (prefs.interfaceScale - 1.0).abs() > 0.01;
          // 始终保持固定深度的 MediaQuery 节点，避免切换动画/缩放设置时重排 Navigator 导致 InheritedWidget 祖先断言崩溃。
          return MediaQuery(
            data: mq.copyWith(
              disableAnimations: disableAnim,
              textScaler: scaled
                  ? TextScaler.linear(prefs.interfaceScale)
                  : mq.textScaler,
            ),
            child: content,
          );
        },
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (context, animation, secondary) => ListenableBuilder(
            listenable: controller,
            builder: (context, _) => _Root(controller, detachedPeer),
          ),
        ),
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root(this.controller, this.detachedPeer);
  final AppController controller;
  final Peer? detachedPeer;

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
      case AppPhase.accountConflict:
        content = AccountConflictPage(
          strings: s,
          accounts: controller.accounts.toList(),
          lockedIds: controller.lockedAccountIds,
          busy: controller.changingAccount,
          conflictAccountId: controller.conflictAccountId,
          onSelectAccount: controller.openAccountFromConflict,
          onLoginNew: controller.startLoginFromConflict,
          onRecheck: controller.recheckAccountConflict,
        );
      case AppPhase.home:
        final detached = detachedPeer;
        content = detached != null
            ? MessagePage(
                key: ValueKey('window_${detached.key}'),
                client: controller.client!,
                peer: detached,
                selfId: controller.activeAccountId,
                selfName: (controller.user?['name'] as String?) ?? '',
                selfAvatar: (controller.user?['avatarUrl'] as String?) ?? '',
                generation: controller.generation,
                strings: s,
              )
            : HomePage(app: controller, strings: s);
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
