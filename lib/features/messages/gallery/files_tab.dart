import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import 'local_media_source.dart';

/// 参照 Telegram Android `ChatAttachAlertDocumentLayout` 的文件选择页签。
class AttachFilesTab extends StatelessWidget {
  const AttachFilesTab({
    required this.strings,
    required this.loading,
    required this.recentFiles,
    required this.onBrowseStorage,
    required this.onBrowseMediaAsFile,
    required this.onPickRecentFile,
    super.key,
  });

  final Strings strings;
  final bool loading;
  final List<LocalMediaEntry> recentFiles;
  final VoidCallback onBrowseStorage;
  final VoidCallback onBrowseMediaAsFile;
  final ValueChanged<LocalMediaEntry> onPickRecentFile;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 92),
      children: [
        _ActionTile(
          key: const ValueKey('attach_browse_storage'),
          icon: 'msg_input_attach2',
          iconBg: p.accentText,
          title: strings('attachBrowseStorage'),
          subtitle: strings('attachBrowseStorageSub'),
          onTap: onBrowseStorage,
        ),
        const SizedBox(height: 6),
        _ActionTile(
          key: const ValueKey('attach_browse_media_file'),
          icon: 'msg_gallery',
          iconBg: const Color(0xff2aa85e),
          title: strings('attachBrowseMediaAsFile'),
          subtitle: strings('attachBrowseMediaAsFileSub'),
          onTap: onBrowseMediaAsFile,
        ),
        if (loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: TgProgress()),
          )
        else if (recentFiles.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
            child: Text(
              strings('attachRecentFiles'),
              style: Tg.text(
                13,
                color: p.accentText,
                weight: FontWeight.w600,
              ),
            ),
          ),
          for (final file in recentFiles)
            _FileRow(entry: file, onTap: () => onPickRecentFile(file)),
        ],
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final String icon, title, subtitle;
  final Color iconBg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: TgButton(
        label: title,
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onPressed: onTap,
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: iconBg,
                shape: BoxShape.circle,
              ),
              child: SizedBox.square(
                dimension: 40,
                child: Center(
                  child: TgIcon(icon, size: 22, color: const Color(0xffffffff)),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(
                      15.5,
                      color: p.primaryText,
                      weight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(12.5, color: p.secondaryText),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({required this.entry, required this.onTap});

  final LocalMediaEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return TgButton(
      label: entry.name,
      radius: 12,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      onPressed: onTap,
      child: Row(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: p.accentText.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SizedBox.square(
              dimension: 40,
              child: Center(
                child: TgIcon('msg_input_attach2', size: 20, color: p.accentText),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tg.text(14.5, color: p.primaryText),
                ),
                const SizedBox(height: 2),
                Text(
                  formatAttachFileSize(entry.bytes),
                  style: Tg.text(12, color: p.secondaryText),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
