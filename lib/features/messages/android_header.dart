import 'package:flutter/widgets.dart';

import '../../ui/controls/peer_heading.dart';
import '../../ui/glass/glass_action.dart';
import '../../ui/glass/glass_back_button.dart';
import '../../ui/glass/glass_surface.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';

/// 安卓聊天顶栏的独立玻璃面，支持副标题显示与右侧玻璃搜索键。
class ChatAndroidHeader extends StatelessWidget {
  const ChatAndroidHeader({
    required this.height,
    required this.peer,
    required this.backLabel,
    this.subtitle = '',
    this.searchLabel = '',
    this.onBack,
    this.onInfo,
    this.onSearch,
    super.key,
  });

  final double height;
  final Peer peer;
  final String backLabel, subtitle, searchLabel;
  final VoidCallback? onBack, onInfo, onSearch;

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
                  TgPeerHeading(
                    id: peer.key,
                    title: peer.title,
                    subtitle: subtitle,
                    avatar: peer.avatar,
                  ),
                ),
              ),
            ),
          ),
          if (search != null) ...[
            const SizedBox(width: 6),
            SizedBox(
              width: pill,
              height: pill,
              child: TgGlassAction(
                icon: 'msg_search',
                label: searchLabel,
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
