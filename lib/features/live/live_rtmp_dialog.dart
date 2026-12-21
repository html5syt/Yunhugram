import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/menu.dart';
import '../../ui/motion.dart';
import '../../ui/theme/theme.dart';
import '../../ui/toast.dart';
import 'live_controller.dart';
import 'live_rtmp_config_dialog.dart';

/// 参照 Telegram `image-7.png` 设计的「使用其他应用程序直播」弹窗，集成 Rust 单端口多房间本地 RTMP 推流配置与启停。
Future<void> showLiveRtmpDialog({
  required BuildContext context,
  required LiveCallController controller,
  required Strings strings,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: strings('liveStreamDialogTitle'),
  barrierColor: const Color(0x88000000),
  transitionDuration: TgMotion.of(context, TgMotion.modal),
  pageBuilder: (_, _, _) =>
      _LiveRtmpDialog(controller: controller, strings: strings),
  transitionBuilder: (_, anim, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
    child: child,
  ),
);

class _LiveRtmpDialog extends StatefulWidget {
  const _LiveRtmpDialog({required this.controller, required this.strings});

  final LiveCallController controller;
  final Strings strings;

  @override
  State<_LiveRtmpDialog> createState() => _LiveRtmpDialogState();
}

class _LiveRtmpDialogState extends State<_LiveRtmpDialog> {
  bool _revealKey = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.refreshRtmpStatus());
  }

  Future<void> _copy(String value) async {
    if (value.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) showTgToast(context, widget.strings('copied'));
  }

  Future<void> _toggleServer() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.controller.toggleRtmpServer();
    if (mounted) {
      setState(() {
        _busy = false;
        _error = err;
      });
      final notice = widget.controller.rtmpStatus.portNotice;
      if (err == null && widget.controller.rtmpStatus.portAdjusted && notice.isNotEmpty) {
        showTgToast(context, notice);
      }
    }
  }

  Future<void> _openMoreMenu(BuildContext anchor) async {
    final s = widget.strings;
    final action = await showTgMenu(
      anchor,
      [TgMenuItem('resetKey', s('liveResetStreamKey'), 'msg_retry')],
      label: s('more'),
    );
    if (action == 'resetKey' && mounted) {
      final err = await widget.controller.configureRtmp(regenerateKey: true);
      if (mounted && err != null) setState(() => _error = err);
    }
  }

  Future<void> _openConfigSubDialog() async {
    // 打开配置窗口前先从磁盘同步最新配置，避免多窗口或重启后读取到旧状态。
    await widget.controller.refreshRtmpStatus();
    if (!mounted) return;
    await showRtmpConfigSubDialog(
      context: context,
      controller: widget.controller,
      strings: widget.strings,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(410.0, math.max(304.0, screen.width - 32));
    final palette = TgTheme.of(context);
    final isDark = palette.brightness == Brightness.dark;
    final cardBg = palette.panel.surface;
    final panelBg = palette.groupedSurface;
    final primary = palette.primaryText;
    final muted = palette.secondaryText;
    final accent = palette.accentText;
    final accentText = palette.accentText;
    final danger = palette.errorText;
    final fieldBg = isDark ? const Color(0xff0d151e) : palette.panel.surface;

    return Center(
      child: AnimatedBuilder(
        animation: widget.controller,
        builder: (_, _) {
          final status = widget.controller.rtmpStatus;
          final room = widget.controller.currentRtmpRoom;
          final portShow = status.boundPort > 0
              ? status.boundPort
              : status.requestedPort;
          final serverUrl =
              room?.serverUrl ??
              'rtmp://${status.bindIp}${portShow > 0 ? ':$portShow' : ''}/${widget.controller.chatId}';
          final streamKey = room?.streamKey ?? '';
          final running = status.running;
          final live = room?.publisherConnected ?? false;

          final statusText = !running
              ? s('liveRtmpStopped')
              : live
              ? [
                  s('liveRtmpLive'),
                  if ((room?.width ?? 0) > 0 && (room?.height ?? 0) > 0)
                    '${room!.width}x${room.height}',
                  if ((room?.fps ?? 0) > 0) '${room!.fps.toStringAsFixed(0)}fps',
                  if ((room?.bitrateKbps ?? 0) > 0) '${room!.bitrateKbps} kbps',
                ].join('  ')
              : '${s('liveRtmpWaiting')}  (${status.bindIp}:${status.boundPort})';

          return ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: width,
              maxHeight: math.min(640, screen.height - 48),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ColoredBox(
                color: cardBg,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 18, 12, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                s('liveStreamDialogTitle'),
                                style: Tg.text(
                                  18,
                                  color: primary,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Builder(
                              builder: (btnCtx) => TgButton(
                                label: s('more'),
                                radius: 18,
                                padding: const EdgeInsets.all(8),
                                onPressed: () => _openMoreMenu(btnCtx),
                                child: TgIcon(
                                  'ic_ab_other',
                                  size: 20,
                                  color: muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
                        child: Column(
                          children: [
                            SizedBox.square(
                              dimension: 96,
                              child: Lottie.asset(
                                'assets/telegram/rtmp.json',
                                width: 96,
                                height: 96,
                                fit: BoxFit.contain,
                                repeat: true,
                                errorBuilder: (_, _, _) => DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: (live ? const Color(0xff2aa85e) : accent)
                                        .withValues(alpha: 0.16),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: TgIcon(
                                      'msg_video',
                                      size: 32,
                                      color: live
                                          ? const Color(0xff4cd97b)
                                          : accentText,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: panelBg,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 5,
                                ),
                                child: Text(
                                  statusText,
                                  textAlign: TextAlign.center,
                                  style: Tg.text(
                                    12.5,
                                    color: live
                                        ? const Color(0xff4cd97b)
                                        : running
                                        ? accentText
                                        : muted,
                                    weight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 4, 22, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s('liveServerUrl'),
                              style: Tg.text(
                                13.5,
                                color: accentText,
                                weight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              serverUrl,
                              style: Tg.text(14.5, color: primary),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: accent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: TgButton(
                                    key: const ValueKey('rtmp_copy_url'),
                                    label: s('liveCopyServerUrl'),
                                    radius: 8,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 9,
                                    ),
                                    onPressed: () => _copy(serverUrl),
                                    child: Text(
                                      s('liveCopyServerUrl'),
                                      style: Tg.text(
                                        13.5,
                                        color: const Color(0xffffffff),
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: panelBg,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: accentText.withValues(alpha: 0.45),
                                      width: 0.9,
                                    ),
                                  ),
                                  child: TgButton(
                                    key: const ValueKey('rtmp_config_button'),
                                    label: s('liveRtmpConfig'),
                                    radius: 8,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 9,
                                    ),
                                    onPressed: _openConfigSubDialog,
                                    child: Text(
                                      s('liveRtmpConfig'),
                                      style: Tg.text(
                                        13.5,
                                        color: accentText,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      ColoredBox(
                        color: fieldBg,
                        child: SizedBox(height: 8),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s('liveStreamKey'),
                              style: Tg.text(
                                13.5,
                                color: accentText,
                                weight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            GestureDetector(
                              onTap: () =>
                                  setState(() => _revealKey = !_revealKey),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: panelBg,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 7,
                                  ),
                                  child: Text(
                                    _revealKey
                                        ? streamKey
                                        : '••••••••••••••••••••••••',
                                    style: Tg.text(14, color: primary),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: accent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: TgButton(
                                label: s('liveCopyStreamKey'),
                                radius: 8,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 9,
                                ),
                                onPressed: () => _copy(streamKey),
                                child: Text(
                                  s('liveCopyStreamKey'),
                                  style: Tg.text(
                                    13.5,
                                    color: const Color(0xffffffff),
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ColoredBox(
                        color: fieldBg,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
                          child: Text(
                            s('liveRtmpHint'),
                            style: Tg.text(12.5, color: muted).copyWith(
                              height: 1.45,
                            ),
                          ),
                        ),
                      ),
                      if (_error case final err?)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
                          child: Text(
                            err,
                            style: Tg.text(12.5, color: danger),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TgButton(
                              label: s('cancel'),
                              radius: 8,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              onPressed: () => Navigator.pop(context),
                              child: Text(
                                s('cancel'),
                                style: Tg.text(
                                  14,
                                  color: accentText,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            TgButton(
                              key: const ValueKey('rtmp_toggle_server'),
                              label: s(
                                running
                                    ? 'liveStopRtmpServer'
                                    : 'liveStartRtmpServer',
                              ),
                              radius: 8,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                              onPressed: _busy ? null : _toggleServer,
                              child: Text(
                                s(
                                  running
                                      ? 'liveStopRtmpServer'
                                      : 'liveStartRtmpServer',
                                ),
                                style: Tg.text(
                                  14,
                                  color: running ? danger : accentText,
                                  weight: FontWeight.w600,
                                ),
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
          );
        },
      ),
    );
  }
}
