import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/dialogs.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import '../settings/accounts.dart';

/// 复刻 Telegram Desktop 左侧滑出主菜单抽屉（274 像素宽、134 像素抬头与多账号折叠切换）。
Future<void> showDesktopMainDrawer({
  required BuildContext context,
  required AppController app,
  required Strings strings,
  required int activeTab,
  required ValueChanged<int> onSelectTab,
  required VoidCallback onOpenSettings,
  required VoidCallback onOpenQr,
  required VoidCallback onCreateGroup,
  required VoidCallback onCreateBot,
}) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: strings('cancel'),
    barrierColor: const Color(0x66000000),
    transitionDuration: reduced
        ? Duration.zero
        : const Duration(milliseconds: 220),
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
      onCreateBot: () {
        Navigator.pop(dialogContext);
        onCreateBot();
      },
    ),
    transitionBuilder: (_, animation, _, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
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
    required this.onCreateBot,
  });

  final AppController app;
  final Strings strings;
  final int activeTab;
  final VoidCallback onClose, onOpenSettings, onOpenQr, onCreateGroup, onCreateBot;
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
      final coverBg = dark ? const Color(0xff276899) : const Color(0xff419fd9);
      final surface = dark ? const Color(0xff17212b) : const Color(0xffffffff);
      final ink = dark ? const Color(0xfff5f5f5) : const Color(0xff000000);
      final subInk = dark ? const Color(0xff7f91a4) : const Color(0xddffffff);
      final iconColor = dark ? const Color(0xff7f91a4) : const Color(0xff707579);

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
                    // 134 像素主菜单抬头：头像、昵称与账号展开开关。
                    GestureDetector(
                      onTap: () =>
                          setState(() => _accountsOpen = !_accountsOpen),
                      child: ColoredBox(
                        color: coverBg,
                        child: SizedBox(
                          height: 134,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(22, 18, 16, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    TgAvatar(
                                      id: id,
                                      name: name.isEmpty ? id : name,
                                      url: avatar,
                                      size: 52,
                                    ),
                                    TgButton(
                                      label: s('profileQr'),
                                      padding: const EdgeInsets.all(6),
                                      onPressed: widget.onOpenQr,
                                      child: TgIcon(
                                        'msg_qr_scan',
                                        size: 20,
                                        color: const Color(0xffffffff),
                                      ),
                                    ),
                                  ],
                                ),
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
                                              const Color(0xffffffff),
                                              semibold: true,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${s('cloudId')} $id',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: tgDesktopText(12, subInk),
                                          ),
                                        ],
                                      ),
                                    ),
                                    AnimatedRotation(
                                      turns: _accountsOpen ? 0.5 : 0,
                                      duration: const Duration(
                                        milliseconds: 180,
                                      ),
                                      child: Image.asset(
                                        'assets/telegram/expand_arrow_small.png',
                                        width: 16,
                                        height: 16,
                                        color: const Color(0xffffffff),
                                        excludeFromSemantics: true,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        children: [
                          AnimatedSize(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            child: !_accountsOpen
                                ? const SizedBox.shrink()
                                : Column(
                                    children: [
                                      for (final account in widget.app.accounts)
                                        if (account.id !=
                                            widget.app.activeAccountId)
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
                                            onTap: () =>
                                                _switchAccount(account.id, s),
                                          ),
                                      _DrawerRow(
                                        title: s('addAccount'),
                                        ink: ink,
                                        leading: TgIcon(
                                          'poll_add_plus',
                                          size: 22,
                                          color: iconColor,
                                        ),
                                        onTap: () {
                                          widget.onClose();
                                          openAddAccountPage(
                                            context,
                                            widget.app,
                                          );
                                        },
                                      ),
                                      _divider(palette.divider),
                                    ],
                                  ),
                          ),
                          _DrawerRow(
                            title: s('profile'),
                            ink: ink,
                            selected: widget.activeTab == 4,
                            leading: TgIcon(
                              'msg_contact_add',
                              size: 22,
                              color: iconColor,
                            ),
                            onTap: () => widget.onSelectTab(4),
                          ),
                          _DrawerRow(
                            title: s('contacts'),
                            ink: ink,
                            selected: widget.activeTab == 1,
                            leading: TgIcon(
                              'msg_contacts',
                              size: 22,
                              color: iconColor,
                            ),
                            onTap: () => widget.onSelectTab(1),
                          ),
                          _DrawerRow(
                            title: s('createGroup'),
                            ink: ink,
                            leading: TgIcon(
                              'msg_groups',
                              size: 22,
                              color: iconColor,
                            ),
                            onTap: widget.onCreateGroup,
                          ),
                          _DrawerRow(
                            title: s('createBot'),
                            ink: ink,
                            leading: TgIcon(
                              'msg_addbot',
                              size: 22,
                              color: iconColor,
                            ),
                            onTap: widget.onCreateBot,
                          ),
                          _DrawerRow(
                            title: s('community'),
                            ink: ink,
                            selected: widget.activeTab == 2,
                            leading: TgIcon(
                              'msg_gallery',
                              size: 22,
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
                              size: 22,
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
                              size: 22,
                              color: iconColor,
                            ),
                            onTap: widget.onOpenSettings,
                          ),
                          _DrawerRow(
                            title: s('nightMode'),
                            ink: ink,
                            leading: CustomPaint(
                              size: const Size.square(22),
                              painter: _NightMoonPainter(iconColor),
                            ),
                            trailing: TgSwitchMark(checked: dark),
                            onTap: () => widget.app.setTheme(
                              dark ? AppTheme.day : AppTheme.night,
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
      if (mounted) await noticeTg(context, s, e.message);
    }
  }

  Widget _divider(Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: ColoredBox(color: color, child: const SizedBox(height: 0.5)),
  );
}

class _DrawerRow extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return TgButton(
      onPressed: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
      child: Row(
        children: [
          SizedBox.square(dimension: 24, child: Center(child: leading)),
          const SizedBox(width: 24),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tgDesktopText(
                14,
                selected ? palette.accentText : ink,
                semibold: true,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _NightMoonPainter extends CustomPainter {
  const _NightMoonPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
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
  }

  @override
  bool shouldRepaint(_NightMoonPainter old) => old.color != color;
}
