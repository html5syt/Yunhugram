/// 桌面版消息、日期和头像区域共用的横向尺寸。
abstract final class TgDesktopChatMetrics {
  static const messageMaxWidth = 430.0;
  static const avatarSkip = 40.0;
  static const avatarLeft = 14.0;
  static const avatarSize = 33.0;
  static const messageLeft = 16.0;
  static const wideThreshold = 880.0;
  static const wideLane = messageMaxWidth + 2 * (avatarSkip + messageLeft);
  static const messageBottom = 2.0;

  static bool usesAvatar(
    double width, {
    required bool group,
    required bool outgoing,
    bool alignLeftWide = false,
  }) => (alignLeftWide && width >= wideThreshold) || (group && !outgoing);

  static double messageTop(bool attached) => attached ? 0 : 6;
}
