import 'package:flutter/painting.dart';

import '../typography.dart';

/// 桌面统一文字样式：Windows 统一采用 Microsoft YaHei UI 保持中英文基线和字重一致，非 Windows 沿用 Open Sans + 中文回退。
TextStyle tgDesktopText(
  double size,
  Color color, {
  bool semibold = false,
  FontWeight? weight,
  double? height,
}) => tgPlatformFont('TelegramDesktop').copyWith(
  fontSize: size,
  fontWeight: tgNormalizeWeight(
    weight ?? (semibold ? FontWeight.w600 : FontWeight.w400),
    desktop: true,
  ),
  color: color,
  height: height,
  decoration: TextDecoration.none,
);
