import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';
import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/bar.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/menu.dart';
import '../../ui/more_button.dart';
import '../../ui/page_route.dart';
import '../../ui/theme.dart';

/// 在窄屏打开独立设置页。登录失效时关闭设置页及其弹窗。
Future<void> openSettings(BuildContext context, AppController app) async {
  final navigator = Navigator.of(context);
  void closeOnLogout() {
    if (app.phase != AppPhase.home && navigator.mounted) {
      navigator.popUntil((route) => route.isFirst);
    }
  }

  app.addListener(closeOnLogout);
  try {
    await pushTgPage<void>(
      context,
      (context) => ColoredBox(
        color: TgTheme.of(context).surface,
        child: SafeArea(
          child: SettingsView(app: app, onBack: () => Navigator.pop(context)),
        ),
      ),
    );
  } finally {
    app.removeListener(closeOnLogout);
  }
}

/// 显示语言设置和退出登录。宽屏时可放在详情栏内。
class SettingsView extends StatelessWidget {
  const SettingsView({
    required this.app,
    required this.onBack,
    this.inColumn = false,
    super.key,
  });
  final AppController app;
  final VoidCallback onBack;
  final bool inColumn;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final s = Strings(app.locale);
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): onBack},
        child: Focus(
          autofocus: true,
          child: ColoredBox(
            color: TgTheme.of(context).surface,
            child: Column(
              children: [
                TgBar(
                  key: const ValueKey('settings_header'),
                  leading: inColumn
                      ? null
                      : TgBarButton(
                          'ic_ab_back',
                          key: const ValueKey('settings_back'),
                          width: 56,
                          label: s('back'),
                          onTap: onBack,
                        ),
                  title: TgBarTitle(s('settings')),
                  actions: [
                    Builder(
                      builder: (anchor) => TgMoreButton(
                        key: const ValueKey('settings_more'),
                        label: s('more'),
                        onTap: () => _menu(anchor, s),
                      ),
                    ),
                    if (inColumn)
                      TgBarButton(
                        'miniplayer_close',
                        key: const ValueKey('settings_back'),
                        label: s('back'),
                        onTap: onBack,
                      ),
                  ],
                ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      _LanguageRow(
                        title: s('language'),
                        nativeName: app.locale.languageCode == 'zh'
                            ? '中文'
                            : 'English',
                        onTap: app.toggleLanguage,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Future<void> _menu(BuildContext anchor, Strings s) async {
    final action = await showTgMenu(anchor, [
      TgMenuItem('logout', s('logout'), 'msg_leave', desktopIcon: 'leave'),
    ], label: s('more'));
    if (action == 'logout' && anchor.mounted) {
      await confirmLogout(anchor, app, s);
    }
  }
}

/// 从任一入口退出登录时，都先确认并在失败时显示原因。
Future<void> confirmLogout(
  BuildContext context,
  AppController app,
  Strings s,
) async {
  if (!await confirmTg(
        context,
        s,
        s('logoutConfirm'),
        s('logoutDetail'),
        action: 'logout',
      ) ||
      !context.mounted) {
    return;
  }
  try {
    await app.logout();
  } on ClientError catch (error) {
    if (context.mounted) await noticeTg(context, s, error.message);
  }
}

/// 语言设置行的高度、间距和图标背景取自 `SettingsActivity.SettingCell`。
class _LanguageRow extends StatelessWidget {
  const _LanguageRow({
    required this.title,
    required this.nativeName,
    required this.onTap,
  });
  final String title, nativeName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 50,
    child: TgButton(
      onPressed: onTap,
      padding: const EdgeInsets.fromLTRB(18, 0, 20, 0),
      child: Row(
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(10)),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xffc46ef4), Color(0xff9f55df)],
              ),
            ),
            child: SizedBox.square(
              dimension: 28,
              child: Center(
                child: VectorGraphic(
                  loader: AssetBytesLoader(
                    'assets/telegram/settings_language.vec',
                  ),
                  width: 24,
                  height: 24,
                ),
              ),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Text(
              title,
              style: Tg.text(16, color: TgTheme.of(context).primaryText),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 20),
          Flexible(
            child: Text(
              nativeName,
              style: Tg.text(16, color: TgTheme.of(context).accentText),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}
