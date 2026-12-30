import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../core/system_ui.dart';
import '../features/auth/account_conflict_page.dart';
import '../features/auth/page.dart';
import '../features/home/models.dart';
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
          final prefs = controller.preferences;
          final mq = MediaQuery.of(context);
          final disableAnim = prefs.animationsDisabled || mq.disableAnimations;
          final scale = prefs.interfaceScale.clamp(0.75, 1.50);
          final scaled = (scale - 1.0).abs() > 0.005;
          final baseMq = scaled
              ? mq.copyWith(
                  disableAnimations: disableAnim,
                  size: mq.size / scale,
                  devicePixelRatio: mq.devicePixelRatio * scale,
                  padding: mq.padding / scale,
                  viewPadding: mq.viewPadding / scale,
                  viewInsets: mq.viewInsets / scale,
                  systemGestureInsets: mq.systemGestureInsets / scale,
                )
              : mq.copyWith(disableAnimations: disableAnim);
          // 始终保持固定深度的缩放与 MediaQuery 节点，在系统 DPI 基础上无感缩放整个界面而不重置导航栈。
          return LayoutBuilder(
            builder: (context, constraints) {
              final hasW = constraints.hasBoundedWidth && constraints.maxWidth > 0;
              final hasH = constraints.hasBoundedHeight && constraints.maxHeight > 0;
              final virtualW = hasW ? constraints.maxWidth / scale : baseMq.size.width;
              final virtualH = hasH ? constraints.maxHeight / scale : baseMq.size.height;
              final effectiveMq = (scaled && hasW && hasH)
                  ? baseMq.copyWith(size: Size(virtualW, virtualH))
                  : baseMq;
              return ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: hasW ? virtualW : null,
                  maxWidth: hasW ? virtualW : null,
                  minHeight: hasH ? virtualH : null,
                  maxHeight: hasH ? virtualH : null,
                  child: Transform.scale(
                    alignment: Alignment.topLeft,
                    scale: scale,
                    child: MediaQuery(
                      data: effectiveMq,
                      child: Builder(
                        builder: (scaledContext) {
                          final brightness = switch (controller.theme) {
                            AppTheme.system => MediaQuery.platformBrightnessOf(
                              scaledContext,
                            ),
                            AppTheme.day => Brightness.light,
                            AppTheme.night => Brightness.dark,
                          };
                          final palette = tgAccentPalette(
                            brightness,
                            controller.accent,
                            style: controller.themeStyle,
                            desktop: tgIsDesktopLayout(scaledContext),
                          );
                          syncDesktopWindowChrome(palette);
                          final body =
                              defaultTargetPlatform == TargetPlatform.windows
                              ? Column(
                                  children: [
                                    DesktopWindowTitleBar(title: windowTitle),
                                    Expanded(child: navigator!),
                                  ],
                                )
                              : navigator!;
                          return TgPreferences(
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
                        },
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (context, animation, secondary) =>
              _PredictiveBackBootstrapper(
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => _Root(controller, detachedPeer),
                ),
              ),
        ),
      ),
    );
  }
}

/// 启动首帧预热 `PopScope` 与 Android 窗口刷新率/圆角参数，确保国产 ROM 正常派发预见性返回进度，
/// 首帧完成后即释放根拦截以保留系统返回桌面预览。
class _PredictiveBackBootstrapper extends StatefulWidget {
  const _PredictiveBackBootstrapper({required this.child});

  final Widget child;

  @override
  State<_PredictiveBackBootstrapper> createState() =>
      _PredictiveBackBootstrapperState();
}

class _PredictiveBackBootstrapperState
    extends State<_PredictiveBackBootstrapper> {
  bool _warmingUp = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(TgSystemUi.applyDisplayModeAuto());
      unawaited(TgSystemUi.refreshScreenCornerRadius());
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _warmingUp) {
          setState(() => _warmingUp = false);
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_warmingUp,
    child: widget.child,
  );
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
