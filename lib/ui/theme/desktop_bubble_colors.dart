part of 'theme.dart';

typedef TgDesktopBubbleColors = ({TgBubbleColors bubble, Color shadow});

/// 桌面气泡按原版的收发色表取色，不采样聊天壁纸。
extension TgDesktopBubblePalette on TgPalette {
  TgDesktopBubbleColors desktopBubbles(bool outgoing) {
    if (!outgoing) {
      return brightness == Brightness.dark ? _inNight : _inDay;
    }
    final isClassic = accentText ==
        (brightness == Brightness.dark
            ? TgTheme.night.accentText
            : TgTheme.day.accentText);
    if (isClassic) {
      return brightness == Brightness.dark ? _outNight : _outDay;
    }
    final dark = brightness == Brightness.dark;
    final accentHsl = HSLColor.fromColor(accentText);
    final fill = dark
        ? HSLColor.fromAHSL(
            1.0,
            accentHsl.hue,
            accentHsl.saturation.clamp(0.35, 0.62),
            0.30,
          ).toColor()
        : HSLColor.fromAHSL(
            1.0,
            accentHsl.hue,
            accentHsl.saturation.clamp(0.45, 0.78),
            0.91,
          ).toColor();
    final time = dark
        ? HSLColor.fromAHSL(
            1.0,
            accentHsl.hue,
            accentHsl.saturation.clamp(0.32, 0.58),
            0.66,
          ).toColor()
        : HSLColor.fromAHSL(
            1.0,
            accentHsl.hue,
            accentHsl.saturation.clamp(0.38, 0.65),
            0.46,
          ).toColor();
    return (
      bubble: (
        fill: fill,
        text: dark ? const Color(0xffe4ecf2) : const Color(0xff000000),
        time: time,
        gradient: null,
      ),
      shadow: dark
          ? const Color(0x00000000)
          : fill.withValues(alpha: 0.14),
    );
  }

  Color desktopSenderColor(String id) {
    final colors = brightness == Brightness.dark ? _senderNight : _senderDay;
    // 云湖没有 Telegram 账号颜色字段，按账号编号固定使用一组原版颜色。
    final key =
        int.tryParse(id) ??
        id.codeUnits.fold<int>(0, (a, b) => (31 * a + b) & 0x7fffffff);
    return Color(colors[key.abs() % colors.length]);
  }
}

const TgDesktopBubbleColors _inDay = (
  bubble: (
    fill: Color(0xffffffff),
    text: Color(0xff000000),
    time: Color(0xffa0acb6),
    gradient: null,
  ),
  shadow: Color(0x29748ea2),
);
const TgDesktopBubbleColors _outDay = (
  bubble: (
    fill: Color(0xffeffdde),
    text: Color(0xff000000),
    time: Color(0xff6db566),
    gradient: null,
  ),
  shadow: Color(0x1d3ac346),
);
const TgDesktopBubbleColors _inNight = (
  bubble: (
    fill: Color(0xff182533),
    text: Color(0xfff5f5f5),
    time: Color(0xff6d7f8f),
    gradient: null,
  ),
  shadow: Color(0x00748ea2),
);
const TgDesktopBubbleColors _outNight = (
  bubble: (
    fill: Color(0xff2b5278),
    text: Color(0xffe4ecf2),
    time: Color(0xff7da8d3),
    gradient: null,
  ),
  shadow: Color(0x00000000),
);
const _senderDay = [
  0xffc03d33,
  0xff4fad2d,
  0xffd09306,
  0xff168acd,
  0xff8544d6,
  0xffcd4073,
  0xff2996ad,
];
const _senderNight = [
  0xfffb6169,
  0xff85de85,
  0xfff3bc5c,
  0xff65bdf3,
  0xffb48bf2,
  0xffff5694,
  0xff62d4e3,
];
