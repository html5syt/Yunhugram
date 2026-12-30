import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../typography.dart';

part 'accent_palette.dart';
part 'chat_colors.dart';
part 'desktop_bubble_colors.dart';
part 'palettes.dart';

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
    String? fontFamily,
  }) =>
      tgPlatformFont(
        fontFamily ?? (weight == FontWeight.w500 ? 'TelegramMedium' : 'TelegramDesktop'),
      ).copyWith(
        fontSize: size,
        color: color,
        fontWeight: weight,
        decoration: TextDecoration.none,
      );
}

/// 描边输入框的空闲、聚焦和文本选中配色。
typedef TgOutlineColors = ({
  Color outline,
  Color activeOutline,
  Color hint,
  Color caption,
  Color selection,
});

/// 圆形操作按钮在常态、按下时的底色和图案颜色。
typedef TgFloatingColors = ({Color fill, Color pressed, Color ink});

/// 弹层与弹层内的输入线、提示和未选中控件配色。
typedef TgPanelColors = ({
  Color surface,
  Color ink,
  Color hint,
  Color inputLine,
  Color control,
  Color recessed,
});

/// Android 会话行的名称、摘要、日期、静音图标和未读配色。
typedef TgDialogRowColors = ({
  Color title,
  Color preview,
  Color date,
  Color muteIcon,
  Color unread,
  Color mutedUnread,
});

/// 顶栏、搜索和弹出菜单对照原版分别取色。
typedef TgBarColors = ({
  Color surface,
  Color title,
  Color icon,
  Color selector,
});
typedef TgSearchColors = ({Color fill, Color ink, Color cursor});

/// 桌面搜索框的日夜配色，输入区和弹出菜单分别取色。
typedef TgDesktopSearchColors = ({
  Color fill,
  Color focusedFill,
  Color outline,
  Color ink,
  Color hint,
  Color focusedHint,
  Color selection,
  Color sectionFill,
  Color sectionInk,
});
typedef TgMenuColors = ({Color fill, Color ink, Color icon, Color selector});

/// 桌面弹出菜单的底色，以及操作行选中前后的文字和图标配色。
typedef TgDesktopMenuColors = ({
  Color fill,
  Color ink,
  Color hotInk,
  Color icon,
  Color hotIcon,
  Color hover,
});

/// 玻璃面的实色、两种滤镜着色、边缘和阴影。
typedef TgGlassColors = ({
  Color solid,
  Color frostTint,
  Color liquidTint,
  Color rimTop,
  Color rimBottom,
  Color shadow,
});

/// 底栏的未选中颜色及选中时的图标和文字颜色。
typedef TgNavigationColors = ({Color idle, Color icon, Color label});

/// 按用途提供颜色，页面可在局部覆盖，不影响其他页面的绘制。
typedef TgPalette = ({
  Brightness brightness,
  TgDialogRowColors dialogRow,
  TgChatColors chat,
  TgDesktopHeaderColors desktopHeader,
  TgDesktopComposerColors desktopComposer,
  Color desktopDateBackground,
  Color surface,
  Color groupedSurface,
  Color primaryText,
  Color secondaryText,
  Color accentText,
  Color errorText,
  Color divider,
  Color selectedRow,
  Color sectionBackground,
  Color sectionText,
  Color rowHighlight,
  Color actionHighlight,
  Color stepDescription,
  TgOutlineColors outlineField,
  TgFloatingColors floating,
  TgPanelColors panel,
  TgBarColors bar,
  TgSearchColors search,
  TgDesktopSearchColors desktopSearch,
  TgMenuColors menu,
  TgDesktopMenuColors desktopMenu,
  TgGlassColors mainGlass,
  TgNavigationColors navigation,
});

/// 区分 AMOLED 纯黑夜间主题（`TgThemeStyle.night`）与深色蓝灰主题（`TgThemeStyle.tinted`）。
extension TgPaletteAmoled on TgPalette {
  bool get isAmoledNight =>
      brightness == Brightness.dark && surface == const Color(0xff000000);
}

/// 未指定主题时跟随系统。自绘组件在创建时取色，不在绘制时访问上下文。
class TgTheme extends InheritedTheme {
  const TgTheme({required this.palette, required super.child, super.key});

  final TgPalette palette;

  static const TgPalette day = _dayPalette;
  static const TgPalette night = _nightPalette;

  static TgPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TgTheme>()?.palette ??
      (MediaQuery.maybePlatformBrightnessOf(context) == Brightness.dark
          ? night
          : day);

  /// 仅读取当前主题而不建立依赖关系，适合在回调与监听函数中使用。
  static TgPalette readOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TgTheme>()?.palette ?? day;

  /// 边到边透明系统栏，图标按背景明暗自动切换高对比度颜色。
  static SystemUiOverlayStyle barsOn(Color surface) {
    final light = surface.computeLuminance() > .179;
    final icons = light ? Brightness.dark : Brightness.light;
    return SystemUiOverlayStyle(
      statusBarColor: const Color(0x00000000),
      statusBarIconBrightness: icons,
      statusBarBrightness: light ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: const Color(0x00000000),
      systemNavigationBarDividerColor: const Color(0x01000000),
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }

  @override
  Widget wrap(BuildContext context, Widget child) =>
      TgTheme(palette: palette, child: child);

  @override
  bool updateShouldNotify(TgTheme oldWidget) => oldWidget.palette != palette;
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
