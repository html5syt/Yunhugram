import 'package:flutter/widgets.dart';

import '../../ui/desktop/desktop_icon_button.dart';
import '../../ui/controls/peer_heading.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';

/// 主窗口单栏时显示头像和返回键，双栏时只绘制标题。
class ChatDesktopHeader extends StatelessWidget {
  const ChatDesktopHeader({
    required this.peer,
    required this.backLabel,
    this.onBack,
    this.onInfo,
    super.key,
  });

  static const height = TgDesktopHistoryGeometry.height;

  final Peer peer;
  final String backLabel;
  final VoidCallback? onBack, onInfo;

  Widget _clickable(Widget child) => onInfo == null
      ? child
      : Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onInfo,
            child: child,
          ),
        );

  @override
  Widget build(BuildContext context) {
    final colors = TgTheme.of(context).desktopHeader;
    final back = onBack;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _clickable(
            TgPeerHeading(
              id: peer.key,
              title: peer.title,
              avatar: peer.avatar,
              style: back == null
                  ? TgPeerHeadingStyle.desktopSplit
                  : TgPeerHeadingStyle.desktopSingle,
            ),
          ),
          if (back != null)
            PositionedDirectional(
              top: 0,
              bottom: 0,
              start: 0,
              width: TgDesktopHistoryGeometry.backWidth,
              child: TgDesktopIconButton(
                label: backLabel,
                onTap: back,
                icon: const AssetImage('assets/telegram/info_back.png'),
                iconBounds: const Rect.fromLTWH(11, 11, 32, 32),
                pressBounds: const Rect.fromLTWH(6, 6, 42, 42),
                color: colors.back,
                hoverColor: colors.backHover,
                pressColor: colors.backPressed,
              ),
            ),
        ],
      ),
    );
  }
}
