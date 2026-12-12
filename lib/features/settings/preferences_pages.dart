import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/theme/theme.dart';
import '../profile/subpage.dart';
import 'card.dart';
import 'row.dart';

/// 通知与声音设置页：控制应用内提示音、消息内容预览与桌面通知开关。
class NotificationsSettingsPage extends StatelessWidget {
  const NotificationsSettingsPage({
    required this.app,
    this.embedded = false,
    super.key,
  });

  final AppController app;
  final bool embedded;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final s = Strings(app.locale);
      final prefs = app.preferences;
      final list = ListView(
        padding: EdgeInsets.only(top: embedded ? 8 : 12, bottom: 20),
        children: [
          SettingsSectionCard(
            header: s('notificationsSounds'),
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('inAppSounds'),
                trailing: TgSwitchMark(checked: prefs.inAppSounds),
                onTap: () =>
                    app.updatePreferences(inAppSounds: !prefs.inAppSounds),
              ),
              SettingsRow(
                title: s('inAppPreview'),
                trailing: TgSwitchMark(checked: prefs.inAppPreview),
                onTap: () =>
                    app.updatePreferences(inAppPreview: !prefs.inAppPreview),
              ),
              SettingsRow(
                title: s('desktopNotifications'),
                trailing: TgSwitchMark(checked: prefs.desktopNotifications),
                onTap: () => app.updatePreferences(
                  desktopNotifications: !prefs.desktopNotifications,
                ),
              ),
            ],
          ),
        ],
      );
      if (embedded) return list;
      return ProfileSubpage(
        title: s('notificationsSounds'),
        strings: s,
        body: list,
      );
    },
  );
}

/// 高级设置页：控制动画减弱、自动播放媒体、桌面发送快捷键与默认设置恢复。
class AdvancedSettingsPage extends StatelessWidget {
  const AdvancedSettingsPage({
    required this.app,
    this.embedded = false,
    super.key,
  });

  final AppController app;
  final bool embedded;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final s = Strings(app.locale);
      final palette = TgTheme.of(context);
      final prefs = app.preferences;
      final list = ListView(
        padding: EdgeInsets.only(top: embedded ? 8 : 12, bottom: 20),
        children: [
          SettingsSectionCard(
            header: s('advancedSettings'),
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('reduceAnimations'),
                trailing: TgSwitchMark(checked: prefs.reduceAnimations),
                onTap: () => app.updatePreferences(
                  reduceAnimations: !prefs.reduceAnimations,
                ),
              ),
              SettingsRow(
                title: s('autoPlayMedia'),
                trailing: TgSwitchMark(checked: prefs.autoPlayMedia),
                onTap: () =>
                    app.updatePreferences(autoPlayMedia: !prefs.autoPlayMedia),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            header: s('sendKeySetting'),
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('sendWithEnter'),
                trailing: prefs.sendWithEnter
                    ? TgIcon('ic_ab_done', size: 20, color: palette.accentText)
                    : null,
                onTap: () => app.updatePreferences(sendWithEnter: true),
              ),
              SettingsRow(
                title: s('sendWithCtrlEnter'),
                trailing: !prefs.sendWithEnter
                    ? TgIcon('ic_ab_done', size: 20, color: palette.accentText)
                    : null,
                onTap: () => app.updatePreferences(sendWithEnter: false),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('resetDefault'),
                onTap: app.resetPreferences,
              ),
            ],
          ),
        ],
      );
      if (embedded) return list;
      return ProfileSubpage(
        title: s('advancedSettings'),
        strings: s,
        body: list,
      );
    },
  );
}

/// 移动端与桌面端共用的语言选择页，按 Telegram 原版单选勾选样式展示。
class LanguageSettingsPage extends StatelessWidget {
  const LanguageSettingsPage({
    required this.app,
    this.embedded = false,
    super.key,
  });

  final AppController app;
  final bool embedded;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final s = Strings(app.locale);
      final palette = TgTheme.of(context);
      final code = app.locale.languageCode;
      final list = ListView(
        padding: EdgeInsets.only(top: embedded ? 8 : 12, bottom: 20),
        children: [
          SettingsSectionCard(
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: '简体中文',
                subtitle: 'Simplified Chinese',
                trailing: code == 'zh'
                    ? TgIcon('ic_ab_done', size: 20, color: palette.accentText)
                    : null,
                onTap: () {
                  if (code != 'zh') app.toggleLanguage();
                },
              ),
              SettingsRow(
                title: 'English',
                subtitle: 'English',
                trailing: code == 'en'
                    ? TgIcon('ic_ab_done', size: 20, color: palette.accentText)
                    : null,
                onTap: () {
                  if (code != 'en') app.toggleLanguage();
                },
              ),
            ],
          ),
        ],
      );
      if (embedded) return list;
      return ProfileSubpage(title: s('language'), strings: s, body: list);
    },
  );
}

/// Telegram 风格的通知铃铛线框图标，供移动端与桌面端设置行共用。
class SettingsBellIcon extends StatelessWidget {
  const SettingsBellIcon({required this.color, this.size = 20, super.key});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _SettingsBellPainter(color),
  );
}

class _SettingsBellPainter extends CustomPainter {
  const _SettingsBellPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24.0;
    canvas.save();
    canvas.scale(s, s);
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final body = Path()
      ..moveTo(6.2, 16.5)
      ..lineTo(17.8, 16.5)
      ..cubicTo(16.6, 15.2, 16.4, 13.4, 16.4, 10.6)
      ..cubicTo(16.4, 7.6, 14.5, 5.4, 12.0, 5.4)
      ..cubicTo(9.5, 5.4, 7.6, 7.6, 7.6, 10.6)
      ..cubicTo(7.6, 13.4, 7.4, 15.2, 6.2, 16.5)
      ..close();
    canvas.drawPath(body, stroke);
    canvas.drawLine(const Offset(12.0, 3.6), const Offset(12.0, 5.2), stroke);
    final clapper = Path()
      ..moveTo(9.9, 18.7)
      ..quadraticBezierTo(12.0, 20.6, 14.1, 18.7);
    canvas.drawPath(clapper, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SettingsBellPainter old) => old.color != color;
}
