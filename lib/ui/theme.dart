import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 颜色和尺寸参考 Android 版 Telegram 的 `ThemeColors`、`DialogCell` 和 `UserCell`。
abstract final class Tg {
  static const background = Color(0xffffffff);
  static const windowGray = Color(0xfff1f1f3);
  static const foreground = Color(0xff1a1d21);
  static const blue = Color(0xff229af0);
  static const blueText = Color(0xff298acf);
  static const muted = Color(0xff75787a);
  static const date = Color(0xff848688);
  static const divider = Color(0xffd9d9d9);
  static const grouped = Color(0xfff0f0f0);
  static const danger = Color(0xffcf3030);
  static const barHeight = 56.0;
  static const systemBars = SystemUiOverlayStyle(
    statusBarColor: background,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: background,
    systemNavigationBarIconBrightness: Brightness.dark,
  );
  static const unreadMuted = Color(0xffbec3c7);
  static const selected = Color(0xffe7f3ff);
  static const avatarSize = 54.0;
  static const duration = Duration(milliseconds: 180);
  static TextStyle text(
    double size, {
    Color color = foreground,
    FontWeight weight = FontWeight.normal,
  }) => TextStyle(
    fontSize: size,
    color: color,
    fontWeight: weight,
    fontFamily: weight == FontWeight.w500 ? 'TelegramMedium' : null,
    decoration: TextDecoration.none,
  );
}

/// 显示 Telegram 原始图标。可按主题着色，不改变图案。
class TgIcon extends StatelessWidget {
  const TgIcon(
    this.name, {
    this.size = 24,
    this.color = Tg.foreground,
    super.key,
  });
  final String name;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/telegram/$name.webp',
    width: size,
    height: size,
    color: color,
    colorBlendMode: BlendMode.srcIn,
    excludeFromSemantics: true,
  );
}
