import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/selection_marks.dart';
import '../../ui/theme/theme.dart';
import 'card.dart';
import 'preferences_pages.dart';
import 'row.dart';

/// 复刻 Telegram 聊天设置中的「消息」与「会话列表」分组（发送按键单选、双击行为与常用交互复选框）。
class ChatMessagesSettingsSection extends StatelessWidget {
  const ChatMessagesSettingsSection({required this.app, super.key});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    final s = Strings(app.locale);
    final palette = TgTheme.of(context);
    final prefs = app.preferences;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        SettingsSectionCard(
          header: s('messagesSection'),
          dividerIndent: 52,
          children: [
            SettingsRow(
              leading: TgRadioMark(selected: prefs.sendWithEnter),
              title: s('sendByEnterOption'),
              trailing: SettingsBellIcon(
                color: palette.secondaryText,
                size: 19,
              ),
              onTap: () => app.updatePreferences(sendWithEnter: true),
            ),
            SettingsRow(
              leading: TgRadioMark(selected: !prefs.sendWithEnter),
              title: s('sendByCtrlEnterOption'),
              onTap: () => app.updatePreferences(sendWithEnter: false),
            ),
            SettingsRow(
              leading: TgRadioMark(selected: prefs.doubleClickReply),
              title: s('doubleClickReplyOption'),
              onTap: () => app.updatePreferences(doubleClickReply: true),
            ),
            SettingsRow(
              leading: TgRadioMark(selected: !prefs.doubleClickReply),
              title: s('doubleClickOffOption'),
              onTap: () => app.updatePreferences(doubleClickReply: false),
            ),
            SettingsRow(
              leading: TgCheckboxMark(checked: prefs.showQuickReplyButton),
              title: s('quickReplyButtonOption'),
              onTap: () => app.updatePreferences(
                showQuickReplyButton: !prefs.showQuickReplyButton,
              ),
            ),
            SettingsRow(
              leading: TgCheckboxMark(checked: prefs.largeEmoji),
              title: s('largeEmojiOption'),
              onTap: () =>
                  app.updatePreferences(largeEmoji: !prefs.largeEmoji),
            ),
            SettingsRow(
              leading: TgCheckboxMark(checked: prefs.replaceEmoji),
              title: s('replaceEmojiOption'),
              onTap: () =>
                  app.updatePreferences(replaceEmoji: !prefs.replaceEmoji),
            ),
            SettingsRow(
              leading: TgCheckboxMark(checked: prefs.use24HourTime),
              title: s('use24HourTimeOption'),
              onTap: () =>
                  app.updatePreferences(use24HourTime: !prefs.use24HourTime),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SettingsSectionCard(
          header: s('chatListSection'),
          dividerIndent: 52,
          children: [
            SettingsRow(
              leading: TgRadioMark(selected: !prefs.compactChatList),
              title: s('chatListStandard'),
              onTap: () => app.updatePreferences(compactChatList: false),
            ),
            SettingsRow(
              leading: TgRadioMark(selected: prefs.compactChatList),
              title: s('chatListCompact'),
              onTap: () => app.updatePreferences(compactChatList: true),
            ),
          ],
        ),
      ],
    );
  }
}
