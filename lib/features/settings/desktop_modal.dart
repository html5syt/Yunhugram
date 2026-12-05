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
import '../profile/subpage.dart';
import 'about.dart';
import 'accounts.dart';
import 'appearance.dart';
import 'backup/page.dart';
import 'page.dart';

/// 复刻 Telegram Desktop 居中 392px 圆角设置弹窗（支持内部子页面切换与返回）。
Future<void> showDesktopSettingsModal(
  BuildContext context,
  AppController app,
  HomeController home,
) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: Strings(app.locale)('settings'),
    barrierColor: const Color(0x66000000),
    transitionDuration: reduced
        ? Duration.zero
        : const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, _, _) => _DesktopSettingsDialog(
      app: app,
      home: home,
      onClose: () => Navigator.pop(dialogContext),
    ),
    transitionBuilder: (_, animation, _, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: const Cubic(0.23, 1.0, 0.32, 1.0),
      );
      return FadeTransition(
        opacity: curve,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curve),
          child: child,
        ),
      );
    },
  );
}

enum _DesktopSettingsSubpage { main, appearance }

class _DesktopSettingsDialog extends StatefulWidget {
  const _DesktopSettingsDialog({
    required this.app,
    required this.home,
    required this.onClose,
  });

  final AppController app;
  final HomeController home;
  final VoidCallback onClose;

  @override
  State<_DesktopSettingsDialog> createState() => _DesktopSettingsDialogState();
}

class _DesktopSettingsDialogState extends State<_DesktopSettingsDialog> {
  _DesktopSettingsSubpage _page = _DesktopSettingsSubpage.main;

  void _back() {
    if (_page != _DesktopSettingsSubpage.main) {
      setState(() => _page = _DesktopSettingsSubpage.main);
    } else {
      widget.onClose();
    }
  }

  Future<void> _openMore(BuildContext anchor, Strings s) async {
    final action = await showTgMenu(
      anchor,
      [TgMenuItem('logout', s('logout'), 'msg_leave', desktopIcon: 'leave')],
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
      final title = _page == _DesktopSettingsSubpage.appearance
          ? s('appearance')
          : s('settings');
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
                          _header(palette, s, title),
                          Expanded(
                            child: _page == _DesktopSettingsSubpage.appearance
                                ? AppearancePage(
                                    app: widget.app,
                                    embedded: true,
                                  )
                                : _mainList(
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

  Widget _header(TgPalette palette, Strings s, String title) => SizedBox(
    height: 54,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          if (_page != _DesktopSettingsSubpage.main)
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
          padding: const EdgeInsets.fromLTRB(22, 8, 16, 18),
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
                dimension: 38,
                child: TgButton(
                  label: s('profileQr'),
                  radius: 19,
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    widget.onClose();
                    openProfileQr(
                      context,
                      widget.app,
                      s,
                      user,
                      () => widget.home.refresh(force: true),
                    );
                  },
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
        _DesktopSettingsRow(
          icon: 'msg_openprofile',
          title: s('myAccount'),
          iconColor: iconColor,
          onTap: () => _openAccounts(context, s),
        ),
        _DesktopSettingsRow(
          icon: 'msg_gallery',
          title: s('appearance'),
          iconColor: iconColor,
          onTap: () =>
              setState(() => _page = _DesktopSettingsSubpage.appearance),
        ),
        _DesktopSettingsRow(
          icon: 'msg_viewchats',
          title: s('chatFolders'),
          iconColor: iconColor,
          onTap: () {
            widget.onClose();
            openProfilePage<void>(
              context,
              widget.app,
              (_) => FolderSettings(
                app: widget.app,
                home: widget.home,
                strings: s,
              ),
            );
          },
        ),
        _DesktopSettingsRow(
          icon: 'msg_download',
          title: s('dataStorage'),
          iconColor: iconColor,
          onTap: () {
            widget.onClose();
            openProfilePage<void>(
              context,
              widget.app,
              (_) => DataStoragePage(app: widget.app, folders: widget.home.folders),
            );
          },
        ),
        _DesktopSettingsRow(
          icon: 'msg_permissions',
          title: s('language'),
          value: widget.app.locale.languageCode == 'zh' ? '简体中文' : 'English',
          iconColor: iconColor,
          onTap: widget.app.toggleLanguage,
        ),
        _gap(palette),
        _DesktopSettingsRow(
          icon: 'msg_premium_prolfilestar',
          title: s('membership'),
          iconColor: const Color(0xff9b7bd2),
          onTap: () {
            widget.onClose();
            openProfilePage<void>(
              context,
              widget.app,
              (_) => ProfileActivityPage(
                app: widget.app,
                strings: s,
                activity: ProfileActivity.membership,
              ),
            );
          },
        ),
        _DesktopSettingsRow(
          icon: 'menu_shop',
          title: s('coinShop'),
          iconColor: const Color(0xffe2962b),
          onTap: () {
            widget.onClose();
            openProfilePage<void>(
              context,
              widget.app,
              (_) => ProfileActivityPage(
                app: widget.app,
                strings: s,
                activity: ProfileActivity.coinStore,
              ),
            );
          },
        ),
        _gap(palette),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: SettingsAbout(strings: s),
        ),
      ],
    );
  }

  Future<void> _openAccounts(BuildContext context, Strings s) async {
    widget.onClose();
    await openProfilePage<void>(
      context,
      widget.app,
      (_) => ProfileSubpage(
        title: s('accounts'),
        strings: s,
        body: ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [SettingsAccountsCard(app: widget.app, strings: s)],
        ),
      ),
    );
  }

  Widget _gap(TgPalette palette) => ColoredBox(
    color: palette.groupedSurface,
    child: const SizedBox(height: 8),
  );
}

class _DesktopSettingsRow extends StatelessWidget {
  const _DesktopSettingsRow({
    required this.icon,
    required this.title,
    required this.iconColor,
    required this.onTap,
    this.value,
  });

  final String icon, title;
  final String? value;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return TgButton(
      onPressed: onTap,
      radius: 0,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
      child: Row(
        children: [
          TgIcon(icon, size: 22, color: iconColor),
          const SizedBox(width: 24),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tgDesktopText(14, palette.primaryText),
            ),
          ),
          if (value != null)
            Text(
              value!,
              style: tgDesktopText(14, palette.accentText),
            ),
        ],
      ),
    );
  }
}
