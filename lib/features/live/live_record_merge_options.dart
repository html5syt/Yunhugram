import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/theme/theme.dart';

/// 合并录制文件时共用的参数选项（容器格式、是否合并单轨、单轨输出分辨率）。
class RecordingMergeOptionsPanel extends StatelessWidget {
  const RecordingMergeOptionsPanel({
    required this.strings,
    required this.format,
    required this.singleTrack,
    required this.resolution,
    required this.onFormatChanged,
    required this.onSingleTrackChanged,
    required this.onResolutionChanged,
    super.key,
  });

  final Strings strings;
  final String format;
  final bool singleTrack;
  final String resolution;
  final ValueChanged<String> onFormatChanged;
  final ValueChanged<bool> onSingleTrackChanged;
  final ValueChanged<String> onResolutionChanged;

  static const _formats = <(String, String)>[
    ('mkv', 'MKV'),
    ('mp4', 'MP4'),
    ('ts', 'MPEG-TS'),
  ];

  static const _resolutions = <(String, String)>[
    ('720p', '720p'),
    ('1080p', '1080p'),
    ('1440p', '1440p'),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final accent = palette.accentText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          strings('liveRecordMergeFormat'),
          style: Tg.text(13, color: palette.secondaryText, weight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < _formats.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _OptionChip(
                  key: ValueKey('live_record_fmt_${_formats[i].$1}'),
                  label: _formats[i].$2,
                  selected: format == _formats[i].$1,
                  accent: accent,
                  onTap: () => onFormatChanged(_formats[i].$1),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        GestureDetector(
          key: const ValueKey('live_record_single_track_switch'),
          behavior: HitTestBehavior.opaque,
          onTap: () => onSingleTrackChanged(!singleTrack),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings('liveRecordMergeSingleTrack'),
                      style: Tg.text(14, color: palette.primaryText),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      strings('liveRecordMergeSingleTrackHint'),
                      style: Tg.text(12, color: palette.secondaryText),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              TgSwitchMark(checked: singleTrack),
            ],
          ),
        ),
        if (singleTrack) ...[
          const SizedBox(height: 14),
          Text(
            strings('liveRecordMergeResolution'),
            style: Tg.text(13, color: palette.secondaryText, weight: FontWeight.w500),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < _resolutions.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _OptionChip(
                    key: ValueKey('live_record_res_${_resolutions[i].$1}'),
                    label: _resolutions[i].$2,
                    selected: resolution == _resolutions[i].$1,
                    accent: accent,
                    onTap: () => onResolutionChanged(_resolutions[i].$1),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.14) : palette.groupedSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? accent : palette.divider,
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Tg.text(
            13,
            color: selected ? accent : palette.primaryText,
            weight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
