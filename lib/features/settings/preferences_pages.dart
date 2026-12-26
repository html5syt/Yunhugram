import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/slider.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme/theme.dart';
import '../profile/subpage.dart';
import 'audio_input_section.dart';
import 'card.dart';
import 'recording_merge_dialog.dart';
import 'row.dart';
import '../../ui/toast.dart';

export 'notifications_page.dart';
export 'privacy_storage_pages.dart';

/// 高级设置页：控制系统托盘集成、界面缩放、动效与省电模式、发送快捷键与默认恢复。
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
      final prefs = app.preferences;
      final isDesktop =
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS;
      const scales = <(double, String)>[
        (0.75, '75%'),
        (0.85, '85%'),
        (1.0, '100%'),
        (1.15, '115%'),
        (1.25, '125%'),
        (1.40, '140%'),
      ];
      final list = ListView(
        padding: EdgeInsets.only(top: embedded ? 8 : 12, bottom: 24),
        children: [
          if (isDesktop) ...[
            SettingsSectionCard(
              header: s('systemIntegrationSection'),
              dividerIndent: 18,
              children: [
                SettingsRow(
                  title: s('showTrayIcon'),
                  trailing: TgSwitchMark(checked: prefs.showTrayIcon),
                  onTap: () => app.updatePreferences(
                    showTrayIcon: !prefs.showTrayIcon,
                  ),
                ),
                SettingsRow(
                  title: s('closeToTray'),
                  trailing: TgSwitchMark(checked: prefs.closeToTray),
                  onTap: () => app.updatePreferences(
                    closeToTray: !prefs.closeToTray,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            AudioInputSettingsSection(app: app, strings: s),
            const SizedBox(height: 12),
          ],
          SettingsSectionCard(
            header: s('interfaceScaleSection'),
            children: [
              _InterfaceScaleSliderRow(
                scales: scales,
                currentScale: prefs.interfaceScale,
                label: s('interfaceScaleSection'),
                onChanged: (value) =>
                    app.updatePreferences(interfaceScale: value),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            header: s('advancedSettings'),
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('antiRecall'),
                subtitle: s('antiRecallSubtitle'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _QuickClearRecalledButton(
                      app: app,
                      strings: s,
                      onTap: () async {
                        if (!await confirmTg(
                              context,
                              s,
                              s('clearRecalledMessages'),
                              s('clearRecalledConfirm'),
                              action: 'delete',
                            ) ||
                            !context.mounted) {
                          return;
                        }
                        try {
                          final removed = await app.purgeRecalledMessages();
                          if (context.mounted) {
                            showTgToast(context, s('recalledMessagesCleared').replaceFirst(
                                '{count}',
                                '$removed',
                              ));
                          }
                        } catch (_) {
                          if (context.mounted) {
                            showTgToast(context, s('failed'), error: true);
                          }
                        }
                      },
                    ),
                    const SizedBox(width: 10),
                    TgSwitchMark(checked: prefs.antiRecall),
                  ],
                ),
                onTap: () => app.updatePreferences(
                  antiRecall: !prefs.antiRecall,
                ),
              ),
              SettingsRow(
                title: s('reduceAnimations'),
                trailing: TgSwitchMark(checked: prefs.reduceAnimations),
                onTap: () => app.updatePreferences(
                  reduceAnimations: !prefs.reduceAnimations,
                ),
              ),
              SettingsRow(
                title: s('powerSavingMode'),
                trailing: TgSwitchMark(checked: prefs.powerSavingMode),
                onTap: () => app.updatePreferences(
                  powerSavingMode: !prefs.powerSavingMode,
                ),
              ),
              SettingsRow(
                title: s('autoPlayMedia'),
                trailing: TgSwitchMark(checked: prefs.autoPlayMedia),
                onTap: () =>
                    app.updatePreferences(autoPlayMedia: !prefs.autoPlayMedia),
              ),
              SettingsRow(
                key: const ValueKey('settings_merge_recording_row'),
                title: s('mergeCallRecording'),
                subtitle: s('mergeCallRecordingSubtitle'),
                onTap: () {
                  final client = app.client;
                  if (client == null) return;
                  showRecordingMergeDialog(
                    context: context,
                    client: client,
                    strings: s,
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            header: s('connectionTimeoutsSection'),
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('connectTimeoutLabel'),
                value: s('secondsShort')
                    .replaceFirst('{value}', '${prefs.connectTimeoutSec}'),
                onTap: () {
                  const options = [10, 20, 30, 45];
                  final idx = options.indexOf(prefs.connectTimeoutSec);
                  final next = options[(idx + 1) % options.length];
                  app.updatePreferences(connectTimeoutSec: next);
                },
              ),
              SettingsRow(
                title: s('keepaliveTimeoutLabel'),
                value: s('secondsShort')
                    .replaceFirst('{value}', '${prefs.keepaliveTimeoutSec}'),
                onTap: () {
                  const options = [45, 90, 120, 180];
                  final idx = options.indexOf(prefs.keepaliveTimeoutSec);
                  final next = options[(idx + 1) % options.length];
                  app.updatePreferences(keepaliveTimeoutSec: next);
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('resetDefault'),
                destructive: true,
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

class _QuickClearRecalledButton extends StatefulWidget {
  const _QuickClearRecalledButton({
    required this.app,
    required this.strings,
    required this.onTap,
  });

  final AppController app;
  final Strings strings;
  final VoidCallback onTap;

  @override
  State<_QuickClearRecalledButton> createState() =>
      _QuickClearRecalledButtonState();
}

class _QuickClearRecalledButtonState extends State<_QuickClearRecalledButton> {
  bool _hovered = false;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    AppController.recalledPurgeVersion.addListener(_refreshCount);
    _refreshCount();
  }

  @override
  void didUpdateWidget(covariant _QuickClearRecalledButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.app, widget.app)) {
      _refreshCount();
    }
  }

  @override
  void dispose() {
    AppController.recalledPurgeVersion.removeListener(_refreshCount);
    super.dispose();
  }

  Future<void> _refreshCount() async {
    final count = await widget.app.countRecalledMessages();
    if (!mounted) return;
    if (_count != count) {
      setState(() => _count = count);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final label = widget
        .strings('clearRecalledMessagesCount')
        .replaceFirst('{count}', '$_count');
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        key: const ValueKey('anti_recall_clear_btn'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: palette.errorText.withValues(alpha: _hovered ? 0.16 : 0.09),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(
              label,
              style: Tg.text(
                12,
                color: palette.errorText,
                weight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 界面缩放分段滑动条，节省设置页纵向空间并支持直接点击档位或拖动切换。
class _InterfaceScaleSliderRow extends StatelessWidget {
  const _InterfaceScaleSliderRow({
    required this.scales,
    required this.currentScale,
    required this.label,
    required this.onChanged,
  });

  final List<(double, String)> scales;
  final double currentScale;
  final String label;
  final ValueChanged<double> onChanged;

  int _nearestIndex() {
    var best = 0;
    var bestDiff = (scales[0].$1 - currentScale).abs();
    for (var i = 1; i < scales.length; i++) {
      final diff = (scales[i].$1 - currentScale).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        best = i;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final index = _nearestIndex();
    final currentLabel = scales[index].$2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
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
                currentLabel,
                key: const ValueKey('interface_scale_value'),
                style: Tg.text(
                  14,
                  color: palette.accentText,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          TgSlider(
            key: const ValueKey('interface_scale_slider'),
            value: index.toDouble(),
            min: 0,
            max: (scales.length - 1).toDouble(),
            divisions: scales.length - 1,
            semanticLabel: label,
            semanticValue: currentLabel,
            onChanged: (raw) {
              final next = raw.round().clamp(0, scales.length - 1);
              if (next != index) onChanged(scales[next].$1);
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < scales.length; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (i != index) onChanged(scales[i].$1);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 2,
                    ),
                    child: Text(
                      scales[i].$2,
                      style: Tg.text(
                        11.5,
                        color: i == index
                            ? palette.accentText
                            : palette.secondaryText,
                        weight: i == index ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
