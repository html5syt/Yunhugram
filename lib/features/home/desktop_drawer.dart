import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/dialogs.dart';
import '../../ui/motion.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import '../../ui/theme/theme_reveal.dart';
import '../../ui/desktop/desktop_box.dart';
import '../profile/subpage.dart';
import '../settings/about.dart';
import '../settings/accounts.dart';
import '../../ui/toast.dart';

/// 复刻 Telegram Desktop 左侧滑出主菜单抽屉（274 像素宽、清爽抬头、统一 20px 图标与多账号折叠切换）。
Future<void> showDesktopMainDrawer({
  required BuildContext context,
  required AppController app,
  required Strings strings,
  required int activeTab,
  required ValueChanged<int> onSelectTab,
  required VoidCallback onOpenSettings,
  required VoidCallback onOpenQr,
  required VoidCallback onCreateGroup,
  required VoidCallback onAddGroup,
  required VoidCallback onCreateBot,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: strings('cancel'),
    barrierColor: const Color(0x66000000),
    transitionDuration: TgMotion.of(context, TgMotion.drawer),
    pageBuilder: (dialogContext, _, _) => _DesktopDrawerBody(
      app: app,
      strings: strings,
      activeTab: activeTab,
      onClose: () => Navigator.pop(dialogContext),
      onSelectTab: (tab) {
        Navigator.pop(dialogContext);
        onSelectTab(tab);
      },
      onOpenSettings: () {
        Navigator.pop(dialogContext);
        onOpenSettings();
      },
      onOpenQr: () {
        Navigator.pop(dialogContext);
        onOpenQr();
      },
      onCreateGroup: () {
        Navigator.pop(dialogContext);
        onCreateGroup();
      },
      onAddGroup: () {
        Navigator.pop(dialogContext);
        onAddGroup();
      },
      onCreateBot: () {
        Navigator.pop(dialogContext);
        onCreateBot();
      },
    ),
    transitionBuilder: (_, animation, _, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: TgMotion.desktopEaseOut,
        reverseCurve: TgMotion.easeIn,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(-1, 0),
          end: Offset.zero,
        ).animate(curve),
        child: child,
      );
    },
  );
}

class _DesktopDrawerBody extends StatefulWidget {
  const _DesktopDrawerBody({
    required this.app,
    required this.strings,
    required this.activeTab,
    required this.onClose,
    required this.onSelectTab,
    required this.onOpenSettings,
    required this.onOpenQr,
    required this.onCreateGroup,
    required this.onAddGroup,
    required this.onCreateBot,
  });

  final AppController app;
  final Strings strings;
  final int activeTab;
  final VoidCallback onClose,
      onOpenSettings,
      onOpenQr,
      onCreateGroup,
      onAddGroup,
      onCreateBot;
  final ValueChanged<int> onSelectTab;

  @override
  State<_DesktopDrawerBody> createState() => _DesktopDrawerBodyState();
}

