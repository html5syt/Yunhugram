import 'package:flutter/painting.dart';

/// 桌面版 Telegram 共用原版 Open Sans 字体。
TextStyle tgDesktopText(double size, Color color, {bool semibold = false}) =>
    TextStyle(
      fontFamily: 'TelegramDesktop',
      fontSize: size,
      fontWeight: semibold ? FontWeight.w600 : FontWeight.normal,
      color: color,
    );
