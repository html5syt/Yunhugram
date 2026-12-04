import 'package:flutter/widgets.dart';

import '../../core/account_vault.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/theme/theme.dart';

/// 复刻 Telegram `SettingsActivity` 顶部居中头像、昵称与滚动收起动效。
class SettingsProfileHeader extends StatelessWidget {
  const SettingsProfileHeader({
    required this.account,
    required this.strings,
    required this.scroll,
    super.key,
  });

  static const double height = 188;

  final AccountProfile account;
  final Strings strings;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final name = account.name.isEmpty ? account.id : account.name;
    final subtitle = '${strings('cloudId')} ${account.id}';
    return AnimatedBuilder(
      animation: scroll,
      builder: (context, _) {
        final offset = scroll.hasClients ? scroll.offset.clamp(0.0, 120.0) : 0.0;
        final t = (1.0 - offset / 96.0).clamp(0.0, 1.0);
        final scale = 0.65 + 0.35 * t;
        return SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 16, 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Opacity(
                  opacity: t,
                  child: Transform.scale(
                    scale: scale,
                    alignment: Alignment.bottomCenter,
                    child: TgAvatar(
                      id: account.id,
                      name: name,
                      url: account.avatarUrl,
                      size: 90,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Tg.text(
                    22,
                    color: palette.primaryText,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Tg.text(13, color: palette.secondaryText),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
