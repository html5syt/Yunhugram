import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/menu.dart';
import '../../ui/motion.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import '../../ui/toast.dart';
import 'live_controller.dart';
import 'live_rtmp_config_dialog.dart';

/// 参照 Telegram 原版「使用其他应用程序直播」界面，桌面端使用居中弹窗、移动端使用底部弹出面板，
/// 双方功能与样式完全一致，支持本地单服务 RTMP 推流地址与密钥复制、参数设置及服务启停。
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
  transitionBuilder: (ctx, anim, _, child) {
    final desktop = tgIsDesktopLayout(ctx);
    final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
    if (desktop) {
      return FadeTransition(opacity: curved, child: child);
    }
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 0.2),
        end: Offset.zero,
      ).animate(curved),
      child: FadeTransition(opacity: curved, child: child),
    );
  },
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
      if (err == null &&
          widget.controller.rtmpStatus.portAdjusted &&
          notice.isNotEmpty) {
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
    final desktop = tgIsDesktopLayout(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final width = desktop
        ? math.min(410.0, math.max(304.0, screen.width - 32))
        : screen.width;
    final palette = TgTheme.of(context);
    final cardBg = palette.panel.surface;
    final panelBg = palette.groupedSurface;
    final primary = palette.primaryText;
    final muted = palette.secondaryText;
    final accent = palette.accentText;
    final danger = palette.errorText;
    final divider = palette.divider;

    final body = AnimatedBuilder(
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

        final content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!desktop)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: const SizedBox(width: 36, height: 4),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 10, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s('liveStreamDialogTitle'),
                      style: Tg.text(18, color: primary, weight: FontWeight.w600),
                    ),
                  ),
                  Builder(
                    builder: (btnCtx) => TgButton(
                      label: s('more'),
                      radius: 18,
                      padding: const EdgeInsets.all(8),
                      onPressed: () => _openMoreMenu(btnCtx),
                      child: TgIcon('ic_ab_other', size: 20, color: muted),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                children: [
                  SizedBox.square(
                    dimension: 88,
                    child: Lottie.asset(
                      'assets/telegram/rtmp.json',
                      width: 88,
                      height: 88,
                      fit: BoxFit.contain,
                      repeat: true,
                      errorBuilder: (_, _, _) => Center(
                        child: TgIcon(
                          'msg_video',
                          size: 36,
                          color: live ? const Color(0xff34c759) : accent,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    statusText,
                    textAlign: TextAlign.center,
                    style: Tg.text(
                      13,
                      color: live
                          ? const Color(0xff34c759)
                          : running
                          ? accent
                          : muted,
                      weight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            ColoredBox(color: divider, child: const SizedBox(height: 0.5)),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s('liveServerUrl'),
                    style: Tg.text(13, color: accent, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text(serverUrl, style: Tg.text(14.5, color: primary)),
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
                              color: accent,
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
            ColoredBox(color: divider, child: const SizedBox(height: 0.5)),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s('liveStreamKey'),
                    style: Tg.text(13, color: accent, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: () => setState(() => _revealKey = !_revealKey),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: panelBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Text(
                          _revealKey
                              ? (streamKey.isEmpty ? '—' : streamKey)
                              : '••••••••••••••••••••••',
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
              color: panelBg,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Text(
                  s('liveRtmpHint'),
                  style: Tg.text(12.5, color: muted).copyWith(height: 1.45),
                ),
              ),
            ),
            if (_error case final err?)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Text(err, style: Tg.text(12.5, color: danger)),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                14,
                10,
                14,
                desktop ? 14 : 14 + bottomInset,
              ),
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
                      style: Tg.text(14, color: accent, weight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TgButton(
                    key: const ValueKey('rtmp_toggle_server'),
                    label: s(
                      running ? 'liveStopRtmpServer' : 'liveStartRtmpServer',
                    ),
                    radius: 8,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    onPressed: _busy ? null : _toggleServer,
                    child: Text(
                      s(running ? 'liveStopRtmpServer' : 'liveStartRtmpServer'),
                      style: Tg.text(
                        14,
                        color: running ? danger : accent,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: width,
            maxHeight: desktop ? math.min(640, screen.height - 48) : screen.height * 0.88,
          ),
          child: ClipRRect(
            borderRadius: desktop
                ? BorderRadius.circular(12)
                : const BorderRadius.vertical(top: Radius.circular(16)),
            child: ColoredBox(
              color: cardBg,
              child: SingleChildScrollView(child: content),
            ),
          ),
        );
      },
    );

    return desktop
        ? Center(child: body)
        : Align(alignment: Alignment.bottomCenter, child: body);
  }
}
