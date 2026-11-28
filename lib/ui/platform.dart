import 'package:flutter/foundation.dart';

/// 桌面窗口使用 Telegram Desktop 的尺寸和素材。
bool get tgUsesDesktopUi => switch (defaultTargetPlatform) {
  TargetPlatform.windows ||
  TargetPlatform.linux ||
  TargetPlatform.macOS => true,
  _ => false,
};
