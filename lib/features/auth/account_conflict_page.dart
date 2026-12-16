import 'package:flutter/widgets.dart';

import '../../core/account_vault.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import 'step_header.dart';

/// 桌面端同一账号重复打开第二个窗口时的引导页，遵循 Telegram 登录页居中排版与 Lottie 插画风格。
class AccountConflictPage extends StatelessWidget {
  const AccountConflictPage({
    required this.strings,
    required this.accounts,
    required this.lockedIds,
    required this.busy,
    required this.onSelectAccount,
    required this.onLoginNew,
    required this.onRecheck,
    this.conflictAccountId,
    super.key,
  });

  final Strings strings;
  final List<AccountProfile> accounts;
  final Set<String> lockedIds;
  final bool busy;
  final String? conflictAccountId;
  final ValueChanged<String> onSelectAccount;
  final VoidCallback onLoginNew;
  final VoidCallback onRecheck;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final others = [
      for (final acc in accounts)
        if (acc.id != conflictAccountId) acc,
    ];
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthStepHeader(
                  illustration: const AuthStepIllustration(
                    'utyan_change_number',
                    136,
                  ),
                  title: strings('accountAlreadyOpenTitle'),
                  titleGap: 14,
                  description: TextSpan(
                    text: strings('accountAlreadyOpenSubtitle'),
                  ),
                  descriptionGap: 10,
                ),
                const SizedBox(height: 24),
                if (others.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      strings('chooseOtherAccount'),
                      style: Tg.text(
                        13,
                        color: palette.accentText,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: palette.groupedSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: palette.divider,
                        width: 0.6,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < others.length; i++) ...[
                          if (i > 0)
                            Padding(
                              padding: const EdgeInsets.only(left: 68),
                              child: ColoredBox(
                                color: palette.divider,
                                child: const SizedBox(height: 0.5),
                              ),
                            ),
                          _AccountOptionRow(
                            profile: others[i],
                            locked: lockedIds.contains(others[i].id),
                            busy: busy,
                            strings: strings,
                            onTap: () => onSelectAccount(others[i].id),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                SizedBox(
                  height: 46,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: busy
                          ? palette.accentText.withValues(alpha: 0.55)
                          : palette.accentText,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: TgButton(
                      padding: EdgeInsets.zero,
                      radius: 10,
                      onPressed: busy ? null : onLoginNew,
                      child: Center(
                        child: Text(
                          strings('loginNewAccount'),
                          style: Tg.text(
                            15,
                            color: const Color(0xffffffff),
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Center(
                  child: TgTextButton(
                    strings('recheckAccountLock'),
                    textColor: palette.accentText,
                    onPressed: busy ? null : onRecheck,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountOptionRow extends StatelessWidget {
  const _AccountOptionRow({
    required this.profile,
    required this.locked,
    required this.busy,
    required this.strings,
    required this.onTap,
  });

  final AccountProfile profile;
  final bool locked;
  final bool busy;
  final Strings strings;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final disabled = locked || busy;
    return Opacity(
      opacity: locked ? 0.55 : 1.0,
      child: TgButton(
        onPressed: disabled ? null : onTap,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            TgAvatar(
              id: profile.id,
              name: profile.name,
              url: profile.avatarUrl,
              size: 42,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    profile.name.isNotEmpty ? profile.name : profile.id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(
                      15,
                      color: palette.primaryText,
                      weight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    locked
                        ? strings('accountRunningElsewhere')
                        : 'ID ${profile.id}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(12.5, color: palette.secondaryText),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
