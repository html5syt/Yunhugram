import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import '../../ui/toast.dart';
import '../live/live_record_merge_options.dart';
import 'recording_merge_manager.dart';

/// 在应用设置-高级设置中打开独立合并对话框：
/// 支持选择操作记录文件、后台异步合并实时进度展示、暂停/继续、取消与收起到贴边悬浮窗，
/// 全程保留全部原始分轨文件与操作记录。
Future<void> showRecordingMergeDialog({
  required BuildContext context,
  required CoreClient client,
  required Strings strings,
  Future<String?> Function()? pickManifestPath,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: false,
  barrierLabel: strings('mergeCallRecording'),
  barrierColor: const Color(0x88000000),
  transitionDuration: const Duration(milliseconds: 180),
  pageBuilder: (_, _, _) => _RecordingMergeDialog(
    client: client,
    strings: strings,
    pickManifestPath: pickManifestPath,
  ),
  transitionBuilder: (_, anim, _, child) {
    final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
        child: child,
      ),
    );
  },
);

class _RecordingMergeDialog extends StatefulWidget {
  const _RecordingMergeDialog({
    required this.client,
    required this.strings,
    this.pickManifestPath,
  });

  final CoreClient client;
  final Strings strings;
  final Future<String?> Function()? pickManifestPath;

  @override
  State<_RecordingMergeDialog> createState() => _RecordingMergeDialogState();
}

class _RecordingMergeDialogState extends State<_RecordingMergeDialog> {
  String _manifestPath = '';
  Map<String, dynamic>? _summary;
  String _format = 'mp4';
  bool _singleTrack = true;
  String _resolution = '1080p';
  bool _loadingInspect = false;
  String? _inspectError;

  RecordingMergeManager get _mgr => RecordingMergeManager.instance;

  @override
  void initState() {
    super.initState();
    _mgr.attachClient(widget.client);
    if (_mgr.hasJob && _mgr.manifestPath.isNotEmpty) {
      _manifestPath = _mgr.manifestPath;
      _format = _mgr.format;
      _singleTrack = _mgr.singleTrack;
    }
  }

