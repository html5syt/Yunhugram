import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/notifications.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/selection_marks.dart';
import '../../ui/controls/slider.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme/theme.dart';
import '../profile/subpage.dart';
import 'card.dart';
import 'row.dart';

/// 完整的「通知与声音」设置页：支持 Android 权限申请、通知范围、内容隐私、桌面独立悬浮通知窗口设置与测试通知。
class NotificationsSettingsPage extends StatefulWidget {
  const NotificationsSettingsPage({
    required this.app,
    this.embedded = false,
    super.key,
  });

  final AppController app;
  final bool embedded;

  @override
  State<NotificationsSettingsPage> createState() =>
      _NotificationsSettingsPageState();
}

class _NotificationsSettingsPageState extends State<NotificationsSettingsPage> {
  bool? _permissionGranted;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshPermission());
  }

  Future<void> _refreshPermission() async {
    final granted = await NotificationService.instance.hasPermission();
    if (mounted) setState(() => _permissionGranted = granted);
  }

  Future<void> _requestPermission() async {
    final granted = await NotificationService.instance.requestPermission();
    if (mounted) {
      setState(() => _permissionGranted = granted);
      if (!granted) {
        await NotificationService.instance.openSystemSettings();
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final s = Strings(widget.app.locale);
      final palette = TgTheme.of(context);
      final prefs = widget.app.preferences;
      final isAndroid = defaultTargetPlatform == TargetPlatform.android;
      final isDesktop =
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS;

      final corners = <(String, String)>[
        ('bottomRight', s('cornerBottomRight')),
        ('topRight', s('cornerTopRight')),
        ('bottomLeft', s('cornerBottomLeft')),
        ('topLeft', s('cornerTopLeft')),
      ];

      final list = ListView(
        padding: EdgeInsets.only(top: widget.embedded ? 8 : 12, bottom: 24),
        children: [
          if (isAndroid) ...[
            SettingsSectionCard(
              header: s('notificationPermission'),
              dividerIndent: 18,
              children: [
                SettingsRow(
                  title: s('notificationPermission'),
                  subtitle: _permissionGranted == true
                      ? s('notificationPermissionGranted')
                      : s('notificationPermissionDenied'),
                  trailing: _permissionGranted == true
                      ? TgIcon(
                          'ic_ab_done',
                          size: 20,
                          color: palette.accentText,
                        )
                      : null,
                  onTap: _requestPermission,
                ),
                SettingsRow(
                  title: s('openSystemNotificationSettings'),
                  onTap: NotificationService.instance.openSystemSettings,
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          SettingsSectionCard(
            header: s('notificationsSounds'),
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('desktopNotifications'),
                trailing: TgSwitchMark(checked: prefs.desktopNotifications),
                onTap: () => widget.app.updatePreferences(
                  desktopNotifications: !prefs.desktopNotifications,
                ),
              ),
              SettingsRow(
                title: s('inAppSounds'),
                trailing: TgSwitchMark(checked: prefs.inAppSounds),
                onTap: () => widget.app.updatePreferences(
                  inAppSounds: !prefs.inAppSounds,
                ),
              ),
              if (!isDesktop)
                SettingsRow(
                  title: s('inAppVibrate'),
                  trailing: TgSwitchMark(checked: prefs.inAppVibrate),
                  onTap: () => widget.app.updatePreferences(
                    inAppVibrate: !prefs.inAppVibrate,
                  ),
                ),
              SettingsRow(
                title: s('notificationSound'),
                subtitle: prefs.customNotificationSound.isEmpty
                    ? s('notificationSoundDefault')
                    : prefs.customNotificationSound
                          .split(RegExp(r'[/\\]'))
                          .last,
                onTap: () async {
                  final picked = await openFile(
                    acceptedTypeGroups: const [
                      XTypeGroup(
                        label: 'Audio',
                        extensions: ['wav', 'mp3', 'ogg', 'm4a'],
                      ),
                    ],
                  );
                  if (picked == null) return;
                  await widget.app.updatePreferences(
                    customNotificationSound: picked.path,
                  );
                  unawaited(
                    NotificationService.instance.playNotificationSound(
                      picked.path,
                    ),
                  );
                },
              ),
              if (prefs.customNotificationSound.isNotEmpty)
                SettingsRow(
                  title: s('notificationSoundReset'),
                  onTap: () async {
                    await widget.app.updatePreferences(
                      customNotificationSound: '',
                    );
                    unawaited(
                      NotificationService.instance.playNotificationSound(),
                    );
                  },
                ),
              if (isDesktop) ...[
                SettingsRow(
                  title: s('flashTaskbar'),
                  trailing: TgSwitchMark(checked: prefs.flashTaskbar),
                  onTap: () => widget.app.updatePreferences(
                    flashTaskbar: !prefs.flashTaskbar,
                  ),
                ),
                SettingsRow(
                  title: s('useNativeNotifications'),
                  subtitle: s('useNativeNotificationsSub'),
                  trailing: TgSwitchMark(checked: prefs.useNativeNotifications),
                  onTap: () => widget.app.updatePreferences(
                    useNativeNotifications: !prefs.useNativeNotifications,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            header: s('notificationScope'),
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('notifyPrivateChats'),
                trailing: TgSwitchMark(checked: prefs.notifyPrivate),
                onTap: () => widget.app.updatePreferences(
                  notifyPrivate: !prefs.notifyPrivate,
                ),
              ),
              SettingsRow(
                title: s('notifyGroupChats'),
                trailing: TgSwitchMark(checked: prefs.notifyGroups),
                onTap: () => widget.app.updatePreferences(
                  notifyGroups: !prefs.notifyGroups,
                ),
              ),
              SettingsRow(
                title: s('notifyBotChats'),
                trailing: TgSwitchMark(checked: prefs.notifyBots),
                onTap: () => widget.app.updatePreferences(
                  notifyBots: !prefs.notifyBots,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            header: s('notificationContent'),
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('showNotificationName'),
                trailing: TgSwitchMark(checked: prefs.showNotificationName),
                onTap: () => widget.app.updatePreferences(
                  showNotificationName: !prefs.showNotificationName,
                ),
              ),
              SettingsRow(
                title: s('inAppPreview'),
                trailing: TgSwitchMark(checked: prefs.inAppPreview),
                onTap: () => widget.app.updatePreferences(
                  inAppPreview: !prefs.inAppPreview,
                ),
              ),
            ],
          ),
          if (isDesktop && !prefs.useNativeNotifications) ...[
            const SizedBox(height: 12),
            SettingsSectionCard(
              header: s('notificationWindowSection'),
              dividerIndent: 52,
              children: [
                for (final (key, label) in corners)
                  SettingsRow(
                    leading: TgRadioMark(
                      selected: prefs.notificationCorner == key,
                    ),
                    title: label,
                    onTap: () =>
                        widget.app.updatePreferences(notificationCorner: key),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            s('notificationMaxCount'),
                            style: Tg.text(14.5, color: palette.primaryText),
                          ),
                          Text(
                            '${prefs.notificationMaxCount}',
                            style: Tg.text(
                              14,
                              color: palette.accentText,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      TgSlider(
                        value: prefs.notificationMaxCount.toDouble(),
                        min: 1,
                        max: 5,
                        divisions: 4,
                        semanticLabel: s('notificationMaxCount'),
                        onChanged: (v) => widget.app.updatePreferences(
                          notificationMaxCount: v.round(),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          SettingsSectionCard(
            header: s('unreadBadgeSection'),
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('countMutedUnread'),
                trailing: TgSwitchMark(checked: prefs.countMutedUnread),
                onTap: () => widget.app.updatePreferences(
                  countMutedUnread: !prefs.countMutedUnread,
                ),
              ),
              SettingsRow(
                title: s('countUnreadChats'),
                trailing: TgSwitchMark(checked: prefs.countUnreadChats),
                onTap: () => widget.app.updatePreferences(
                  countUnreadChats: !prefs.countUnreadChats,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('sendTestNotification'),
                onTap: () async {
                  await NotificationService.instance.showMessageNotification(
                    chatId: 'test',
                    chatType: 1,
                    title: s('testNotificationTitle'),
                    body: s('testNotificationBody'),
                    sound: prefs.inAppSounds,
                    vibrate: prefs.inAppVibrate,
                    useNative: prefs.useNativeNotifications,
                    corner: prefs.notificationCorner,
                    maxCount: prefs.notificationMaxCount,
                    dark: palette.brightness == Brightness.dark,
                    customSoundPath: prefs.customNotificationSound,
                    flashTaskbar: prefs.flashTaskbar,
                    accentRgb: palette.accentText.toARGB32() & 0xFFFFFF,
                  );
                },
              ),
              SettingsRow(
                title: s('resetNotifications'),
                destructive: true,
                onTap: () async {
                  await widget.app.resetNotificationPreferences();
                  if (context.mounted) {
                    await noticeTg(context, s, s('saved'));
                  }
                },
              ),
            ],
          ),
        ],
      );
      if (widget.embedded) return list;
      return ProfileSubpage(
        title: s('notificationsSounds'),
        strings: s,
        body: list,
      );
    },
  );
}
