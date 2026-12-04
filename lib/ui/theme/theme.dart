import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../typography.dart';

part 'accent_palette.dart';
part 'chat_colors.dart';
part 'desktop_bubble_colors.dart';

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
        fontFamily ?? (weight == FontWeight.w500 ? 'TelegramMedium' : null),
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

/// 未指定主题时跟随系统。自绘组件在创建时取色，不在绘制时访问上下文。
class TgTheme extends InheritedTheme {
  const TgTheme({required this.palette, required super.child, super.key});

  final TgPalette palette;

  static const TgPalette day = (
    brightness: Brightness.light,
    desktopSearch: (
      fill: Color(0xfff1f1f1),
      focusedFill: Color(0xffffffff),
      outline: Color(0xffe5e5e5),
      ink: Color(0xff000000),
      hint: Color(0xff999999),
      focusedHint: Color(0xffaaaaaa),
      selection: Color(0xffcce2ff),
      sectionFill: Color(0xfff1f1f1),
      sectionInk: Color(0xff919191),
    ),
    desktopMenu: (
      fill: Color(0xffffffff),
      ink: Color(0xff000000),
      hotInk: Color(0xff000000),
      icon: Color(0xff999999),
      hotIcon: Color(0xff8a8a8a),
      hover: Color(0xfff1f1f1),
    ),
    chat: _dayChat,
    desktopComposer: _dayDesktopComposer,
    desktopDateBackground: Color(0x7f517c41),
    desktopHeader: (
      surface: Color(0xffffffff),
      title: Color(0xff222222),
      back: Color(0xff999999),
      backHover: Color(0xff8a8a8a),
      backPressed: Color(0xfff1f1f1),
      shadow: Color(0x18000000),
    ),
    mainGlass: (
      solid: Tg.background,
      frostTint: Color(0xc2ffffff),
      liquidTint: Tg.background,
      rimTop: Color(0x11000000),
      rimBottom: Color(0x20000000),
      shadow: Color(0x20000000),
    ),
    navigation: (
      idle: Tg.foreground,
      icon: Color(0xff1a91e6),
      label: Color(0xff0d7fcf),
    ),
    bar: (
      surface: Tg.background,
      title: Tg.foreground,
      icon: Tg.foreground,
      selector: Color(0x121a1d21),
    ),
    search: (
      fill: Color(0x0d1a1d21),
      ink: Tg.foreground,
      cursor: Color(0xff52a3db),
    ),
    menu: (
      fill: Tg.background,
      ink: Tg.foreground,
      icon: Tg.foreground,
      selector: Color(0x0f000000),
    ),
    dialogRow: (
      title: Tg.foreground,
      preview: Tg.muted,
      date: Tg.date,
      muteIcon: Color(0xffbdc1c4),
      unread: Tg.blue,
      mutedUnread: Tg.unreadMuted,
    ),
    surface: Tg.background,
    groupedSurface: Tg.windowGray,
    primaryText: Tg.foreground,
    secondaryText: Color(0xff808384),
    accentText: Tg.blueText,
    errorText: Tg.danger,
    divider: Tg.divider,
    selectedRow: Tg.selected,
    sectionBackground: Color(0xfff5f5f5),
    sectionText: Color(0xff82878a),
    rowHighlight: Color(0x0f000000),
    actionHighlight: Color(0x1a229af0),
    stepDescription: Color(0xff757575),
    outlineField: (
      outline: Color(0xffdbdbdb),
      activeOutline: Tg.blue,
      hint: Color(0xffa8a8a8),
      caption: Tg.blueText,
      selection: Tg.selected,
    ),
    floating: (fill: Tg.blue, pressed: Color(0xff2288d1), ink: Tg.background),
    panel: (
      surface: Tg.background,
      ink: Tg.foreground,
      hint: Tg.muted,
      inputLine: Tg.divider,
      control: Tg.divider,
      recessed: Tg.grouped,
    ),
  );
  static const TgPalette night = (
    brightness: Brightness.dark,
    desktopSearch: (
      fill: Color(0xff242f3d),
      focusedFill: Color(0xff242f3d),
      outline: Color(0xff24303d),
      ink: Color(0xfff5f5f5),
      hint: Color(0xff6d7883),
      focusedHint: Color(0xff4f5b67),
      selection: Color(0xff2b5278),
      sectionFill: Color(0xff202b38),
      sectionInk: Color(0xff8c98a4),
    ),
    desktopMenu: (
      fill: Color(0xff17212b),
      ink: Color(0xfff5f5f5),
      hotInk: Color(0xffe9ecf0),
      icon: Color(0xff6c7883),
      hotIcon: Color(0xffdcdcdc),
      hover: Color(0xff232e3c),
    ),
    chat: _nightChat,
    desktopComposer: _nightDesktopComposer,
    desktopDateBackground: Color(0xd5213040),
    desktopHeader: (
      surface: Color(0xff17212b),
      title: Color(0xfff5f5f5),
      back: Color(0xff737e87),
      backHover: Color(0xffdcdcdc),
      backPressed: Color(0xff232e3c),
      shadow: Color(0x5604080e),
    ),
    mainGlass: (
      solid: Color(0xff232324),
      // 将玻璃叠在 #181819 上时，反算出能得到目标底色的着色值。
      frostTint: Color(0xc2262627),
      liquidTint: Color(0xff252526),
      rimTop: Color(0x06ffffff),
      rimBottom: Color(0x11ffffff),
      shadow: Color(0x04ffffff),
    ),
    navigation: (idle: Tg.background, icon: Tg.blue, label: Tg.blue),
    bar: (
      surface: Color(0xff232326),
      title: Tg.background,
      icon: Tg.background,
      selector: Color(0x16ffffff),
    ),
    search: (
      fill: Color(0x12ffffff),
      ink: Tg.background,
      cursor: Color(0xff64b5ef),
    ),
    menu: (
      fill: Color(0xff282829),
      ink: Tg.background,
      icon: Tg.background,
      selector: Color(0x19ffffff),
    ),
    dialogRow: (
      title: Color(0xfff1f1f1),
      preview: Color(0xff828282),
      date: Color(0xff787878),
      muteIcon: Color(0xff555555),
      unread: Color(0xff399ef3),
      mutedUnread: Color(0xff454545),
    ),
    surface: Color(0xff181819),
    groupedSurface: Color(0xff000000),
    primaryText: Color(0xffffffff),
    secondaryText: Color(0x6effffff),
    accentText: Color(0xff64b5ef),
    errorText: Color(0xffee686f),
    divider: Color(0xff000000),
    selectedRow: Color(0x0fffffff),
    sectionBackground: Color(0xff0b0b0c),
    sectionText: Color(0xff838384),
    rowHighlight: Color(0x0dffffff),
    actionHighlight: Color(0x19ffffff),
    stepDescription: Color(0xff7d7d7d),
    outlineField: (
      outline: Color(0xff505050),
      activeOutline: Color(0xff6eb2ef),
      hint: Color(0xff7d7d7d),
      caption: Color(0xe069b6fd),
      selection: Color(0x5a62a9e3),
    ),
    floating: (
      fill: Color(0xff5ea0db),
      pressed: Color(0xff70bce6),
      ink: Tg.background,
    ),
    panel: (
      surface: Color(0xff1e1e1e),
      ink: Color(0xfff6f6f6),
      hint: Color(0xff7d7d7d),
      inputLine: Color(0xff7d7d7d),
      control: Color(0xff5a5a5a),
      recessed: Color(0xff2a2a2a),
    ),
  );

  static TgPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TgTheme>()?.palette ??
      (MediaQuery.maybePlatformBrightnessOf(context) == Brightness.dark
          ? night
          : day);

  /// 系统栏与页面同色，图标使用对比更明显的深色或浅色。
  static SystemUiOverlayStyle barsOn(Color surface) {
    final light = surface.computeLuminance() > .179;
    final icons = light ? Brightness.dark : Brightness.light;
    return SystemUiOverlayStyle(
      statusBarColor: surface,
      statusBarIconBrightness: icons,
      statusBarBrightness: light ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: surface,
      systemNavigationBarIconBrightness: icons,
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
