import 'package:flutter/widgets.dart';

import '../../ui/glass/glass_back_button.dart';
import '../../ui/glass/glass_surface.dart';
import '../../ui/controls/peer_heading.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';

/// 安卓聊天顶栏的两个独立玻璃面，标题区域不拦截历史滚动。
class ChatAndroidHeader extends StatelessWidget {
  const ChatAndroidHeader({
    required this.height,
    required this.peer,
    required this.backLabel,
    this.onBack,
    this.onInfo,
    super.key,
  });

  final double height;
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
    const pill = TgGlassBackButton.diameter;
    final colors = TgTheme.of(context).chat.header;
    final back = onBack;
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
                    avatar: peer.avatar,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}
