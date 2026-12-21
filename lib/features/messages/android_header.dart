import 'package:flutter/widgets.dart';

import '../../ui/controls/peer_heading.dart';
import '../../ui/glass/glass_action.dart';
import '../../ui/glass/glass_back_button.dart';
import '../../ui/glass/glass_surface.dart';
import '../../ui/avatar.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';

/// 安卓聊天顶栏的独立玻璃面，对应 Telegram Android 顶栏：左侧返回、中间会话胶囊与右侧更多菜单。
class ChatAndroidHeader extends StatelessWidget {
  const ChatAndroidHeader({
    required this.height,
    required this.peer,
    required this.backLabel,
    this.subtitle = '',
    this.moreLabel = '',
    this.onBack,
    this.onInfo,
    this.onMore,
    this.onSearch,
    super.key,
  });

  final double height;
  final Peer peer;
  final String backLabel, subtitle, moreLabel;
  final VoidCallback? onBack, onInfo, onSearch;
  final ValueChanged<BuildContext>? onMore;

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
    const pill = TgGlassBackButton.diameter;
    final palette = TgTheme.of(context);
    final colors = palette.chat.header;
    final back = onBack;
    final more = onMore;
    final search = onSearch;
    return SizedBox(
      height: height,
      child: Row(
        textDirection: TextDirection.ltr,
        children: [
          if (back != null)
            SizedBox(
              width: 54,
              height: height,
              child: TgGlassBackButton(
                label: backLabel,
                onTap: back,
                colors: colors,
              ),
            ),
          SizedBox(width: back == null ? 6 : 4),
          Expanded(
            child: SizedBox(
              height: pill,
              child: TgGlassSurface(
                radius: pill / 2,
                rimWidth: .55,
                colors: colors,
                solid: TgGlassSurface.prefersSolidOf(context),
                child: _clickable(
                  Stack(
                    fit: StackFit.expand,
                    children: [
                      TgPeerHeading(
                        id: peer.key,
                        title: peer.title,
                        subtitle: subtitle,
                        avatar: peer.avatar,
                        drawAvatar: false,
                      ),
                      PositionedDirectional(
                        start: 4,
                        top: 4,
                        width: 36,
                        height: 36,
                        child: IgnorePointer(
                          child: Hero(
                            tag: 'peer_profile_avatar_${peer.id}',
                            child: TgAvatar(
                              id: peer.id,
                              name: peer.title,
                              url: peer.avatar,
                              size: 36,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (more != null) ...[
            const SizedBox(width: 6),
            SizedBox(
              width: pill,
              height: pill,
              child: Builder(
                builder: (anchor) => TgGlassAction(
                  icon: 'ic_ab_other',
                  iconColor: palette.bar.icon,
                  label: moreLabel,
                  onTap: () => more(anchor),
                  colors: colors,
                ),
              ),
            ),
          ] else if (search != null) ...[
            const SizedBox(width: 6),
            SizedBox(
              width: pill,
              height: pill,
              child: TgGlassAction(
                icon: 'msg_search',
                iconColor: palette.bar.icon,
                label: moreLabel,
                onTap: search,
                colors: colors,
              ),
            ),
          ],
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}
