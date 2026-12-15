import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme/theme.dart';
import '../messages/emoji/preferences.dart';
import '../profile/subpage.dart';
import 'card.dart';
import 'page.dart';
import 'row.dart';

/// 隐私与安全设置页：外链确认、清除本地近期表情记录与账号安全退出。
class PrivacySecurityPage extends StatelessWidget {
  const PrivacySecurityPage({
    required this.app,
    this.embedded = false,
    this.onBeforeLogout,
    super.key,
  });

  final AppController app;
  final bool embedded;
  final VoidCallback? onBeforeLogout;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final s = Strings(app.locale);
      final prefs = app.preferences;
      final list = ListView(
        padding: EdgeInsets.only(top: embedded ? 8 : 12, bottom: 24),
        children: [
          SettingsSectionCard(
            header: s('privacySecurity'),
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('antiRecall'),
                subtitle: s('antiRecallSubtitle'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _QuickClearRecalledButton(
                      label: s('clearRecalledMessages'),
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
                            await noticeTg(
                              context,
                              s,
                              s('recalledMessagesCleared').replaceFirst(
                                '{count}',
                                '$removed',
                              ),
                            );
                          }
                        } catch (_) {
                          if (context.mounted) {
                            await noticeTg(context, s, s('failed'));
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
                title: s('confirmBeforeOpenLinks'),
                trailing: TgSwitchMark(checked: prefs.confirmBeforeOpenLinks),
                onTap: () => app.updatePreferences(
                  confirmBeforeOpenLinks: !prefs.confirmBeforeOpenLinks,
                ),
              ),
              SettingsRow(
                title: s('clearRecentEmoji'),
                onTap: () async {
                  await ChatEmojiPreferences.instance.clearRecent();
                  if (context.mounted) {
                    await noticeTg(context, s, s('recentEmojiCleared'));
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsSectionCard(
            dividerIndent: 18,
            children: [
              SettingsRow(
                title: s('logout'),
                destructive: true,
                onTap: () async {
                  onBeforeLogout?.call();
                  await confirmLogout(context, app, s);
                },
              ),
            ],
          ),
        ],
      );
      if (embedded) return list;
      return ProfileSubpage(title: s('privacySecurity'), strings: s, body: list);
    },
  );
}

/// 数据与存储页中的本地缓存统计/清理与自动下载、自动播放分组。
class StoragePreferencesSection extends StatefulWidget {
  const StoragePreferencesSection({required this.app, super.key});

  final AppController app;

  @override
  State<StoragePreferencesSection> createState() =>
      _StoragePreferencesSectionState();
}

class _StoragePreferencesSectionState extends State<StoragePreferencesSection> {
  int? _cacheBytes;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_scanCache());
  }

  Future<void> _scanCache() async {
    try {
      final dir = await getTemporaryDirectory();
      final target = Directory('${dir.path}${Platform.pathSeparator}yunhugram_cache');
      var total = 0;
      if (await target.exists()) {
        await for (final entity in target.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            total += await entity.length();
          }
        }
      }
      if (mounted) setState(() => _cacheBytes = total);
    } catch (_) {
      if (mounted) setState(() => _cacheBytes = 0);
    }
  }

  Future<void> _clearCache(Strings s) async {
    if (_clearing) return;
    setState(() => _clearing = true);
    try {
      final dir = await getTemporaryDirectory();
      final target = Directory('${dir.path}${Platform.pathSeparator}yunhugram_cache');
      if (await target.exists()) {
        await for (final entity in target.list(followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      if (mounted) {
        setState(() => _cacheBytes = 0);
        await noticeTg(context, s, s('cacheCleared'));
      }
    } catch (_) {
      if (mounted) await noticeTg(context, s, s('cacheCleared'));
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings(widget.app.locale);
    final prefs = widget.app.preferences;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionCard(
          header: s('localStorageSection'),
          dividerIndent: 18,
          children: [
            SettingsRow(
              title: s('localCacheSize'),
              value: _cacheBytes == null ? '...' : _formatBytes(_cacheBytes!),
            ),
            SettingsRow(
              title: s('clearLocalCache'),
              destructive: true,
              onTap: _clearing ? null : () => _clearCache(s),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SettingsSectionCard(
          header: s('autoDownloadSection'),
          dividerIndent: 18,
          children: [
            SettingsRow(
              title: s('autoDownloadPhotos'),
              trailing: TgSwitchMark(checked: prefs.autoDownloadPhotos),
              onTap: () => widget.app.updatePreferences(
                autoDownloadPhotos: !prefs.autoDownloadPhotos,
              ),
            ),
            SettingsRow(
              title: s('autoDownloadVideos'),
              trailing: TgSwitchMark(checked: prefs.autoDownloadVideos),
              onTap: () => widget.app.updatePreferences(
                autoDownloadVideos: !prefs.autoDownloadVideos,
              ),
            ),
            SettingsRow(
              title: s('autoDownloadFiles'),
              trailing: TgSwitchMark(checked: prefs.autoDownloadFiles),
              onTap: () => widget.app.updatePreferences(
                autoDownloadFiles: !prefs.autoDownloadFiles,
              ),
            ),
            SettingsRow(
              title: s('autoPlayMedia'),
              trailing: TgSwitchMark(checked: prefs.autoPlayMedia),
              onTap: () => widget.app.updatePreferences(
                autoPlayMedia: !prefs.autoPlayMedia,
              ),
            ),
            SettingsRow(
              title: s('loopAnimatedStickers'),
              trailing: TgSwitchMark(checked: prefs.loopAnimatedStickers),
              onTap: () => widget.app.updatePreferences(
                loopAnimatedStickers: !prefs.loopAnimatedStickers,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Telegram 风格的隐私安全盾牌线框图标。
class SettingsShieldIcon extends StatelessWidget {
  const SettingsShieldIcon({required this.color, this.size = 20, super.key});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _SettingsShieldPainter(color),
  );
}

class _SettingsShieldPainter extends CustomPainter {
  const _SettingsShieldPainter(this.color);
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
    final shield = Path()
      ..moveTo(12, 3.2)
      ..lineTo(19, 6.2)
      ..lineTo(19, 11.8)
      ..cubicTo(19, 16.4, 15.8, 19.6, 12, 21.0)
      ..cubicTo(8.2, 19.6, 5, 16.4, 5, 11.8)
      ..lineTo(5, 6.2)
      ..close();
    canvas.drawPath(shield, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SettingsShieldPainter old) => old.color != color;
}


class _QuickClearRecalledButton extends StatefulWidget {
  const _QuickClearRecalledButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_QuickClearRecalledButton> createState() =>
      _QuickClearRecalledButtonState();
}

class _QuickClearRecalledButtonState extends State<_QuickClearRecalledButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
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
              widget.label,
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