  Future<void> _chooseFile() async {
    if (_mgr.isActive) return;
    String? path;
    if (widget.pickManifestPath != null) {
      path = await widget.pickManifestPath!();
    } else {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: '通话录制操作记录 (session.yhrec.json)',
            extensions: ['json'],
          ),
        ],
      );
      path = file?.path;
    }
    if (path == null || path.trim().isEmpty || !mounted) return;
    if (!_mgr.isActive && _mgr.hasJob) {
      _mgr.clearFinished();
    }
    setState(() {
      _manifestPath = path!.trim();
      _summary = null;
      _inspectError = null;
      _loadingInspect = true;
    });
    try {
      final info = await widget.client.request('callRecordInspect', {
        'manifestPath': _manifestPath,
      });
      if (!mounted) return;
      setState(() {
        _summary = info;
        _loadingInspect = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _inspectError = '$e';
        _loadingInspect = false;
      });
    }
  }

  Future<void> _startMerge() async {
    if (_mgr.isActive || _manifestPath.isEmpty) return;
    final ok = await _mgr.startMerge(
      client: widget.client,
      manifestPath: _manifestPath,
      format: _format,
      singleTrack: _singleTrack,
      resolution: _resolution,
      fps: 60,
    );
    if (!ok && mounted) {
      showTgToast(context, widget.strings('liveRecordMergeFailed'), error: true);
    }
  }

  String _formatDuration(int ms) {
    final secs = (ms / 1000).round();
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _stateTitle(Strings s, String st) => switch (st) {
    'running' => s('mergeStateRunning'),
    'paused' => s('mergeStatePaused'),
    'completed' => s('mergeStateCompleted'),
    'cancelled' => s('mergeStateCancelled'),
    'failed' => s('mergeStateFailed'),
    _ => s('mergeCallRecording'),
  };

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final accent = palette.accentText;

    return ListenableBuilder(
      listenable: _mgr,
      builder: (context, _) {
        final summary = _summary;
        final summaryText = summary == null
            ? null
            : s('mergeInspectSummary')
                .replaceFirst(
                  '{duration}',
                  _formatDuration((summary['durationMs'] as num?)?.toInt() ?? 0),
                )
                .replaceFirst(
                  '{video}',
                  '${(summary['videoTrackCount'] as num?)?.toInt() ?? 0}',
                )
                .replaceFirst(
                  '{audio}',
                  '${(summary['audioTrackCount'] as num?)?.toInt() ?? 0}',
                )
                .replaceFirst(
                  '{members}',
                  '${(summary['participantCount'] as num?)?.toInt() ?? 0}',
                );
        final jobActive = _mgr.isActive;
        final jobHasProgress = _mgr.hasJob;
        final pct = (_mgr.progress * 100).round().clamp(0, 100);

        void handleOutsideTap() {
          if (_mgr.hasJob) {
            _mgr.minimizeToFloating();
          }
          Navigator.of(context).pop();
        }

        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('merge_dialog_barrier'),
                behavior: HitTestBehavior.translucent,
                onTap: handleOutsideTap,
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 428, maxHeight: 660),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.panel.surface,
                        boxShadow: [
                          BoxShadow(
                            color: palette.brightness == Brightness.dark
                                ? const Color(0x88000000)
                                : const Color(0x33000000),
                            blurRadius: 28,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                        Text(
                          s('mergeCallRecording'),
                          style: Tg.text(
                            18,
                            color: palette.primaryText,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          s('mergeSelectManifestHint'),
                          style: Tg.text(13, color: palette.secondaryText),
                        ),
                        const SizedBox(height: 14),
                        GestureDetector(
                          key: const ValueKey('merge_pick_manifest_btn'),
                          behavior: HitTestBehavior.opaque,
                          onTap: jobActive ? null : _chooseFile,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: palette.groupedSurface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: palette.divider),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 11,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _manifestPath.isEmpty
                                          ? s('mergeNoFileSelected')
                                          : _manifestPath,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Tg.text(
                                        13,
                                        color: _manifestPath.isEmpty
                                            ? palette.secondaryText
                                            : palette.primaryText,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    _manifestPath.isEmpty
                                        ? s('mergeChooseFile')
                                        : s('mergeReselectFile'),
                                    style: Tg.text(
                                      13,
                                      color: jobActive
                                          ? palette.secondaryText
                                          : accent,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (_loadingInspect) ...[
                          const SizedBox(height: 10),
                          Text(
                            '...',
                            style: Tg.text(13, color: palette.secondaryText),
                          ),
                        ],
                        if (summaryText != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            summaryText,
                            style: Tg.text(13, color: palette.primaryText),
                          ),
                        ],
                        if (!jobHasProgress) ...[
                          const SizedBox(height: 16),
                          RecordingMergeOptionsPanel(
                            strings: s,
                            format: _format,
                            singleTrack: _singleTrack,
                            resolution: _resolution,
                            onFormatChanged: (v) => setState(() => _format = v),
                            onSingleTrackChanged: (v) =>
                                setState(() => _singleTrack = v),
                            onResolutionChanged: (v) =>
                                setState(() => _resolution = v),
                          ),
                        ],
                        if (jobHasProgress) ...[
                          const SizedBox(height: 16),
                          DecoratedBox(
                            key: const ValueKey('merge_progress_panel'),
                            decoration: BoxDecoration(
                              color: palette.groupedSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: palette.divider),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _stateTitle(s, _mgr.state),
                                          style: Tg.text(
                                            14,
                                            color: palette.primaryText,
                                            weight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '$pct%',
                                        style: Tg.text(
                                          13.5,
                                          color: accent,
                                          weight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: SizedBox(
                                      height: 7,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          ColoredBox(color: palette.divider),
                                          FractionallySizedBox(
                                            alignment: Alignment.centerLeft,
                                            widthFactor:
                                                _mgr.progress.clamp(0.0, 1.0),
                                            child: ColoredBox(
                                              color: _mgr.state == 'failed'
                                                  ? palette.errorText
                                                  : accent,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (_mgr.totalMs > 0) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      '${_formatDuration(_mgr.currentMs)} / ${_formatDuration(_mgr.totalMs)}',
                                      style: Tg.text(
                                        12,
                                        color: palette.secondaryText,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (_inspectError != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _inspectError!,
                            style: Tg.text(12.5, color: palette.errorText),
                          ),
                        ],
                        if (_mgr.error.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            _mgr.error,
                            style: Tg.text(12.5, color: palette.errorText),
                          ),
                        ],
                        if (_mgr.state == 'completed' &&
                            _mgr.outputPath.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            s('mergeOutputSaved')
                                .replaceFirst('{path}', _mgr.outputPath),
                            style: Tg.text(12.5, color: accent),
                          ),
                        ],
                        const SizedBox(height: 18),
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (jobActive) ...[
                              TgButton(
                                key: const ValueKey('merge_minimize_btn'),
                                label: s('mergeMinimizeFloating'),
                                radius: 6,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                onPressed: () {
                                  _mgr.minimizeToFloating();
                                  Navigator.pop(context);
                                },
                                child: Text(
                                  s('mergeMinimizeFloating'),
                                  style: Tg.text(
                                    13.5,
                                    color: palette.primaryText,
                                    weight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              TgButton(
                                key: const ValueKey('merge_pause_resume_btn'),
                                label: _mgr.isPaused
                                    ? s('mergeResumeAction')
                                    : s('mergePauseAction'),
                                radius: 6,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                onPressed: () => unawaited(
                                  _mgr.isPaused
                                      ? _mgr.resume()
                                      : _mgr.pause(),
                                ),
                                child: Text(
                                  _mgr.isPaused
                                      ? s('mergeResumeAction')
                                      : s('mergePauseAction'),
                                  style: Tg.text(
                                    13.5,
                                    color: accent,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              TgButton(
                                key: const ValueKey('merge_cancel_job_btn'),
                                label: s('mergeCancelAction'),
                                radius: 6,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                onPressed: () => unawaited(_mgr.cancel()),
                                child: Text(
                                  s('mergeCancelAction'),
                                  style: Tg.text(
                                    13.5,
                                    color: palette.errorText,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ] else ...[
                              TgButton(
                                label: s('mergeClose'),
                                radius: 6,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                onPressed: () {
                                  if (_mgr.hasJob) _mgr.clearFinished();
                                  Navigator.pop(context);
                                },
                                child: Text(
                                  s('mergeClose'),
                                  style: Tg.text(
                                    14,
                                    color: accent,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              TgButton(
                                key: const ValueKey('merge_start_btn'),
                                label: s('mergeStartAction'),
                                radius: 6,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                onPressed: (_manifestPath.isEmpty ||
                                        _summary == null)
                                    ? null
                                    : _startMerge,
                                child: Text(
                                  s('mergeStartAction'),
                                  style: Tg.text(
                                    14,
                                    color: (_manifestPath.isEmpty ||
                                            _summary == null)
                                        ? palette.secondaryText
                                        : accent,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
          ],
        );
      },
    );
  }
}
