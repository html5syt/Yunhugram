import 'package:flutter/widgets.dart';
import '../../app/controller.dart';
import '../../core/account_vault.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/menu.dart';
import '../../ui/page_route.dart';
import '../../ui/progress.dart';
import '../../ui/theme.dart';
import '../auth/page.dart';

/// 按原版账号菜单显示头像，当前账号用描边标记。
class SettingsAccountSelector extends StatelessWidget {
  const SettingsAccountSelector({
    required this.app,
    required this.strings,
    super.key,
  });
  final AppController app;
  final Strings strings;

  @override
  Widget build(BuildContext context) {
    final current = app.accounts
        .where((a) => a.id == app.activeAccountId)
        .firstOrNull;
    if (current == null) return const SizedBox.shrink();
    final palette = TgTheme.of(context);
    return SizedBox(
      height: Tg.barHeight,
      width: 48,
      child: TgButton(
        label: strings('switchAccount'),
        padding: EdgeInsets.zero,
        highlightColor: palette.bar.selector,
        onPressed: app.changingAccount ? null : () => _open(context),
        child: Center(
          child: app.changingAccount
              ? const TgProgress(size: 18)
              : _AccountAvatar(current, size: 28),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final generation = app.generation;
    final accounts = app.accounts.toList(growable: false);
    final action = await showTgMenu(
      context,
      [
        TgMenuItem('add', strings('addAccount'), 'msg_addbot'),
        for (final (index, account) in accounts.indexed)
          TgMenuItem(
            'account:${account.id}',
            account.name.isEmpty ? account.id : account.name,
            '',
            leading: _AccountAvatar(
              account,
              selected: account.id == app.activeAccountId,
            ),
            selected: account.id == app.activeAccountId,
            groupStart: index == 0,
          ),
      ],
      label: strings('switchAccount'),
      minimumWidth: 230,
    );
    if (action == null || !context.mounted || generation != app.generation) {
      return;
    }
    if (action == 'add') {
      final client = app.client!;
      await pushTgPage<void>(
        context,
        (_) => ListenableBuilder(
          listenable: app,
          builder: (context, _) => ColoredBox(
            color: TgTheme.of(context).surface,
            child: AuthPage(
              client: client,
              strings: Strings(app.locale),
              onAuthenticated: app.authenticated,
              onLanguage: app.toggleLanguage,
              canCancel: true,
            ),
          ),
        ),
      );
      return;
    }
    try {
      await app.switchAccount(action.substring('account:'.length));
    } on ClientError catch (e) {
      if (context.mounted && generation == app.generation) {
        await noticeTg(context, strings, e.message);
      }
    }
  }
}

class _AccountAvatar extends StatelessWidget {
  const _AccountAvatar(this.profile, {this.size = 34, this.selected = false});
  final AccountProfile profile;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      foregroundPainter: selected
          ? _ActiveRing(TgTheme.of(context).accentText)
          : null,
      child: Center(
        child: TgAvatar(
          id: profile.id,
          name: profile.name,
          url: profile.avatarUrl,
          size: selected
              ? 32 * .833
              : size == 34
              ? 32
              : size,
        ),
      ),
    ),
  );
}

class _ActiveRing extends CustomPainter {
  const _ActiveRing(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawCircle(
    size.center(Offset.zero),
    16,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.33,
  );
  @override
  bool shouldRepaint(_ActiveRing oldDelegate) => color != oldDelegate.color;
}
