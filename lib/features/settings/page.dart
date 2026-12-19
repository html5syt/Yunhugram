import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/bar.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/controls/menu.dart';
import '../../ui/more_button.dart';
import '../../ui/page_route.dart';
import '../../ui/theme/theme.dart';
import '../contacts/invitations.dart';
import '../home/controller.dart';
import '../home/folders/settings.dart';
import '../profile/activity_page.dart';
import '../profile/subpage.dart';
import 'about.dart';
import 'accounts.dart';
import 'appearance.dart';
import 'backup/page.dart';
import 'card.dart';
import 'header.dart';
import 'preferences_pages.dart';
import 'row.dart';
import '../../ui/toast.dart';

/// 在窄屏以整页方式打开应用设置。
Future<void> openSettings(
  BuildContext context,
  AppController app,
  HomeController home,
) async {
  await pushTgPage<void>(
    context,
    (context) => ColoredBox(
      color: TgTheme.of(context).groupedSurface,
      child: SafeArea(
        child: SettingsView(
          app: app,
          home: home,
          onBack: () => Navigator.pop(context),
        ),
      ),
    ),
  );
}

/// 应用设置主视图，按 Telegram `SettingsActivity` 组织头像抬头、多账号与圆角分组卡片。
class SettingsView extends StatefulWidget {
  const SettingsView({
    required this.app,
    required this.home,
    required this.onBack,
    this.inColumn = false,
    super.key,
  });

