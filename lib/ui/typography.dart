import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Windows 使用同一套系统字体绘制中文与拉丁字符。
TextStyle tgPlatformFont(String? family) =>
    defaultTargetPlatform == TargetPlatform.windows
    ? const TextStyle(
        fontFamily: 'Microsoft YaHei UI',
        fontFamilyFallback: ['Microsoft YaHei', 'Segoe UI'],
      )
    : TextStyle(fontFamily: family);
