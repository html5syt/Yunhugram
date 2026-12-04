import 'package:flutter/widgets.dart';

import 'wallpaper/wallpaper_edge.dart';
import 'wallpaper/wallpaper_edge_fade.dart';

/// 在聊天壁纸内绘制输入区渐隐，输入栏下方避开系统导航区。
class ChatInputEdge extends StatelessWidget {
  const ChatInputEdge({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => ChatWallpaperEdge(
    edge: WallpaperFadeEdge.bottom,
    child: Padding(
      padding: EdgeInsets.only(
        top: 7,
        bottom: MediaQuery.paddingOf(context).bottom,
      ),
      child: child,
    ),
  );
}
