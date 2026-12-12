import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/controls/menu.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import '../home/controller.dart';
import '../home/folders/settings.dart';
import '../profile/activity_page.dart';
import '../profile/qr_page.dart';
import 'appearance.dart';
import 'backup/page.dart';
import 'desktop_modal_subpages.dart';
import '../../ui/dialogs.dart';
import '../../ui/motion.dart';
import '../contacts/invitations.dart';
import 'page.dart';
import 'preferences_pages.dart';

/// 桌面居中设置弹窗支持的全部内部子页面。
enum DesktopSettingsSection {
  main,
  account,
  notifications,
  privacy,
  appearance,
  folders,
  dataStorage,
  advanced,
  language,
  membership,
  coinStore,
  taskCenter,
}

/// 复刻 Telegram Desktop 居中 392px 圆角设置弹窗：顺着左侧抽屉关闭方向（自右向左）滑入，并在弹窗内切换全部子页面。
Future<void> showDesktopSettingsModal(
  BuildContext context,
  AppController app,
  HomeController home, {
  DesktopSettingsSection initialSection = DesktopSettingsSection.main,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: Strings(app.locale)('settings'),
    barrierColor: const Color(0x66000000),
    transitionDuration: TgMotion.of(context, TgMotion.modal),
    pageBuilder: (dialogContext, _, _) => _DesktopSettingsDialog(
      app: app,
      home: home,
      initialSection: initialSection,
      onClose: () => Navigator.pop(dialogContext),
    ),
    transitionBuilder: (_, animation, _, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: TgMotion.desktopEaseOut,
        reverseCurve: TgMotion.easeIn,
      );
      return FadeTransition(
        opacity: curve,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.22, 0.0),
            end: Offset.zero,
          ).animate(curve),
          child: child,
        ),
      );
    },
  );
}

class _DesktopSettingsDialog extends StatefulWidget {
  const _DesktopSettingsDialog({
    required this.app,
    required this.home,
    required this.initialSection,
    required this.onClose,
  });

  final AppController app;
  final HomeController home;
  final DesktopSettingsSection initialSection;
  final VoidCallback onClose;

  @override
  State<_DesktopSettingsDialog> createState() => _DesktopSettingsDialogState();
}

class _DesktopSettingsDialogState extends State<_DesktopSettingsDialog> {
  late DesktopSettingsSection _page = widget.initialSection;
  bool _forward = true;

  void _open(DesktopSettingsSection next) => setState(() {
    _forward = true;
    _page = next;
  });

  void _back() {
    if (_page != DesktopSettingsSection.main &&
        widget.initialSection == DesktopSettingsSection.main) {
      setState(() {
        _forward = false;
        _page = DesktopSettingsSection.main;
      });
    } else {
      widget.onClose();
    }
  }

  String _titleFor(Strings s) => switch (_page) {
    DesktopSettingsSection.main => s('settings'),
    DesktopSettingsSection.account => s('myAccount'),
    DesktopSettingsSection.notifications => s('notificationsSounds'),
    DesktopSettingsSection.privacy => s('privacySecurity'),
    DesktopSettingsSection.appearance => s('appearance'),
    DesktopSettingsSection.folders => s('chatFolders'),
    DesktopSettingsSection.dataStorage => s('dataStorage'),
    DesktopSettingsSection.advanced => s('advancedSettings'),
    DesktopSettingsSection.language => s('language'),
    DesktopSettingsSection.membership => s('membership'),
    DesktopSettingsSection.coinStore => s('coinStore'),
    DesktopSettingsSection.taskCenter => s('taskCenter'),
  };

