part of 'theme.dart';

/// 内置日间和夜间主题的颜色选项，使用原版色值。
enum TgAccent {
  classic(0xff229af0, 0xff229af0),
  blue(0xff4c91df, 0xff3e88f7),
  cyan(0xff57b4d9, 0xff4ab5d3),
  green(0xff54b169, 0xff4ab841),
  rose(0xffcc6e83, 0xffd95576),
  orange(0xffd79144, 0xffe27d2b),
  purple(0xff9b7bd2, 0xff936cda),
  red(0xffcc6462, 0xffd04336),
  yellow(0xffd9bf3f, 0xffe8ae1c),
  slate(0xff7b88ab, 0xff7988a3);

  const TgAccent(this._day, this._night);
  final int _day, _night;

  Color color(Brightness brightness) =>
      Color(brightness == Brightness.dark ? _night : _day);
}

/// 四套内置视觉主题（对应 Telegram 经典、白天、深色蓝灰、纯黑夜间）。
enum TgThemeStyle { classic, day, tinted, night }

final _accentPalettes = <(Brightness, TgThemeStyle, TgAccent), TgPalette>{};

/// 根据明暗模式、主题预设与强调色生成最终配色表。
TgPalette tgAccentPalette(
  Brightness brightness,
  TgAccent accent, {
  TgThemeStyle? style,
  bool desktop = false,
}) {
  final resolvedStyle = style ??
      (brightness == Brightness.dark
          ? (desktop ? TgThemeStyle.tinted : TgThemeStyle.night)
          : TgThemeStyle.classic);
  final base = switch ((brightness, resolvedStyle)) {
    (Brightness.light, TgThemeStyle.day) => _dayBluePalette,
    (Brightness.light, _) => TgTheme.day,
    (Brightness.dark, TgThemeStyle.tinted) => _tintedPalette,
    (Brightness.dark, TgThemeStyle.night) => TgTheme.night,
    (Brightness.dark, _) => desktop ? _tintedPalette : TgTheme.night,
  };
  if (accent == TgAccent.classic) return base;
  return _accentPalettes.putIfAbsent((brightness, resolvedStyle, accent), () {
    final chosen = accent.color(brightness);
    final hue = HSLColor.fromColor(chosen).hue;
    final reference = HSLColor.fromColor(Tg.blue).hue;
    Color tone(Color value) => _shiftHue(value, hue - reference);
    final outgoing = base.chat.outgoing;
    final bubbleOffset = hue - HSLColor.fromColor(outgoing.fill).hue;
    Color bubbleTone(Color value) => _shiftHue(value, bubbleOffset);
    return (
      brightness: base.brightness,
      surface: base.surface,
      groupedSurface: base.groupedSurface,
      primaryText: base.primaryText,
      secondaryText: base.secondaryText,
      accentText: tone(base.accentText),
      errorText: base.errorText,
      divider: base.divider,
      selectedRow: tone(base.selectedRow),
      sectionBackground: base.sectionBackground,
      sectionText: base.sectionText,
      rowHighlight: base.rowHighlight,
      actionHighlight: tone(base.actionHighlight),
      stepDescription: base.stepDescription,
      outlineField: (
        outline: base.outlineField.outline,
        activeOutline: tone(base.outlineField.activeOutline),
        hint: base.outlineField.hint,
        caption: tone(base.outlineField.caption),
        selection: tone(base.outlineField.selection),
      ),
      floating: (
        fill: chosen,
        pressed: tone(base.floating.pressed),
        ink: base.floating.ink,
      ),
      panel: base.panel,
      bar: base.bar,
      search: (
        fill: base.search.fill,
        ink: base.search.ink,
        cursor: tone(base.search.cursor),
      ),
      menu: base.menu,
      desktopMenu: base.desktopMenu,
      desktopHeader: base.desktopHeader,
      desktopDateBackground: base.desktopDateBackground,
      desktopSearch: (
        fill: base.desktopSearch.fill,
        focusedFill: base.desktopSearch.focusedFill,
        outline: base.desktopSearch.outline,
        ink: base.desktopSearch.ink,
        hint: base.desktopSearch.hint,
        focusedHint: base.desktopSearch.focusedHint,
        selection: tone(base.desktopSearch.selection),
        sectionFill: base.desktopSearch.sectionFill,
        sectionInk: base.desktopSearch.sectionInk,
      ),
      desktopComposer: (
        surface: base.desktopComposer.surface,
        ink: base.desktopComposer.ink,
        hint: base.desktopComposer.hint,
        focusedHint: base.desktopComposer.focusedHint,
        selection: tone(base.desktopComposer.selection),
        send: tone(base.desktopComposer.send),
        disabledSend: base.desktopComposer.disabledSend,
      ),
      mainGlass: base.mainGlass,
      navigation: (
        idle: base.navigation.idle,
        icon: tone(base.navigation.icon),
        label: tone(base.navigation.label),
      ),
      dialogRow: (
        title: base.dialogRow.title,
        preview: base.dialogRow.preview,
        date: base.dialogRow.date,
        muteIcon: base.dialogRow.muteIcon,
        unread: chosen,
        mutedUnread: base.dialogRow.mutedUnread,
      ),
      chat: (
        header: base.chat.header,
        incoming: base.chat.incoming,
        outgoing: (
          fill: bubbleTone(outgoing.fill),
          text: outgoing.text,
          time: bubbleTone(outgoing.time),
          gradient: outgoing.gradient?.map(bubbleTone).toList(growable: false),
        ),
        voiceTimeline: (
          fill: tone(base.chat.voiceTimeline.fill),
          shade: tone(base.chat.voiceTimeline.shade),
          wave: tone(base.chat.voiceTimeline.wave),
          handle: base.chat.voiceTimeline.handle,
        ),
        composer: (
          glass: base.chat.composer.glass,
          ink: base.chat.composer.ink,
          hint: base.chat.composer.hint,
          cursor: tone(base.chat.composer.cursor),
          selection: tone(base.chat.composer.selection),
          send: chosen,
        ),
      ),
    );
  });
}

Color _shiftHue(Color value, double by) {
  final hsl = HSLColor.fromColor(value);
  if (hsl.saturation == 0) return value;
  return hsl.withHue((hsl.hue + by) % 360).toColor();
}