  final AppController app;
  final HomeController home;
  final VoidCallback onBack;
  final bool inColumn;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final s = Strings(widget.app.locale);
      final palette = TgTheme.of(context);
      final current = widget.app.accounts
          .where((a) => a.id == widget.app.activeAccountId)
          .firstOrNull;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): widget.onBack,
        },
        child: Focus(
          autofocus: true,
          child: ColoredBox(
            color: palette.groupedSurface,
            child: Column(
              children: [
                AnimatedBuilder(
                  animation: _scroll,
                  builder: (context, _) {
                    final showTitle =
                        current == null ||
                        (_scroll.hasClients && _scroll.offset > 96);
                    return TgBar(
                      key: const ValueKey('settings_header'),
                      color: showTitle
                          ? palette.bar.surface
                          : palette.groupedSurface,
                      leading: widget.inColumn
                          ? null
                          : TgBarButton(
                              'ic_ab_back',
                              key: const ValueKey('settings_back'),
                              width: 56,
                              label: s('back'),
                              onTap: widget.onBack,
                            ),
                      title: AnimatedOpacity(
                        opacity: showTitle ? 1 : 0,
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        child: TgBarTitle(s('settings')),
                      ),
                      actions: [
                        Builder(
                          builder: (anchor) => TgMoreButton(
                            key: const ValueKey('settings_more'),
                            label: s('more'),
                            onTap: () => _menu(anchor, s),
                          ),
                        ),
                        if (widget.inColumn)
                          TgBarButton(
                            'miniplayer_close',
                            key: const ValueKey('settings_back'),
                            label: s('back'),
                            onTap: widget.onBack,
                          ),
                      ],
                    );
                  },
                ),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.only(bottom: 12),
                    children: [
                      if (current != null)
                        SettingsProfileHeader(
                          account: current,
                          strings: s,
                          scroll: _scroll,
                        ),
                      if (widget.app.activeAccountId != null &&
                          widget.app.accounts.isNotEmpty) ...[
                        SettingsAccountsCard(app: widget.app, strings: s),
                        const SizedBox(height: 12),
                      ],
                      SettingsSectionCard(
                        children: [
                          SettingsRow(
                            title: s('appearance'),
                            subtitle: s(themeLabelKey(widget.app.theme)),
                            icon: 'chat',
                            colors: const (0xfff09f1b, 0xffe18a11),
                            onTap: () => openProfilePage<void>(
                              context,
                              widget.app,
                              (_) => AppearancePage(app: widget.app),
                            ),
                          ),
                          SettingsRow(
                            title: s('notificationsSounds'),
                            leading: _badgeWidget(
                              const (0xfff45c5c, 0xffe23d46),
                              const SettingsBellIcon(
                                color: Color(0xffffffff),
                                size: 18,
                              ),
                            ),
                            onTap: () => openProfilePage<void>(
                              context,
                              widget.app,
                              (_) => NotificationsSettingsPage(app: widget.app),
                            ),
                          ),
                          SettingsRow(
                            title: s('privacySecurity'),
                            leading: _badgeWidget(
                              const (0xff667eea, 0xff4b63d6),
                              const SettingsShieldIcon(
                                color: Color(0xffffffff),
                                size: 18,
                              ),
                            ),
                            onTap: () => openProfilePage<void>(
                              context,
                              widget.app,
                              (_) => PrivacySecurityPage(app: widget.app),
                            ),
                          ),
                          if (widget.app.client != null &&
                              widget.app.activeAccountId != null)
                            SettingsRow(
                              title: s('dataStorage'),
                              icon: 'data',
                              colors: const (0xff4f85f6, 0xff3568e8),
                              onTap: () => openProfilePage<void>(
                                context,
                                widget.app,
                                (_) => DataStoragePage(
                                  app: widget.app,
                                  folders: widget.home.folders,
                                ),
                              ),
                            ),
                          SettingsRow(
                            title: s('chatFolders'),
                            icon: 'folders',
                            colors: const (0xff1ca5ed, 0xff1387e1),
                            onTap: () => openProfilePage<void>(
                              context,
                              widget.app,
                              (_) => FolderSettings(
                                app: widget.app,
                                home: widget.home,
                                strings: s,
                              ),
                            ),
                          ),
                          SettingsRow(
                            title: s('advancedSettings'),
                            leading: _badgeIcon(
                              const (0xff4cc36e, 0xff32a556),
                              'msg_settings',
                            ),
                            onTap: () => openProfilePage<void>(
                              context,
                              widget.app,
                              (_) => AdvancedSettingsPage(app: widget.app),
                            ),
                          ),
                          SettingsRow(
                            title: s('language'),
                            value: widget.app.locale.languageCode == 'zh'
                                ? '中文'
                                : 'English',
                            icon: 'language',
                            colors: const (0xffc46ef4, 0xff9f55df),
                            onTap: () => openProfilePage<void>(
                              context,
                              widget.app,
                              (_) => LanguageSettingsPage(app: widget.app),
                            ),
                          ),
                        ],
                      ),
                      if (widget.app.client != null) ...[
                        const SizedBox(height: 12),
                        SettingsSectionCard(
                          children: [
                            _activity(
                              context,
                              s,
                              ProfileActivity.membership,
                              'premium',
                              const (0xffb659ff, 0xff617cff),
                            ),
                            _activity(
                              context,
                              s,
                              ProfileActivity.coinStore,
                              'stars',
                              const (0xffefa612, 0xffe77512),
                            ),
                            SettingsRow(
                              title: s('profileInvite'),
                              icon: 'invite',
                              colors: const (0xff1ba4ed, 0xff1488e1),
                              onTap: () => _invite(context, s),
                            ),
                            _activity(
                              context,
                              s,
                              ProfileActivity.taskCenter,
                              'gift',
                              const (0xfff38b31, 0xffe26314),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      SettingsAbout(strings: s),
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

  Widget _badgeWidget((int, int) colors, Widget child) => SizedBox.square(
    dimension: 28,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(colors.$1), Color(colors.$2)],
        ),
      ),
      child: Center(child: child),
    ),
  );

  Widget _badgeIcon((int, int) colors, String asset) => _badgeWidget(
    colors,
    TgIcon(asset, size: 18, color: const Color(0xffffffff)),
  );

  Widget _activity(
    BuildContext context,
    Strings s,
    ProfileActivity activity,
    String icon,
    (int, int) colors,
  ) => SettingsRow(
    title: s(activity.name),
    icon: icon,
    colors: colors,
    onTap: () => openProfilePage<void>(
      context,
      widget.app,
      (_) => ProfileActivityPage(
        app: widget.app,
        strings: s,
        activity: activity,
      ),
    ),
  );

  Future<void> _invite(BuildContext context, Strings s) async {
    final generation = widget.app.generation;
    final target = await showTgPanel<InviteTarget>(
      context,
      (panel) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final target in InviteTarget.values)
            TgTextButton(
              s(target == InviteTarget.wechat ? 'inviteWechat' : 'inviteQQ'),
              onPressed: () => Navigator.pop(panel, target),
            ),
        ],
      ),
      label: s('profileInvite'),
    );
    final client = widget.app.client;
    if (context.mounted &&
        client != null &&
        target != null &&
        widget.app.phase == AppPhase.home &&
        widget.app.generation == generation) {
      await inviteFriend(context, client, target, s);
    }
  }

  Future<void> _menu(BuildContext anchor, Strings s) async {
    final action = await showTgMenu(anchor, [
      TgMenuItem('logout', s('logout'), 'msg_leave', desktopIcon: 'leave'),
    ], label: s('more'));
    if (action == 'logout' && anchor.mounted) {
      await confirmLogout(anchor, widget.app, s);
    }
  }
}

/// 退出登录前弹出确认框，并在请求失败时提示具体原因。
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
    if (context.mounted) showTgToast(context, error.message, error: true);
  }
}