  Future<void> _openMore(BuildContext anchor, Strings s) async {
    final action = await showTgMenu(
      anchor,
      [
        TgMenuItem(
          'logout',
          s('logout'),
          'msg_leave',
          desktopIcon: 'leave',
          destructive: true,
        ),
      ],
      label: s('more'),
    );
    if (action == 'logout' && mounted) {
      widget.onClose();
      await confirmLogout(context, widget.app, s);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final s = Strings(widget.app.locale);
      final palette = TgTheme.of(context);
      final user = widget.app.user ?? const <String, dynamic>{};
      final name = (user['name'] as String?) ?? '';
      final id = (user['id'] as String?) ?? '';
      final phone = (user['phone'] as String?) ?? '';
      final avatar = (user['avatarUrl'] as String?) ?? '';
      final showBack =
          _page != DesktopSettingsSection.main &&
          widget.initialSection == DesktopSettingsSection.main;
      final duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180);
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _back},
        child: Focus(
          autofocus: true,
          child: Center(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = math.min(392.0, constraints.maxWidth - 32);
                final height = math.min(640.0, constraints.maxHeight - 48);
                return SizedBox(
                  width: width,
                  height: height,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x55000000),
                          blurRadius: 24,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _header(palette, s, _titleFor(s), showBack: showBack),
                          ColoredBox(
                            color: palette.desktopHeader.shadow,
                            child: const SizedBox(height: 1),
                          ),
                          Expanded(
                            child: TgSlideSwitcher(
                              forward: _forward,
                              duration: duration,
                              child: KeyedSubtree(
                                key: ValueKey(_page),
                                child: _body(
                                  context,
                                  palette,
                                  s,
                                  name,
                                  id,
                                  phone,
                                  avatar,
                                  user,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    },
  );

  Widget _body(
    BuildContext context,
    TgPalette palette,
    Strings s,
    String name,
    String id,
    String phone,
    String avatar,
    Map<String, dynamic> user,
  ) => switch (_page) {
    DesktopSettingsSection.main => _mainList(
      context,
      palette,
      s,
      name,
      id,
      phone,
      avatar,
      user,
    ),
    DesktopSettingsSection.account => DesktopSettingsAccountView(
      app: widget.app,
      strings: s,
      onLogout: widget.onClose,
    ),
    DesktopSettingsSection.notifications => NotificationsSettingsPage(
      app: widget.app,
      embedded: true,
    ),
    DesktopSettingsSection.privacy => PrivacySecurityPage(
      app: widget.app,
      embedded: true,
      onBeforeLogout: widget.onClose,
    ),
    DesktopSettingsSection.appearance => AppearancePage(
      app: widget.app,
      embedded: true,
    ),
    DesktopSettingsSection.folders => FolderSettings(
      app: widget.app,
      home: widget.home,
      strings: s,
      embedded: true,
    ),
    DesktopSettingsSection.dataStorage => DataStoragePage(
      app: widget.app,
      folders: widget.home.folders,
      embedded: true,
    ),
    DesktopSettingsSection.advanced => AdvancedSettingsPage(
      app: widget.app,
      embedded: true,
    ),
    DesktopSettingsSection.language => DesktopSettingsLanguageView(
      app: widget.app,
    ),
    DesktopSettingsSection.membership => ProfileActivityPage(
      app: widget.app,
      strings: s,
      activity: ProfileActivity.membership,
      embedded: true,
    ),
    DesktopSettingsSection.coinStore => ProfileActivityPage(
      app: widget.app,
      strings: s,
      activity: ProfileActivity.coinStore,
      embedded: true,
    ),
    DesktopSettingsSection.taskCenter => ProfileActivityPage(
      app: widget.app,
      strings: s,
      activity: ProfileActivity.taskCenter,
      embedded: true,
    ),
  };

  Widget _header(
    TgPalette palette,
    Strings s,
    String title, {
    required bool showBack,
  }) => SizedBox(
    height: 54,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          if (showBack)
            SizedBox.square(
              dimension: 38,
              child: TgButton(
                label: s('back'),
                radius: 19,
                padding: EdgeInsets.zero,
                onPressed: _back,
                child: Center(
                  child: TgIcon(
                    'ic_ab_back',
                    size: 20,
                    color: palette.secondaryText,
                  ),
                ),
              ),
            )
          else
            const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tgDesktopText(16, palette.primaryText, semibold: true),
            ),
          ),
          if (_page == DesktopSettingsSection.main)
            Builder(
              builder: (anchor) => SizedBox.square(
                dimension: 38,
                child: TgButton(
                  label: s('more'),
                  radius: 19,
                  padding: EdgeInsets.zero,
                  onPressed: () => _openMore(anchor, s),
                  child: Center(
                    child: TgIcon(
                      'ic_ab_other',
                      size: 20,
                      color: palette.secondaryText,
                    ),
                  ),
                ),
              ),
            ),
          SizedBox.square(
            dimension: 38,
            child: TgButton(
              key: const ValueKey('settings_back'),
              label: s('cancel'),
              radius: 19,
              padding: EdgeInsets.zero,
              onPressed: widget.onClose,
              child: Center(
                child: TgIcon(
                  'miniplayer_close',
                  size: 18,
                  color: palette.secondaryText,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _mainList(
    BuildContext context,
    TgPalette palette,
    Strings s,
    String name,
    String id,
    String phone,
    String avatar,
    Map<String, dynamic> user,
  ) {
    final iconColor = palette.secondaryText;
    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 16, 18),
          child: Row(
            children: [
              TgAvatar(id: id, name: name, url: avatar, size: 62),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tgDesktopText(
                        16,
                        palette.primaryText,
                        semibold: true,
                      ),
                    ),
                    const SizedBox(height: 3),
                    if (phone.isNotEmpty)
                      Text(
                        phone,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tgDesktopText(13, palette.primaryText),
                      ),
                    Text(
                      '${s('cloudId')} $id',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tgDesktopText(13, palette.secondaryText),
                    ),
                  ],
                ),
              ),
              SizedBox.square(
                dimension: 40,
                child: TgButton(
                  label: s('profileQr'),
                  radius: 20,
                  padding: EdgeInsets.zero,
                  onPressed: () => openProfileQr(
                    context,
                    widget.app,
                    s,
                    user,
                    () => widget.home.refresh(force: true),
                  ),
                  child: Center(
                    child: VectorGraphic(
                      loader: const AssetBytesLoader(
                        'assets/telegram/outline_header_qr_24.vec',
                      ),
                      width: 22,
                      height: 22,
                      colorFilter: ColorFilter.mode(
                        palette.accentText,
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        _gap(palette),
        DesktopSettingsRow(
          leading: TgIcon('msg_openprofile', size: 20, color: iconColor),
          title: s('myAccount'),
          onTap: () => _open(DesktopSettingsSection.account),
        ),
        DesktopSettingsRow(
          leading: SettingsBellIcon(color: iconColor, size: 20),
          title: s('notificationsSounds'),
          onTap: () => _open(DesktopSettingsSection.notifications),
        ),
        DesktopSettingsRow(
          leading: SettingsShieldIcon(color: iconColor, size: 20),
          title: s('privacySecurity'),
          onTap: () => _open(DesktopSettingsSection.privacy),
        ),
        DesktopSettingsRow(
          leading: desktopSettingsVecIcon('settings_chat.vec', iconColor),
          title: s('appearance'),
          onTap: () => _open(DesktopSettingsSection.appearance),
        ),
        DesktopSettingsRow(
          leading: desktopSettingsVecIcon('settings_folders.vec', iconColor),
          title: s('chatFolders'),
          onTap: () => _open(DesktopSettingsSection.folders),
        ),
        DesktopSettingsRow(
          leading: desktopSettingsVecIcon('settings_data.vec', iconColor),
          title: s('dataStorage'),
          onTap: () => _open(DesktopSettingsSection.dataStorage),
        ),
        DesktopSettingsRow(
          leading: TgIcon('msg_settings', size: 20, color: iconColor),
          title: s('advancedSettings'),
          onTap: () => _open(DesktopSettingsSection.advanced),
        ),
        DesktopSettingsRow(
          leading: desktopSettingsVecIcon('settings_language.vec', iconColor),
          title: s('language'),
          value: widget.app.locale.languageCode == 'zh' ? '简体中文' : 'English',
          onTap: () => _open(DesktopSettingsSection.language),
        ),
        _gap(palette),
        DesktopSettingsRow(
          leading: desktopSettingsVecIcon(
            'settings_premium.vec',
            const Color(0xff9b7bd2),
          ),
          title: s('membership'),
          onTap: () => _open(DesktopSettingsSection.membership),
        ),
        DesktopSettingsRow(
          leading: desktopSettingsVecIcon(
            'settings_stars.vec',
            const Color(0xffe2962b),
          ),
          title: s('coinStore'),
          onTap: () => _open(DesktopSettingsSection.coinStore),
        ),
        DesktopSettingsRow(
          leading: desktopSettingsVecIcon(
            'settings_invite.vec',
            const Color(0xff1ba4ed),
          ),
          title: s('profileInvite'),
          onTap: () => _invite(context, s),
        ),
        DesktopSettingsRow(
          leading: desktopSettingsVecIcon(
            'settings_gift.vec',
            const Color(0xfff38b31),
          ),
          title: s('taskCenter'),
          onTap: () => _open(DesktopSettingsSection.taskCenter),
        ),
        _gap(palette),
        DesktopSettingsAboutSection(strings: s),
      ],
    );
  }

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

  Widget _gap(TgPalette palette) => ColoredBox(
    color: palette.groupedSurface,
    child: const SizedBox(height: 8),
  );
}
