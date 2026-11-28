import 'package:flutter/painting.dart';

import '../typography.dart';

/// 桌面文字在非 Windows 平台沿用原版 Open Sans。
TextStyle tgDesktopText(double size, Color color, {bool semibold = false}) =>
    tgPlatformFont('TelegramDesktop').copyWith(
      fontSize: size,
      fontWeight: semibold ? FontWeight.w600 : FontWeight.normal,
      color: color,
    );
