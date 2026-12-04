import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme/theme.dart';
import '../messages/wallpaper/wallpaper.dart';
import '../profile/subpage.dart';
import 'accent_picker.dart';
import 'card.dart';
import 'row.dart';

/// 聊天设置（外观）页，复刻 Telegram `ThemeActivity` 的实时气泡预览、日夜模式与主题色切换。
class AppearancePage extends StatefulWidget {
  const AppearancePage({required this.app, super.key});

  final AppController app;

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
      if (mounted) await noticeTg(context, s, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final s = Strings(widget.app.locale);
      final palette = TgTheme.of(context);
      return ProfileSubpage(
        title: s('appearance'),
        strings: s,
        body: ListView(
          padding: const EdgeInsets.only(top: 12, bottom: 20),
          children: [
            _ChatPreviewCard(strings: s),
            const SizedBox(height: 12),
            AccentPicker(
              selected: widget.app.accent,
              strings: s,
              onChanged: _saving
                  ? null
                  : (accent) => _save(() => widget.app.setAccent(accent), s),
            ),
            const SizedBox(height: 12),
            SettingsSectionCard(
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
                          : () => _save(() => widget.app.setTheme(theme), s),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

/// 返回主题模式对应的多语言文案键。
String themeLabelKey(AppTheme theme) => switch (theme) {
  AppTheme.system => 'appearanceSystem',
  AppTheme.day => 'appearanceDay',
  AppTheme.night => 'appearanceNight',
};

/// 复刻 `ThemePreviewMessagesCell`，实时展示当前日夜模式和主题色下的收发气泡效果。
class _ChatPreviewCard extends StatelessWidget {
  const _ChatPreviewCard({required this.strings});

  final Strings strings;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final incoming = palette.chat.incoming;
    final outgoing = palette.chat.outgoing;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 552),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 164,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(child: ChatWallpaper(updates: Listenable.merge(const []), child: const SizedBox.expand())),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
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
  });

  final String text;
  final String time;
  final TgBubbleColors colors;
  final bool outgoing;

  @override
  Widget build(BuildContext context) {
    final gradient = colors.gradient;
    final decoration = BoxDecoration(
      color: gradient == null ? colors.fill : null,
      gradient: gradient == null
          ? null
          : LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: gradient,
            ),
      borderRadius: BorderRadius.only(
        topLeft: const Radius.circular(16),
        topRight: const Radius.circular(16),
        bottomLeft: Radius.circular(outgoing ? 16 : 6),
        bottomRight: Radius.circular(outgoing ? 6 : 16),
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x14000000),
          blurRadius: 2,
          offset: Offset(0, 1),
        ),
      ],
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: DecoratedBox(
        decoration: decoration,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 7),
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(text, style: Tg.text(15, color: colors.text)),
              Text(time, style: Tg.text(11, color: colors.time)),
            ],
          ),
        ),
      ),
    );
  }
}
