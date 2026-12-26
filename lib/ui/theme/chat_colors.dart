part of 'theme.dart';

/// 收发气泡各自的底色、正文和时间颜色。渐变从聊天区顶部到底部。
typedef TgBubbleColors = ({
  Color fill,
  Color text,
  Color time,
  List<Color>? gradient,
});

/// 语音草稿选区、外侧遮罩、波形和手柄颜色。
typedef TgVoiceTimelineColors = ({
  Color fill,
  Color shade,
  Color wave,
  Color handle,
});

/// 编辑器与发送键配色，不沿用主页底栏的玻璃颜色。
typedef TgComposerColors = ({
  TgGlassColors glass,
  Color ink,
  Color hint,
  Color cursor,
  Color selection,
  Color send,
});

/// 聊天组件共用的颜色，与页面布局和绘制方式无关。
typedef TgChatColors = ({
  TgBubbleColors incoming,
  TgBubbleColors outgoing,
  TgComposerColors composer,
  TgVoiceTimelineColors voiceTimeline,
  TgGlassColors header,
});

/// Telegram Desktop 的聊天顶栏与返回键配色。
typedef TgDesktopHeaderColors = ({
  Color surface,
  Color title,
  Color back,
  Color backHover,
  Color backPressed,
  Color shadow,
});

/// 桌面编辑区使用实色底面，不依赖聊天壁纸的取样结果。
typedef TgDesktopComposerColors = ({
  Color surface,
  Color ink,
  Color hint,
  Color focusedHint,
  Color selection,
  Color send,
  Color disabledSend,
});

const TgDesktopComposerColors _dayDesktopComposer = (
  surface: Color(0xffffffff),
  ink: Color(0xff000000),
  hint: Color(0xff999999),
  focusedHint: Color(0xffaaaaaa),
  selection: Color(0xffc2dcf2),
  send: Color(0xff40a7e3),
  disabledSend: Color(0xff999999),
);

const TgDesktopComposerColors _nightDesktopComposer = (
  surface: Color(0xff17212b),
  ink: Color(0xfff5f5f5),
  hint: Color(0xff6d7883),
  focusedHint: Color(0xff4f5b67),
  selection: Color(0xff2e70a5),
  send: Color(0xff5288c1),
  disabledSend: Color(0xff6c7883),
);

const TgDesktopComposerColors _amoledDesktopComposer = (
  surface: Color(0xff000000),
  ink: Color(0xfff5f5f5),
  hint: Color(0xff787878),
  focusedHint: Color(0xff5c5c5c),
  selection: Color(0xff2e70a5),
  send: Color(0xff5288c1),
  disabledSend: Color(0xff666666),
);

const TgChatColors _dayChat = (
  header: (
    solid: Tg.background,
    frostTint: Color(0xc2ffffff),
    liquidTint: Tg.background,
    rimTop: Tg.background,
    rimBottom: Tg.background,
    shadow: Color(0x20000000),
  ),
  incoming: (
    fill: Tg.background,
    text: Color(0xff000000),
    time: Color(0xffa1aab3),
    gradient: null,
  ),
  outgoing: (
    fill: Color(0xffefffde),
    text: Color(0xff000000),
    time: Color(0xff70b15c),
    gradient: null,
  ),
  voiceTimeline: (
    fill: Color(0xff5dade8),
    shade: Color(0xff1f89db),
    wave: Color(0xffb1deff),
    handle: Tg.background,
  ),
  composer: (
    glass: (
      solid: Tg.background,
      frostTint: Color(0xc2ffffff),
      liquidTint: Tg.background,
      rimTop: Tg.background,
      rimBottom: Tg.background,
      shadow: Color(0x20000000),
    ),
    ink: Color(0xff000000),
    hint: Color(0xff858a84),
    cursor: Color(0xff54a1db),
    selection: Color(0x6662a9e3),
    send: Tg.blue,
  ),
);

const TgChatColors _nightChat = (
  header: (
    solid: Color(0xff232326),
    frostTint: Color(0xc21a1a1b),
    liquidTint: Color(0xff1a1a1b),
    rimTop: Color(0x20ffffff),
    rimBottom: Color(0x14ffffff),
    shadow: Color(0x00000000),
  ),
  incoming: (
    fill: Color(0xff1f2123),
    text: Color(0xfffafafa),
    time: Color(0xff7d7f81),
    gradient: null,
  ),
  // 内置夜间配色覆盖主题文件中的发送气泡颜色。
  outgoing: (
    fill: Color(0xff258de5),
    text: Tg.background,
    time: Tg.background,
    gradient: [
      Color(0xff9f3eaa),
      Color(0xff8146d7),
      Color(0xff4272df),
      Color(0xff258de5),
    ],
  ),
  voiceTimeline: (
    fill: Color(0xff4d9eee),
    shade: Color(0xff1f89db),
    wave: Color(0xffb1deff),
    handle: Tg.background,
  ),
  composer: (
    glass: (
      solid: Color(0xff1e1e1f),
      frostTint: Color(0xc21e1e1f),
      liquidTint: Color(0xff1e1e1f),
      rimTop: Color(0x28ffffff),
      rimBottom: Color(0x14ffffff),
      shadow: Color(0x00000000),
    ),
    ink: Tg.background,
    hint: Color(0x64ffffff),
    cursor: Color(0xff54a1db),
    selection: Color(0x5a62a9e3),
    send: Tg.blue,
  ),
);

/// AMOLED 纯黑夜间聊天配色：顶栏与输入区使用纯黑底色，气泡保持深灰对比度。
const TgChatColors _amoledChat = (
  header: (
    solid: Color(0xff000000),
    frostTint: Color(0xd8000000),
    liquidTint: Color(0xff000000),
    rimTop: Color(0x1affffff),
    rimBottom: Color(0x10ffffff),
    shadow: Color(0x00000000),
  ),
  incoming: (
    fill: Color(0xff141414),
    text: Color(0xfffafafa),
    time: Color(0xff7d7f81),
    gradient: null,
  ),
  outgoing: (
    fill: Color(0xff258de5),
    text: Tg.background,
    time: Tg.background,
    gradient: [
      Color(0xff9f3eaa),
      Color(0xff8146d7),
      Color(0xff4272df),
      Color(0xff258de5),
    ],
  ),
  voiceTimeline: (
    fill: Color(0xff4d9eee),
    shade: Color(0xff1f89db),
    wave: Color(0xffb1deff),
    handle: Tg.background,
  ),
  composer: (
    glass: (
      solid: Color(0xff000000),
      frostTint: Color(0xd8000000),
      liquidTint: Color(0xff000000),
      rimTop: Color(0x20ffffff),
      rimBottom: Color(0x10ffffff),
      shadow: Color(0x00000000),
    ),
    ink: Tg.background,
    hint: Color(0x64ffffff),
    cursor: Color(0xff54a1db),
    selection: Color(0x5a62a9e3),
    send: Tg.blue,
  ),
);