class _DesktopDrawerBodyState extends State<_DesktopDrawerBody> {
  bool _accountsOpen = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final palette = TgTheme.of(context);
      final dark = palette.brightness == Brightness.dark;
      final s = Strings(widget.app.locale);
      final user = widget.app.user ?? const <String, dynamic>{};
      final name = (user['name'] as String?) ?? '';
      final id = (user['id'] as String?) ?? '';
      final avatar = (user['avatarUrl'] as String?) ?? '';
      final surface = palette.surface;
      final ink = palette.primaryText;
      final iconColor = dark
          ? const Color(0xff8e9eaa)
          : const Color(0xff707579);
      final motion = TgMotion.of(context, TgMotion.drawer);

      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
          },
          child: Focus(
            autofocus: true,
            child: SizedBox(
              width: 274,
              height: double.infinity,
              child: ColoredBox(
                color: surface,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 对照 Telegram Desktop 主菜单抬头：与抽屉同底色、48px 头像、清晰昵称与账号折叠箭头。
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            setState(() => _accountsOpen = !_accountsOpen),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 20, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  TgAvatar(
                                    id: id,
                                    name: name.isEmpty ? id : name,
                                    url: avatar,
                                    size: 48,
                                  ),
                                  SizedBox.square(
                                    dimension: 34,
                                    child: TgButton(
                                      label: s('profileQr'),
                                      radius: 17,
                                      padding: EdgeInsets.zero,
                                      onPressed: widget.onOpenQr,
                                      child: Center(
                                        child: TgIcon(
                                          'msg_qr_scan',
                                          size: 20,
                                          color: iconColor,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          name.isEmpty ? id : name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: tgDesktopText(
                                            14,
                                            ink,
                                            semibold: true,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${s('cloudId')} $id',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: tgDesktopText(
                                            12.5,
                                            palette.accentText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  AnimatedRotation(
                                    turns: _accountsOpen ? 0.5 : 0,
                                    duration: motion,
                                    curve: TgMotion.desktopEaseOut,
                                    child: Image.asset(
                                      'assets/telegram/expand_arrow_small.png',
                                      width: 14,
                                      height: 14,
                                      color: iconColor,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    ColoredBox(
                      color: palette.divider,
                      child: const SizedBox(height: 0.5),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ClipRect(
                              child: AnimatedSize(
                                duration: motion,
                                curve: TgMotion.desktopEaseOut,
                                alignment: Alignment.topCenter,
                                child: _accountsOpen
                                    ? Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          for (final account
                                              in widget.app.accounts)
                                            _DrawerRow(
                                              title: account.name.isEmpty
                                                  ? account.id
                                                  : account.name,
                                              ink: ink,
                                              leading: TgAvatar(
                                                id: account.id,
                                                name: account.name.isEmpty
                                                    ? account.id
                                                    : account.name,
                                                url: account.avatarUrl,
                                                size: 24,
                                              ),
                                              trailing:
                                                  account.id ==
                                                      widget.app.activeAccountId
                                                  ? TgIcon(
                                                      'ic_ab_done',
                                                      size: 16,
                                                      color: palette.accentText,
                                                    )
                                                  : null,
                                              onTap: () => _switchAccount(
                                                account.id,
                                                s,
                                              ),
                                            ),
                                          _DrawerRow(
                                            title: s('addAccount'),
                                            ink: ink,
                                            leading: TgIcon(
                                              'poll_add_plus',
                                              size: 20,
                                              color: iconColor,
                                            ),
                                            onTap: () {
                                              widget.onClose();
                                              openAddAccountPage(context, widget.app);
                                            },
                                          ),
                                          _divider(palette.divider),
                                        ],
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ),
                            _DrawerRow(
                              title: s('profile'),
                              ink: ink,
                              leading: TgIcon(
                                'msg_openprofile',
                                size: 20,
                                color: iconColor,
                              ),
                              onTap: () => widget.onSelectTab(4),
                            ),
                            _DrawerRow(
                              title: s('contacts'),
                              ink: ink,
                              leading: TgIcon(
                                'msg_contacts',
                                size: 20,
                                color: iconColor,
                              ),
                              onTap: () => widget.onSelectTab(1),
                            ),
                            _DrawerRow(
                              title: s('createGroup'),
                              ink: ink,
                              leading: TgIcon(
                                'msg_groups',
                                size: 20,
                                color: iconColor,
                              ),
                              onTap: widget.onCreateGroup,
                            ),
                            _DrawerRow(
                              title: s('addGroup'),
                              ink: ink,
                              leading: TgIcon(
                                'msg_contact_add',
                                size: 20,
                                color: iconColor,
                              ),
                              onTap: widget.onAddGroup,
                            ),
                            _DrawerRow(
                              title: s('createBot'),
                              ink: ink,
                              leading: TgIcon(
                                'msg_addbot',
                                size: 20,
                                color: iconColor,
                              ),
                              onTap: widget.onCreateBot,
                            ),
                            _DrawerRow(
                              title: s('community'),
                              ink: ink,
                              selected: widget.activeTab == 2,
                              leading: TgIcon(
                                'msg_viewchats',
                                size: 20,
                                color: iconColor,
                              ),
                              onTap: () => widget.onSelectTab(2),
                            ),
                            _DrawerRow(
                              title: s('discover'),
                              ink: ink,
                              selected: widget.activeTab == 3,
                              leading: TgIcon(
                                'msg_search',
                                size: 20,
                                color: iconColor,
                              ),
                              onTap: () => widget.onSelectTab(3),
                            ),
                            _divider(palette.divider),
                            _DrawerRow(
                              title: s('settings'),
                              ink: ink,
                              leading: TgIcon(
                                'msg_settings',
                                size: 20,
                                color: iconColor,
                              ),
                              onTap: widget.onOpenSettings,
                            ),
                            _DrawerRow(
                              title: s('nightMode'),
                              ink: ink,
                              leading: CustomPaint(
                                size: const Size.square(20),
                                painter: _NightMoonPainter(iconColor),
                              ),
                              trailing: TgSwitchMark(checked: dark),
                              onTap: () async {
                                final target = dark ? AppTheme.day : AppTheme.night;
                                if (widget.app.theme == AppTheme.system) {
                                  final ok = await confirmTg(
                                    context,
                                    s,
                                    s('autoNightMode'),
                                    s('autoNightModeActiveNotice'),
                                    action: 'disableAction',
                                  );
                                  if (!ok) return;
                                }
                                if (!context.mounted) return;
                                await TgThemeRevealHost.run(
                                  context,
                                  () => widget.app.setTheme(target),
                                  toDark: !dark,
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    // 对照 Telegram Desktop 抽屉底部版本信息与关于入口。
                    Padding(
                      padding: const EdgeInsets.fromLTRB(25, 8, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Yunhugram Desktop',
                            style: tgDesktopText(
                              12.5,
                              palette.secondaryText,
                              semibold: true,
                            ),
                          ),
                          const SizedBox(height: 2),
                          MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              onTap: () {
                                widget.onClose();
                                showTgDesktopBox<void>(
                                  context,
                                  label: s('about'),
                                  (boxCtx) => ProfileSubpage(
                                    title: s('about'),
                                    strings: s,
                                    body: SingleChildScrollView(
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      child: SettingsAbout(strings: s),
                                    ),
                                  ),
                                );
                              },
                              child: Text(
                                '0.2.1 - ${s('about')}',
                                style: tgDesktopText(
                                  12,
                                  palette.secondaryText,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Future<void> _switchAccount(String id, Strings s) async {
    try {
      await widget.app.switchAccount(id);
      if (mounted) widget.onClose();
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    }
  }

  Widget _divider(Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: ColoredBox(color: color, child: const SizedBox(height: 0.5)),
  );
}

class _DrawerRow extends StatefulWidget {
  const _DrawerRow({
    required this.title,
    required this.ink,
    required this.leading,
    required this.onTap,
    this.trailing,
    this.selected = false,
  });

  final String title;
  final Color ink;
  final Widget leading;
  final Widget? trailing;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_DrawerRow> createState() => _DrawerRowState();
}

class _DrawerRowState extends State<_DrawerRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: TgMotion.of(context, TgMotion.hover),
        color: _hovered ? palette.rowHighlight : const Color(0x00000000),
        child: TgButton(
          onPressed: widget.onTap,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 11),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 24,
                child: Center(child: widget.leading),
              ),
              const SizedBox(width: 22),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tgDesktopText(
                    13.5,
                    widget.selected ? palette.accentText : widget.ink,
                  ),
                ),
              ),
              ?widget.trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _NightMoonPainter extends CustomPainter {
  const _NightMoonPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 22.0;
    canvas.save();
    canvas.scale(s, s);
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(13.6, 3.4)
      ..arcToPoint(
        const Offset(18.6, 14.3),
        radius: const Radius.circular(8.2),
        clockwise: false,
      )
      ..arcToPoint(
        const Offset(13.6, 3.4),
        radius: const Radius.circular(6.6),
        largeArc: true,
        clockwise: true,
      );
    canvas.drawPath(path, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_NightMoonPainter old) => old.color != color;
}
