import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/slider.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import '../../ui/theme/theme_reveal.dart';
import '../messages/wallpaper/wallpaper.dart';
import '../profile/subpage.dart';
import 'accent_picker.dart';
import 'wallpaper_section.dart';
import 'card.dart';
import 'chat_messages_section.dart';
import 'row.dart';
import '../../ui/toast.dart';

/// 聊天设置（外观）页，复刻 Telegram 四套内置主题卡片、强调色盘、气泡预览与自动夜间切换。
class AppearancePage extends StatefulWidget {
  const AppearancePage({
    required this.app,
    this.embedded = false,
    super.key,
  });

  final AppController app;
  final bool embedded;

  @override
  State<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<AppearancePage> {
  bool _saving = false;

  Future<void> _save(Future<void> Function() change, Strings s) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await change();
    } on ClientError catch (error) {
      if (mounted) showTgToast(context, error.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  TgThemeStyle _activeStyle(BuildContext context) {
    final saved = widget.app.themeStyle;
    if (saved != null) return saved;
    final dark = TgTheme.of(context).brightness == Brightness.dark;
    if (dark) {
      return tgIsDesktopLayout(context)
          ? TgThemeStyle.tinted
          : TgThemeStyle.night;
    }
    return TgThemeStyle.classic;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final s = Strings(widget.app.locale);
      final palette = TgTheme.of(context);
      final activeStyle = _activeStyle(context);
      final list = ListView(
        padding: EdgeInsets.only(
          top: widget.embedded ? 8 : 12,
          bottom: 20,
        ),
        children: [
          _ChatPreviewCard(
            strings: s,
            textSize: widget.app.preferences.messageTextSize,
            bubbleRadius: widget.app.preferences.bubbleRadius,
            embedded: widget.embedded,
          ),
          const SizedBox(height: 12),
          _ThemePresetStrip(
            selected: activeStyle,
            strings: s,
            embedded: widget.embedded,
            onSelect: _saving
                ? null
                : (style) => _save(
                    () => TgThemeRevealHost.run(
                      context,
                      () => widget.app.setThemeStyle(style),
                      toDark:
                          style == TgThemeStyle.tinted ||
                          style == TgThemeStyle.night ||
                          palette.brightness == Brightness.light,
                    ),
                    s,
                  ),
          ),
          const SizedBox(height: 12),
          AccentPicker(
            selected: widget.app.accent,
            strings: s,
            onChanged: _saving
                ? null
                : (accent) => _save(
                    () => TgThemeRevealHost.run(
                      context,
                      () => widget.app.setAccent(accent),
                      toDark: true,
                    ),
                    s,
                  ),
          ),
          const SizedBox(height: 12),
          ChatWallpaperSettingsSection(app: widget.app, strings: s),
          const SizedBox(height: 12),
          SettingsSectionCard(
            header: s('messageTextSize'),
            dividerIndent: 18,
            children: [
              _SliderRow(
                label: s('messageTextSize'),
                valueText: '${widget.app.preferences.messageTextSize.round()}',
                value: widget.app.preferences.messageTextSize,
                min: 12,
                max: 22,
                divisions: 10,
                onChanged: (v) =>
                    widget.app.updatePreferences(messageTextSize: v),
              ),
              _SliderRow(
                label: s('messageCorners'),
                valueText: '${widget.app.preferences.bubbleRadius.round()}',
                value: widget.app.preferences.bubbleRadius,
                min: 6,
                max: 18,
                divisions: 12,
                onChanged: (v) => widget.app.updatePreferences(bubbleRadius: v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            header: s('interfaceScaleSection'),
            dividerIndent: 18,
            children: [
              _SliderRow(
                label: s('interfaceScaleSubtitle'),
                valueText:
                    '${(widget.app.preferences.interfaceScale * 100).round()}%',
                value: widget.app.preferences.interfaceScale.clamp(0.75, 1.50),
                min: 0.75,
                max: 1.50,
                divisions: 15,
                onChanged: (v) {
                  final snapped = (v * 20).round() / 20.0;
                  widget.app.updatePreferences(interfaceScale: snapped);
                },
              ),
              if ((widget.app.preferences.interfaceScale - 1.0).abs() > 0.005)
                SettingsRow(
                  title: s('interfaceScaleReset'),
                  onTap: () =>
                      widget.app.updatePreferences(interfaceScale: 1.0),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            header: s('autoNightMode'),
            dividerIndent: 18,
            children: [
              for (final theme in AppTheme.values)
                Semantics(
                  selected: theme == widget.app.theme,
                  child: SettingsRow(
                    title: s(themeLabelKey(theme)),
                    trailing: theme == widget.app.theme
                        ? TgIcon(
                            'ic_ab_done',
                            size: 20,
                            color: palette.accentText,
                          )
                        : null,
                    onTap: _saving
                        ? null
                        : () => _save(
                            () => TgThemeRevealHost.run(
                              context,
                              () => widget.app.setTheme(theme),
                              toDark: switch (theme) {
                                AppTheme.night => true,
                                AppTheme.day =>
                                  palette.brightness == Brightness.light,
                                AppTheme.system =>
                                  MediaQuery.platformBrightnessOf(context) ==
                                          Brightness.dark ||
                                      palette.brightness == Brightness.light,
                              },
                            ),
                            s,
                          ),
                  ),
                ),
            ],
          ),
          ChatMessagesSettingsSection(app: widget.app),
        ],
      );
      if (widget.embedded) return list;
      return ProfileSubpage(title: s('appearance'), strings: s, body: list);
    },
  );
}

/// 返回主题模式对应的多语言文案键。
String themeLabelKey(AppTheme theme) => switch (theme) {
  AppTheme.system => 'appearanceSystem',
  AppTheme.day => 'appearanceDay',
  AppTheme.night => 'appearanceNight',
};

/// 复刻 Telegram 四套主题预览卡片（经典、白天、深色、夜间）。
class _ThemePresetStrip extends StatelessWidget {
  const _ThemePresetStrip({
    required this.selected,
    required this.strings,
    required this.embedded,
    required this.onSelect,
  });

  final TgThemeStyle selected;
  final Strings strings;
  final bool embedded;
  final ValueChanged<TgThemeStyle>? onSelect;

  static const _cards = [
    (
      style: TgThemeStyle.classic,
      label: 'themeClassic',
      bg: Color(0xff98c98a),
      inBubble: Color(0xffffffff),
      outBubble: Color(0xffeffdde),
      accent: Color(0xff4c91df),
    ),
    (
      style: TgThemeStyle.day,
      label: 'themeDay',
      bg: Color(0xff7ec1f0),
      inBubble: Color(0xffffffff),
      outBubble: Color(0xffe3f1fc),
      accent: Color(0xff229af0),
    ),
    (
      style: TgThemeStyle.tinted,
      label: 'themeTinted',
      bg: Color(0xff3b4c5e),
      inBubble: Color(0xff182533),
      outBubble: Color(0xff5288c1),
      accent: Color(0xff6ab3f3),
    ),
    (
      style: TgThemeStyle.night,
      label: 'themeNight',
      bg: Color(0xff3c4248),
      inBubble: Color(0xff212121),
      outBubble: Color(0xff6b747d),
      accent: Color(0xff64b5ef),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: embedded ? 14 : 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings('themePresets'),
            style: Tg.text(
              13,
              color: palette.accentText,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < _cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _ThemePreviewTile(
                    label: strings(_cards[i].label),
                    bg: _cards[i].bg,
                    inBubble: _cards[i].inBubble,
                    outBubble: _cards[i].outBubble,
                    accent: _cards[i].accent,
                    active: selected == _cards[i].style,
                    onTap: onSelect == null
                        ? null
                        : () => onSelect!(_cards[i].style),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
    if (embedded) return content;
    return SettingsSectionCard(children: [content]);
  }
}

class _ThemePreviewTile extends StatelessWidget {
  const _ThemePreviewTile({
    required this.label,
    required this.bg,
    required this.inBubble,
    required this.outBubble,
    required this.accent,
    required this.active,
    required this.onTap,
  });

  final String label;
  final Color bg, inBubble, outBubble, accent;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return TgButton(
      label: label,
      radius: 10,
      padding: EdgeInsets.zero,
      onPressed: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 0.88,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: active ? palette.accentText : const Color(0x00000000),
                  width: 2,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(7, 10, 7, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: inBubble,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const SizedBox(width: 34, height: 11),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: outBubble,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const SizedBox(width: 38, height: 11),
                      ),
                    ),
                    const Spacer(),
                    Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: active
                                ? const Color(0xffffffff)
                                : const Color(0x99ffffff),
                            width: 1.8,
                          ),
                        ),
                        child: SizedBox.square(
                          dimension: 18,
                          child: active
                              ? Center(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: accent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const SizedBox.square(dimension: 9),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Tg.text(
              12,
              color: active ? palette.accentText : palette.secondaryText,
              weight: active ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label, valueText;
  final double value, min, max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Tg.text(15, color: palette.primaryText),
                ),
              ),
              Text(
                valueText,
                style: Tg.text(
                  14,
                  color: palette.accentText,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          TgSlider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            semanticLabel: label,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// 复刻 `ThemePreviewMessagesCell`，实时展示当前日夜模式、主题色、字号和圆角下的收发气泡效果。
class _ChatPreviewCard extends StatelessWidget {
  const _ChatPreviewCard({
    required this.strings,
    required this.textSize,
    required this.bubbleRadius,
    this.embedded = false,
  });

  final Strings strings;
  final double textSize, bubbleRadius;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final incoming = palette.chat.incoming;
    final outgoing = palette.chat.outgoing;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 552),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: embedded ? 14 : 16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: embedded ? 144 : 164,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ExcludeSemantics(
                    child: ChatWallpaper(
                      updates: Listenable.merge(const []),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _PreviewBubble(
                            text: strings('previewIncoming'),
                            time: '12:04',
                            colors: incoming,
                            outgoing: false,
                            textSize: textSize,
                            radius: bubbleRadius,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: _PreviewBubble(
                            text: strings('previewOutgoing'),
                            time: '12:05',
                            colors: outgoing,
                            outgoing: true,
                            textSize: textSize,
                            radius: bubbleRadius,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewBubble extends StatelessWidget {
  const _PreviewBubble({
    required this.text,
    required this.time,
    required this.colors,
    required this.outgoing,
    required this.textSize,
    required this.radius,
  });

  final String text, time;
  final TgBubbleColors colors;
  final bool outgoing;
  final double textSize, radius;

  @override
  Widget build(BuildContext context) {
    final gradient = colors.gradient;
    final small = radius < 6 ? radius : 6.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: gradient == null ? colors.fill : null,
        gradient: gradient == null
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: gradient,
              ),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(radius),
          topRight: Radius.circular(radius),
          bottomLeft: Radius.circular(outgoing ? radius : small),
          bottomRight: Radius.circular(outgoing ? small : radius),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 10, 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Tg.text(textSize - 1.5, color: colors.text),
              ),
            ),
            const SizedBox(width: 8),
            Text(time, style: Tg.text(11, color: colors.time)),
          ],
        ),
      ),
    );
  }
}
