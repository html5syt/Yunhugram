import 'dart:io';
import '../../ui/controls/editable_text.dart';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/theme/theme.dart';
import 'live_record_merge_options.dart';

/// 录音／录屏配置结果，由两步式 Telegram 风格对话框采集后返回。
class LiveRecordConfig {
  const LiveRecordConfig({
    required this.recordVideo,
    required this.landscape,
    required this.title,
    required this.savePath,
    this.autoMerge = false,
    this.mergeFormat = 'mp4',
    this.mergeSingleTrack = true,
    this.mergeResolution = '1080p',
  });

  final bool recordVideo;
  final bool landscape;
  final String title;
  final String savePath;
  final bool autoMerge;
  final String mergeFormat;
  final bool mergeSingleTrack;
  final String mergeResolution;
}

typedef _Step1RecordOptions = ({
  bool recordVideo,
  bool landscape,
  bool autoMerge,
  String mergeFormat,
  bool mergeSingleTrack,
  String mergeResolution,
});

/// 顶栏标题右侧的录制状态小红点（对照 Telegram 参考图 6）。
class LiveRecordingDot extends StatefulWidget {
  const LiveRecordingDot({super.key, this.size = 8});

  final double size;

  @override
  State<LiveRecordingDot> createState() => _LiveRecordingDotState();
}

class _LiveRecordingDotState extends State<LiveRecordingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.45, end: 1.0).animate(
        CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
      ),
      child: Container(
        key: const ValueKey('live_recording_dot'),
        width: widget.size,
        height: widget.size,
        decoration: const BoxDecoration(
          color: Color(0xffe05a5a),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// 对照 Telegram 参考图 3 / 4 / 5 展示两步式录制设置对话框，并在开始前询问本地保存位置。
Future<LiveRecordConfig?> showLiveRecordDialog({
  required BuildContext context,
  required Strings strings,
  required String defaultTitle,
  Future<String?> Function(String suggestedName, bool recordVideo)? pickSavePath,
}) async {
  final step1 = await showGeneralDialog<_Step1RecordOptions>(
    context: context,
    barrierDismissible: true,
    barrierLabel: strings('liveStartRecording'),
    barrierColor: const Color(0x88000000),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (dialogCtx, _, _) => _RecordOptionsDialog(strings: strings),
    transitionBuilder: (_, anim, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
      child: child,
    ),
  );
  if (step1 == null || !context.mounted) return null;

  final title = await showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: strings('liveRecordAddTitle'),
    barrierColor: const Color(0x88000000),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (dialogCtx, _, _) => _RecordTitleDialog(strings: strings),
    transitionBuilder: (_, anim, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
      child: child,
    ),
  );
  if (title == null || !context.mounted) return null;

  final ext = step1.autoMerge ? step1.mergeFormat : (step1.recordVideo ? 'mp4' : 'wav');
  final safeBase = _sanitizeFileName(
    title.trim().isNotEmpty ? title.trim() : defaultTitle,
  );
  final now = DateTime.now();
  String two(int n) => n < 10 ? '0$n' : '$n';
  final stamp =
      '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}';
  final suggested = '${safeBase}_$stamp.$ext';

  String? targetPath;
  if (pickSavePath != null) {
    targetPath = await pickSavePath(suggested, step1.recordVideo);
  } else {
    targetPath = await _askSaveLocation(suggested);
  }
  if (targetPath == null || targetPath.trim().isEmpty) return null;

  return LiveRecordConfig(
    recordVideo: step1.recordVideo,
    landscape: step1.landscape,
    title: title.trim(),
    savePath: targetPath.trim(),
    autoMerge: step1.autoMerge,
    mergeFormat: step1.mergeFormat,
    mergeSingleTrack: step1.mergeSingleTrack,
    mergeResolution: step1.mergeResolution,
  );
}

Future<String?> _askSaveLocation(String suggested) async {
  final isMobile = Platform.isAndroid || Platform.isIOS;
  if (!isMobile) {
    final chosenDir = await getDirectoryPath(
      confirmButtonText: '选择录制保存目录',
    );
    if (chosenDir != null && chosenDir.trim().isNotEmpty) {
      return chosenDir.trim();
    }
    return null;
  }
  final dir = await getApplicationDocumentsDirectory();
  final recDir = Directory('${dir.path}${Platform.pathSeparator}Recordings');
  if (!await recDir.exists()) {
    await recDir.create(recursive: true);
  }
  return recDir.path;
}

String _sanitizeFileName(String raw) {
  final cleaned = raw
      .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]+'), '_')
      .trim();
  if (cleaned.isEmpty) return 'call_recording';
  return cleaned.length > 40 ? cleaned.substring(0, 40) : cleaned;
}

