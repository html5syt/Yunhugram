import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// 统一全平台中英文字体栈：Windows 统一采用 Microsoft YaHei UI 确保中英文尺寸、基线与字重完全一致；
/// 其他平台沿用 Telegram 字体并补全对应系统的中文字体回退。
TextStyle tgPlatformFont(String? family) {
  switch (defaultTargetPlatform) {
    case TargetPlatform.windows:
      return const TextStyle(
        fontFamily: 'Microsoft YaHei UI',
        fontFamilyFallback: ['Microsoft YaHei', 'Segoe UI', 'Segoe UI Emoji'],
      );
    case TargetPlatform.macOS:
    case TargetPlatform.iOS:
      return TextStyle(
        fontFamily: family ?? '.SF Pro Text',
        fontFamilyFallback: const [
          'PingFang SC',
          '.SF Pro Text',
          'Helvetica Neue',
          'Apple Color Emoji',
        ],
      );
    default:
      return TextStyle(
        fontFamily: family ?? 'TelegramDesktop',
        fontFamilyFallback: const [
          'Noto Sans CJK SC',
          'Noto Sans SC',
          'Roboto',
          'sans-serif',
        ],
      );
  }
}

/// 在 Windows 上收拢中文字重，避免普通菜单与列表标签被直接加粗成 700 黑体。
FontWeight tgNormalizeWeight(FontWeight weight, {bool desktop = false}) {
  if (defaultTargetPlatform == TargetPlatform.windows && desktop) {
    if (weight == FontWeight.w500) return FontWeight.w400;
  }
  return weight;
}
