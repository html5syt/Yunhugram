import 'package:flutter/widgets.dart';

/// 应用级界面与聊天偏好，向下传递到消息气泡、输入栏与媒体控件，改动后即时生效。
class TgPreferencesData {
  const TgPreferencesData({
    this.messageTextSize = 16.0,
    this.bubbleRadius = 16.0,
    this.sendWithEnter = true,
    this.inAppSounds = true,
    this.inAppPreview = true,
    this.desktopNotifications = true,
    this.reduceAnimations = false,
    this.autoPlayMedia = true,
  });

  final double messageTextSize;
  final double bubbleRadius;
  final bool sendWithEnter;
  final bool inAppSounds;
  final bool inAppPreview;
  final bool desktopNotifications;
  final bool reduceAnimations;
  final bool autoPlayMedia;

  @override
  bool operator ==(Object other) =>
      other is TgPreferencesData &&
      messageTextSize == other.messageTextSize &&
      bubbleRadius == other.bubbleRadius &&
      sendWithEnter == other.sendWithEnter &&
      inAppSounds == other.inAppSounds &&
      inAppPreview == other.inAppPreview &&
      desktopNotifications == other.desktopNotifications &&
      reduceAnimations == other.reduceAnimations &&
      autoPlayMedia == other.autoPlayMedia;

  @override
  int get hashCode => Object.hash(
    messageTextSize,
    bubbleRadius,
    sendWithEnter,
    inAppSounds,
    inAppPreview,
    desktopNotifications,
    reduceAnimations,
    autoPlayMedia,
  );
}

/// 向下共享聊天字号、气泡圆角与快捷键偏好；无祖先时回退到 Telegram 默认值。
class TgPreferences extends InheritedWidget {
  const TgPreferences({
    required this.data,
    required super.child,
    super.key,
  });

  final TgPreferencesData data;

  static TgPreferencesData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TgPreferences>()?.data ??
      const TgPreferencesData();

  @override
  bool updateShouldNotify(TgPreferences oldWidget) => data != oldWidget.data;
}