class _RecordOptionsDialog extends StatefulWidget {
  const _RecordOptionsDialog({required this.strings});

  final Strings strings;

  @override
  State<_RecordOptionsDialog> createState() => _RecordOptionsDialogState();
}

class _RecordOptionsDialogState extends State<_RecordOptionsDialog> {
  bool _recordVideo = false;
  bool _landscape = true;
  bool _autoMerge = false;
  String _mergeFormat = 'mp4';
  bool _mergeSingleTrack = true;
  String _mergeResolution = '1080p';

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final accent = palette.accentText;
    final cardBg = palette.panel.surface;
    final previewBg = palette.groupedSurface;
    final actionColor = accent;
    final shadowColor = palette.brightness == Brightness.dark
        ? const Color(0x88000000)
        : const Color(0x33000000);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 384, maxHeight: 680),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: cardBg,
                boxShadow: [
                  BoxShadow(
                    color: shadowColor,
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s('liveStartRecording'),
                          style: Tg.text(
                            18,
                            color: palette.primaryText,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          s('liveRecordAskAudio'),
                          style: Tg.text(14, color: palette.primaryText),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          s('liveRecordNoticeOthers'),
                          style: Tg.text(14, color: palette.secondaryText),
                        ),
                        const SizedBox(height: 20),
                        GestureDetector(
                          key: const ValueKey('live_record_video_checkbox'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () =>
                              setState(() => _recordVideo = !_recordVideo),
                          child: Row(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                width: 19,
                                height: 19,
                                decoration: BoxDecoration(
                                  color: _recordVideo
                                      ? accent
                                      : const Color(0x00000000),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: _recordVideo
                                        ? accent
                                        : palette.secondaryText,
                                    width: 1.5,
                                  ),
                                ),
                                child: _recordVideo
                                    ? const CustomPaint(
                                        painter: _CheckPainter(),
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                s('liveRecordAlsoVideo'),
                                style: Tg.text(
                                  14,
                                  color: palette.primaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  ColoredBox(
                    color: previewBg,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 150),
                        child: _recordVideo
                            ? _VideoOrientationPreview(
                                key: const ValueKey('video_orient_preview'),
                                caption: s('liveRecordVideoOrientation'),
                                landscape: _landscape,
                                highlightColor: actionColor,
                                onSelect: (v) => setState(() => _landscape = v),
                              )
                            : _AudioWavePreview(
                                key: const ValueKey('audio_wave_preview'),
                                caption: s('liveRecordAudioPreview'),
                                circleColor: accent,
                              ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 16, 22, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GestureDetector(
                          key: const ValueKey('live_record_auto_merge_switch'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () =>
                              setState(() => _autoMerge = !_autoMerge),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s('liveRecordAutoMerge'),
                                      style: Tg.text(
                                        14,
                                        color: palette.primaryText,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      s('liveRecordAutoMergeHint'),
                                      style: Tg.text(
                                        12,
                                        color: palette.secondaryText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              TgSwitchMark(checked: _autoMerge),
                            ],
                          ),
                        ),
                        if (_autoMerge) ...[
                          const SizedBox(height: 14),
                          RecordingMergeOptionsPanel(
                            strings: s,
                            format: _mergeFormat,
                            singleTrack: _mergeSingleTrack,
                            resolution: _mergeResolution,
                            onFormatChanged: (v) =>
                                setState(() => _mergeFormat = v),
                            onSingleTrackChanged: (v) =>
                                setState(() => _mergeSingleTrack = v),
                            onResolutionChanged: (v) =>
                                setState(() => _mergeResolution = v),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TgButton(
                          key: const ValueKey('live_record_cancel_btn'),
                          label: s('cancel'),
                          radius: 6,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          onPressed: () => Navigator.pop(context),
                          child: Text(
                            s('cancel'),
                            style: Tg.text(
                              14,
                              color: actionColor,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        TgButton(
                          key: const ValueKey('live_record_continue_btn'),
                          label: s('liveRecordContinue'),
                          radius: 6,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          onPressed: () => Navigator.pop(
                            context,
                            (
                              recordVideo: _recordVideo,
                              landscape: _landscape,
                              autoMerge: _autoMerge,
                              mergeFormat: _mergeFormat,
                              mergeSingleTrack: _mergeSingleTrack,
                              mergeResolution: _mergeResolution,
                            ),
                          ),
                          child: Text(
                            s('liveRecordContinue'),
                            style: Tg.text(
                              14,
                              color: actionColor,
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
        ),
      ),
    );
  }
}

class _AudioWavePreview extends StatelessWidget {
  const _AudioWavePreview({
    required this.caption,
    required this.circleColor,
    super.key,
  });

  final String caption;
  final Color circleColor;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    const heights = <double>[
      12, 22, 16, 11, 24, 15, 19, 13, 18, 23, 17, 12,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          caption,
          textAlign: TextAlign.center,
          style: Tg.text(12.5, color: palette.secondaryText),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: palette.panel.surface,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: circleColor,
                  shape: BoxShape.circle,
                ),
                child: const CustomPaint(painter: _MicIconPainter()),
              ),
              const SizedBox(width: 16),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < heights.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Container(
                      width: 3.5,
                      height: heights[i],
                      decoration: BoxDecoration(
                        color: circleColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VideoOrientationPreview extends StatelessWidget {
  const _VideoOrientationPreview({
    required this.caption,
    required this.landscape,
    required this.highlightColor,
    required this.onSelect,
    super.key,
  });

  final String caption;
  final bool landscape;
  final Color highlightColor;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          caption,
          textAlign: TextAlign.center,
          style: Tg.text(12.5, color: palette.secondaryText),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            GestureDetector(
              key: const ValueKey('live_record_orient_landscape'),
              onTap: () => onSelect(true),
              child: _OrientationMockCard(
                landscape: true,
                selected: landscape,
                highlightColor: highlightColor,
              ),
            ),
            const SizedBox(width: 28),
            GestureDetector(
              key: const ValueKey('live_record_orient_portrait'),
              onTap: () => onSelect(false),
              child: _OrientationMockCard(
                landscape: false,
                selected: !landscape,
                highlightColor: highlightColor,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _OrientationMockCard extends StatelessWidget {
  const _OrientationMockCard({
    required this.landscape,
    required this.selected,
    required this.highlightColor,
  });

  final bool landscape;
  final bool selected;
  final Color highlightColor;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final w = landscape ? 116.0 : 76.0;
    final h = landscape ? 72.0 : 108.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      width: w,
      height: h,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.panel.surface,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: selected ? highlightColor : palette.divider,
          width: selected ? 2.0 : 1.0,
        ),
      ),
      child: CustomPaint(
        painter: _OrientationScenePainter(landscape: landscape),
      ),
    );
  }
}

class _OrientationScenePainter extends CustomPainter {
  const _OrientationScenePainter({required this.landscape});

  final bool landscape;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 3.0;
    final rMain = Radius.circular(4);
    final rMini = Radius.circular(3);
    if (landscape) {
      final mainW = size.width * 0.72;
      final sideX = mainW + gap;
      final sideW = size.width - sideX;
      final tileH = (size.height - gap * 2) / 3;
      _paintTile(
        canvas,
        Rect.fromLTWH(0, 0, mainW, size.height),
        rMain,
        const Color(0xff1898e0),
        true,
      );
      final colors = [
        const Color(0xfff4cf5d),
        const Color(0xffe06b98),
        const Color(0xff236a5c),
      ];
      for (var i = 0; i < 3; i++) {
        _paintTile(
          canvas,
          Rect.fromLTWH(sideX, i * (tileH + gap), sideW, tileH),
          rMini,
          colors[i],
          false,
        );
      }
    } else {
      final mainH = size.height * 0.70;
      final rowY = mainH + gap;
      final tileH = size.height - rowY;
      final tileW = (size.width - gap * 2) / 3;
      _paintTile(
        canvas,
        Rect.fromLTWH(0, 0, size.width, mainH),
        rMain,
        const Color(0xff1898e0),
        true,
      );
      final colors = [
        const Color(0xff236a5c),
        const Color(0xffe06b98),
        const Color(0xfff4cf5d),
      ];
      for (var i = 0; i < 3; i++) {
        _paintTile(
          canvas,
          Rect.fromLTWH(i * (tileW + gap), rowY, tileW, tileH),
          rMini,
          colors[i],
          false,
        );
      }
    }
  }

  void _paintTile(
    Canvas canvas,
    Rect rect,
    Radius radius,
    Color bg,
    bool primary,
  ) {
    final rr = RRect.fromRectAndRadius(rect, radius);
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(rect, Paint()..color = bg);
    final cx = rect.center.dx;
    final headR = (primary ? rect.shortestSide * 0.24 : rect.shortestSide * 0.28);
    final headY = rect.top + rect.height * (primary ? 0.48 : 0.44);
    final bodyPaint = Paint()
      ..color = primary ? const Color(0xfff5f8fa) : const Color(0xddffffff);
    canvas.drawCircle(Offset(cx, headY), headR, bodyPaint);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, rect.bottom + headR * 0.1),
        width: headR * 2.5,
        height: headR * 1.9,
      ),
      bodyPaint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OrientationScenePainter oldDelegate) =>
      oldDelegate.landscape != landscape;
}

class _RecordTitleDialog extends StatefulWidget {
  const _RecordTitleDialog({required this.strings});

  final Strings strings;

  @override
  State<_RecordTitleDialog> createState() => _RecordTitleDialogState();
}

class _RecordTitleDialogState extends State<_RecordTitleDialog> {
  final TextEditingController _edit = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _edit.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final actionColor = palette.accentText;
    final shadowColor = palette.brightness == Brightness.dark
        ? const Color(0x88000000)
        : const Color(0x33000000);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 348),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.panel.surface,
                boxShadow: [
                  BoxShadow(
                    color: shadowColor,
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      s('liveRecordAddTitle'),
                      style: Tg.text(
                        18,
                        color: palette.primaryText,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Stack(
                      alignment: AlignmentDirectional.centerStart,
                      children: [
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _edit,
                          builder: (_, val, _) => val.text.isEmpty
                              ? Text(
                                  s('liveRecordTitleHint'),
                                  style: Tg.text(
                                    14.5,
                                    color: palette.secondaryText,
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        TgEditableText(
                          key: const ValueKey('live_record_title_input'),
                          controller: _edit,
                          focusNode: _focus,
                          autofocus: true,
                          style: Tg.text(14.5, color: palette.primaryText),
                          cursorColor: actionColor,
                          backgroundCursorColor: palette.secondaryText,
                          onSubmitted: (_) =>
                              Navigator.pop(context, _edit.text.trim()),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(height: 1.5, color: actionColor),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TgButton(
                          label: s('cancel'),
                          radius: 6,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          onPressed: () => Navigator.pop(context),
                          child: Text(
                            s('cancel'),
                            style: Tg.text(
                              14,
                              color: actionColor,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        TgButton(
                          key: const ValueKey('live_record_start_btn'),
                          label: s('liveRecordStart'),
                          radius: 6,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          onPressed: () =>
                              Navigator.pop(context, _edit.text.trim()),
                          child: Text(
                            s('liveRecordStart'),
                            style: Tg.text(
                              14,
                              color: actionColor,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xffffffff)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(size.width * 0.22, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.74)
      ..lineTo(size.width * 0.78, size.height * 0.30);
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MicIconPainter extends CustomPainter {
  const _MicIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final fill = Paint()..color = const Color(0xffffffff);
    final stroke = Paint()
      ..color = const Color(0xffffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy - 3), width: 9.5, height: 15),
        const Radius.circular(5),
      ),
      fill,
    );
    canvas.drawArc(
      Rect.fromCenter(center: Offset(cx, cy - 1), width: 17, height: 16),
      0.15,
      2.84,
      false,
      stroke,
    );
    canvas.drawLine(Offset(cx, cy + 7), Offset(cx, cy + 11), stroke);
    canvas.drawLine(Offset(cx - 4.5, cy + 11), Offset(cx + 4.5, cy + 11), stroke);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
