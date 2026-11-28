import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';

import '../../l10n/strings.dart';
import '../../ui/glass_actions.dart';
import '../../ui/theme.dart';

/// 资料页的扫码与账号操作。标题由滚动中的资料页头绘制。
class ProfileBar extends StatelessWidget {
  const ProfileBar({
    required this.strings,
    required this.onScan,
    required this.onSettings,
    required this.onMenu,
    super.key,
  });

  static const _trailingCount = 2;
  static double get titleInset =>
      TgGlassActions.widthFor(_trailingCount) + TgGlassActions.outerInset + 12;

  final Strings strings;
  final VoidCallback onScan, onSettings;
  final ValueChanged<BuildContext> onMenu;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: Tg.barHeight,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TgGlassActions.outerInset,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TgGlassActions(
            actions: [
              TgGlassAction(
                key: const ValueKey('profile_qr'),
                label: strings('qr'),
                onPressed: onScan,
                icon: const VectorGraphic(
                  loader: AssetBytesLoader(
                    'assets/telegram/outline_header_qr_24.vec',
                  ),
                  width: 24,
                  height: 24,
                  colorFilter: ColorFilter.mode(Tg.foreground, BlendMode.srcIn),
                ),
              ),
            ],
          ),
          TgGlassActions(
            actions: [
              TgGlassAction(
                key: const ValueKey('settings'),
                label: strings('settings'),
                onPressed: onSettings,
                icon: const TgIcon('msg_settings'),
              ),
              Builder(
                builder: (anchor) => TgGlassAction(
                  key: const ValueKey('more'),
                  label: strings('more'),
                  onPressed: () => onMenu(anchor),
                  icon: const TgIcon('ic_ab_other'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
