import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// 界面模式严格按窗口方向区分：横屏（宽 > 高）采用 Telegram Desktop 界面，
/// 竖屏（高 >= 宽）采用 Telegram Android 移动端界面，二者完全分离不混用。
bool tgIsDesktopLayout(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width > size.height;
}

/// 宿主机是否为桌面操作系统，仅用于区分系统文件选择器等原生能力，不决定界面形态。
bool get tgIsDesktopHost => switch (defaultTargetPlatform) {
  TargetPlatform.windows ||
  TargetPlatform.linux ||
  TargetPlatform.macOS => true,
  _ => false,
};
