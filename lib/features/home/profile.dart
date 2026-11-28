import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/detail_row.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'profile_bar.dart';
import 'profile_header.dart';

/// 显示当前账号的资料和可收起的页头。
class ProfileView extends StatefulWidget {
  const ProfileView({
    required this.app,
    required this.strings,
    required this.onSettings,
    required this.onMenu,
    this.bottomPadding = 0,
    super.key,
  });

  final AppController app;
  final Strings strings;
  final VoidCallback onSettings;
  final ValueChanged<BuildContext> onMenu;
  final double bottomPadding;

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.app.user!;
    final strings = widget.strings;
    final id = user['id'] as String;
    final phone = user['phone'] as String;
    final email = user['email'] as String;
    return ColoredBox(
      color: Tg.windowGray,
      child: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => ListView(
              key: const PageStorageKey('profile'),
              controller: _scroll,
              padding: EdgeInsets.zero,
              children: [
                const SizedBox(
                  height: Tg.barHeight + ProfileHeader.foldDistance,
                ),
                // 资料不满一屏时，也保留收起页头所需的滚动距离。
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: math.max(
                      0,
                      constraints.maxHeight - Tg.barHeight,
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.only(bottom: widget.bottomPadding),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (phone.isNotEmpty)
                          TgDetailRow(
                            value: phone,
                            label: strings('phone'),
                            divider: email.isNotEmpty,
                          ),
                        if (email.isNotEmpty)
                          TgDetailRow(value: email, label: strings('email')),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          ProfileHeader(
            key: const ValueKey('profile_header'),
            scroll: _scroll,
            id: id,
            name: user['name'] as String,
            subtitle: '${strings('cloudId')}: $id',
            avatarUrl: user['avatarUrl'] as String,
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: ProfileBar(
              strings: strings,
              // 扫码暂未开放，点击只提示当前状态，不打开相机。
              onScan: () => noticeTg(context, strings, strings('notReady')),
              onSettings: widget.onSettings,
              onMenu: widget.onMenu,
            ),
          ),
        ],
      ),
    );
  }
}
