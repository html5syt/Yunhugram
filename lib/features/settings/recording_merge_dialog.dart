import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import '../../ui/toast.dart';
import '../live/live_record_merge_options.dart';

/// 在应用设置-高级设置中打开独立合并对话框：
/// 允许用户选择通话录制的操作记录文件（`session.yhrec.json`），按需选择格式、单/多轨与分辨率后导出，
/// 全程保留全部原始分轨文件与操作记录。
Future<void> showRecordingMergeDialog({
  required BuildContext context,
  required CoreClient client,
  required Strings strings,
  Future<String?> Function()? pickManifestPath,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: strings('mergeCallRecording'),
  barrierColor: const Color(0x88000000),
  transitionDuration: const Duration(milliseconds: 160),
  pageBuilder: (_, _, _) => _RecordingMergeDialog(
    client: client,
    strings: strings,
    pickManifestPath: pickManifestPath,
  ),
  transitionBuilder: (_, anim, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
    child: child,
  ),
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
  bool _merging = false;
  String? _error;
  String? _resultPath;

  Future<void> _chooseFile() async {
    if (_merging) return;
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
    setState(() {
      _manifestPath = path!.trim();
      _summary = null;
      _error = null;
      _resultPath = null;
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
        _error = '$e';
        _loadingInspect = false;
      });
    }
  }

  Future<void> _startMerge() async {
    if (_merging || _manifestPath.isEmpty) return;
    setState(() {
      _merging = true;
      _error = null;
      _resultPath = null;
    });
    try {
      final res = await widget.client.request('callRecordMerge', {
        'manifestPath': _manifestPath,
        'format': _format,
        'singleTrack': _singleTrack,
        'resolution': _resolution,
        'fps': 24,
      });
      if (!mounted) return;
      final outPath = (res['outputPath'] as String?)?.trim() ?? '';
      setState(() {
        _merging = false;
        _resultPath = outPath;
      });
      showTgToast(
        context,
        widget.strings('mergeOutputSaved').replaceFirst('{path}', outPath),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _merging = false;
        _error = '$e';
      });
      showTgToast(context, widget.strings('liveRecordMergeFailed'), error: true);
    }
  }

  String _formatDuration(int ms) {
    final secs = (ms / 1000).round();
    final m = secs ~/ 60;
    final s = secs % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final accent = palette.accentText;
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

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 640),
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
                      onTap: _chooseFile,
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
                                      ? s('mergeSelectManifest')
                                      : _manifestPath,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Tg.text(
                                    13,
                                    color: _manifestPath.isEmpty
                                        ? accent
                                        : palette.primaryText,
                                    weight: _manifestPath.isEmpty
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                s('mergeSelectManifest'),
                                style: Tg.text(
                                  12.5,
                                  color: accent,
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
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: Tg.text(12.5, color: palette.errorText),
                      ),
                    ],
                    if (_resultPath != null && _resultPath!.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        s('mergeOutputSaved').replaceFirst('{path}', _resultPath!),
                        style: Tg.text(12.5, color: accent),
                      ),
                    ],
                    const SizedBox(height: 18),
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
                          onPressed: _merging
                              ? null
                              : () => Navigator.pop(context),
                          child: Text(
                            s('cancel'),
                            style: Tg.text(
                              14,
                              color: accent,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TgButton(
                          key: const ValueKey('merge_start_btn'),
                          label: s('mergeStartAction'),
                          radius: 6,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          onPressed: (_merging || _manifestPath.isEmpty || _summary == null)
                              ? null
                              : _startMerge,
                          child: Text(
                            _merging
                                ? s('liveRecordMerging')
                                : s('mergeStartAction'),
                            style: Tg.text(
                              14,
                              color: (_merging || _manifestPath.isEmpty || _summary == null)
                                  ? palette.secondaryText
                                  : accent,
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
