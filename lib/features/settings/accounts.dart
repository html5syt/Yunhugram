import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/account_vault.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/desktop/desktop_box.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import '../auth/page.dart';
import 'card.dart';
import 'row.dart';

/// 复刻 Telegram `SettingsActivity` 列表内的账号切换区块，支持一键切号与添加账号。
class SettingsAccountsCard extends StatelessWidget {
  const SettingsAccountsCard({
    required this.app,
    required this.strings,
    super.key,
  });

  final AppController app;
  final Strings strings;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final others = [
      for (final account in app.accounts)
        if (account.id != app.activeAccountId) account,
    ];
    return SettingsSectionCard(
      header: strings('settingsAccounts'),
      children: [
        for (final account in others)
          _AccountRow(
            account: account,
            busy: app.changingAccount,
            onTap: () => _switchTo(context, account.id),
          ),
        SettingsRow(
          title: strings('addAccount'),
          leading: SizedBox.square(
            dimension: 28,
            child: Center(
              child: TgIcon(
                'poll_add_plus',
                size: 22,
                color: palette.accentText,
              ),
            ),
          ),
          onTap: app.changingAccount || app.client == null
              ? null
              : () => openAddAccountPage(context, app),
        ),
      ],
    );
  }

  Future<void> _switchTo(BuildContext context, String id) async {
    final generation = app.generation;
    try {
      await app.switchAccount(id);
    } on ClientError catch (error) {
      if (context.mounted && generation == app.generation) {
        await noticeTg(context, strings, error.message);
      }
    }
  }
}

/// 打开可取消的登录页，用于添加新的云湖账号。
Future<void> openAddAccountPage(BuildContext context, AppController app) async {
  final client = app.client;
  if (client == null) return;
  await pushTgAdaptivePage<void>(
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
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.account,
    required this.busy,
    required this.onTap,
  });

  final AccountProfile account;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final name = account.name.isEmpty ? account.id : account.name;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: TgButton(
        onPressed: busy ? null : onTap,
        padding: const EdgeInsetsDirectional.fromSTEB(
          18,
          4,
          12,
          4,
        ).resolve(Directionality.of(context)),
        child: Row(
          children: [
            TgAvatar(
              id: account.id,
              name: name,
              url: account.avatarUrl,
              size: 28,
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Tg.text(
                  15,
                  color: palette.primaryText,
                  weight: FontWeight.w500,
                ),
              ),
            ),
            if (busy)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: TgProgress(size: 18),
              )
            else
              TgIcon(
                'msg_arrowright',
                size: 24,
                color: palette.secondaryText,
              ),
          ],
        ),
      ),
    );
  }
}
