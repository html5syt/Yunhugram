import 'package:flutter/widgets.dart';
import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/action_row.dart';
import '../../ui/avatar.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';

/// 显示当前账号的资料。扫码入口暂不打开相机。
class ProfileView extends StatelessWidget {
  const ProfileView({
    required this.app,
    required this.strings,
    this.bottomPadding = 0,
    super.key,
  });
  final AppController app;
  final Strings strings;
  final double bottomPadding;
  @override
  Widget build(BuildContext context) {
    final user = app.user!;
    return ListView(
      padding: EdgeInsets.only(bottom: bottomPadding),
      children: [
        // 待实现：按 `ProfileActivity` 在滚动时收起头像区并切换顶栏。
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            children: [
              TgAvatar(
                id: user['id'] as String,
                name: user['name'] as String,
                url: user['avatarUrl'] as String,
                size: 138,
              ),
              const SizedBox(height: 12),
              Text(
                user['name'] as String,
                textAlign: TextAlign.center,
                style: Tg.text(17.5 * 1.12, weight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                '${strings('cloudId')}: ${user['id']}',
                textAlign: TextAlign.center,
                style: Tg.text(14, color: Tg.muted),
              ),
            ],
          ),
        ),
        if ((user['phone'] as String).isNotEmpty)
          TgActionRow(
            title: '${strings('phone')}: ${user['phone']}',
            onTap: null,
          ),
        if ((user['email'] as String).isNotEmpty)
          TgActionRow(
            title: '${strings('email')}: ${user['email']}',
            onTap: null,
          ),
        const SizedBox(height: 16),
        // 扫码尚未实现。点击入口只提示当前状态。
        TgActionRow(
          title: strings('qr'),
          icon: 'msg_qrcode',
          onTap: () => noticeTg(context, strings, strings('notReady')),
        ),
      ],
    );
  }
}
