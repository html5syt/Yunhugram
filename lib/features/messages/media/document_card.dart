import 'package:flutter/widgets.dart';

import '../../../ui/button.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';

(Color fill, Color fold) _extensionPalette(String extension, bool dark) =>
    switch (extension.toLowerCase()) {
      'pdf' || 'ppt' || 'pptx' => (
        dark ? const Color(0xffd6454c) : const Color(0xffe47272),
        const Color(0xffc94c4c),
      ),
      'zip' || 'rar' || '7z' || 'tar' || 'gz' => (
        dark ? const Color(0xffd99546) : const Color(0xffe6a94e),
        const Color(0xffcc8a36),
      ),
      'xls' || 'xlsx' || 'csv' => (
        dark ? const Color(0xff3ea34a) : const Color(0xff52b55b),
        const Color(0xff3e9647),
      ),
      'mp3' ||
      'm4a' ||
      'flac' ||
      'wav' ||
      'aac' ||
      'ogg' ||
      'opus' ||
      'wma' ||
      'amr' => (
        dark ? const Color(0xff7e64d6) : const Color(0xff8c72e0),
        const Color(0xff6b52bd),
      ),
      'mp4' || 'mkv' || 'mov' || 'webm' || 'avi' || 'ts' => (
        dark ? const Color(0xff3891c7) : const Color(0xff4da4db),
        const Color(0xff2e7cab),
      ),
      _ => (
        dark ? const Color(0xff3e7eba) : const Color(0xff5ba4db),
        const Color(0xff478bc0),
      ),
    };

/// Telegram 风格折角文件图标徽章（横竖屏通用）。
class _TelegramFileBadge extends StatelessWidget {
  const _TelegramFileBadge({
    required this.extension,
    required this.size,
    required this.dark,
    this.onTap,
    this.tapLabel,
  });

  final String extension;
  final double size;
  final bool dark;
  final VoidCallback? onTap;
  final String? tapLabel;

  @override
  Widget build(BuildContext context) {
    final (fill, fold) = _extensionPalette(extension, dark);
    final badgeText = extension.isEmpty
        ? 'FILE'
        : extension.toUpperCase().substring(
            0,
            extension.length > 5 ? 5 : extension.length,
          );
    final widget = SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _FileBadgePainter(
          fill: fill,
          fold: fold,
          label: badgeText,
          direction: Directionality.of(context),
          scale: MediaQuery.textScalerOf(context),
        ),
      ),
    );
    if (onTap == null) return widget;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Semantics(
          button: true,
          label: tapLabel ?? badgeText,
          child: widget,
        ),
      ),
    );
  }
}

class _FileBadgePainter extends CustomPainter {
  const _FileBadgePainter({
    required this.fill,
    required this.fold,
    required this.label,
    required this.direction,
    required this.scale,
  });

  final Color fill, fold;
  final String label;
  final TextDirection direction;
  final TextScaler scale;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = (w * 0.14).clamp(6.0, 14.0);
    final foldSize = w * 0.28;

    final body = Path()
      ..moveTo(r, 0)
      ..lineTo(w - foldSize, 0)
      ..lineTo(w, foldSize)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..close();
    canvas.drawPath(body, Paint()..color = fill);

    final corner = Path()
      ..moveTo(w - foldSize, 0)
      ..lineTo(w, foldSize)
      ..lineTo(w - foldSize + r * 0.4, foldSize)
      ..quadraticBezierTo(
        w - foldSize,
        foldSize,
        w - foldSize,
        foldSize - r * 0.4,
      )
      ..close();
    canvas.drawPath(corner, Paint()..color = fold);

    final fontSize = label.length >= 4 ? w * 0.20 : w * 0.24;
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: Tg.text(
          fontSize,
          color: const Color(0xffffffff),
          weight: FontWeight.w700,
        ),
      ),
      textDirection: direction,
      textScaler: scale,
      maxLines: 1,
    )..layout(maxWidth: w - 12);
    tp.paint(
      canvas,
      Offset((w - tp.width) / 2, h * 0.56 - tp.height / 2),
    );
    tp.dispose();
  }

  @override
  bool shouldRepaint(covariant _FileBadgePainter old) =>
      old.fill != fill ||
      old.fold != fold ||
      old.label != label ||
      old.direction != direction ||
      old.scale != scale;
}

/// 桌面横屏 Telegram 风格文件预览与打开卡片。
class DesktopMediaDocument extends StatelessWidget {
  const DesktopMediaDocument({
    required this.name,
    required this.extension,
    required this.description,
    required this.downloadLabel,
    required this.onDownload,
    this.secondaryLabel,
    this.onSecondary,
    this.busy = false,
    this.progress,
    super.key,
  });

  final String name, extension, description;
  final String? downloadLabel;
  final VoidCallback? onDownload;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final bool busy;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final amoled = palette.isAmoledNight;
    final surface = amoled
        ? const Color(0xff000000)
        : (dark ? const Color(0xff17212b) : const Color(0xffffffff));
    final border = amoled
        ? const Color(0xff222222)
        : (dark ? const Color(0xff243241) : const Color(0xffe5e9ef));
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400, minWidth: 320),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x52000000),
                  blurRadius: 28,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _TelegramFileBadge(
                        extension: extension,
                        size: 72,
                        dark: dark,
                        onTap: busy ? null : onDownload,
                        tapLabel: downloadLabel,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Tg.text(
                                15,
                                color: palette.primaryText,
                                weight: FontWeight.w600,
                              ),
                            ),
                            if (description.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                description,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tg.text(13, color: palette.secondaryText),
                              ),
                            ],
                            if (busy) ...[
                              const SizedBox(height: 10),
                              _InlineProgressBar(
                                progress: progress,
                                accent: palette.accentText,
                                track: palette.divider,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (!busy &&
                      (downloadLabel != null || secondaryLabel != null)) ...[
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (secondaryLabel case final secLabel?)
                          TgButton(
                            key: const ValueKey('media_doc_secondary_btn'),
                            label: secLabel,
                            radius: 8,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            onPressed: onSecondary,
                            child: Text(
                              secLabel,
                              style: Tg.text(
                                13.5,
                                color: palette.secondaryText,
                                weight: FontWeight.w500,
                              ),
                            ),
                          ),
                        if (secondaryLabel != null && downloadLabel != null)
                          const SizedBox(width: 8),
                        if (downloadLabel case final primLabel?)
                          TgButton(
                            key: const ValueKey('media_doc_primary_btn'),
                            label: primLabel,
                            radius: 8,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            onPressed: onDownload,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: palette.accentText.withValues(
                                  alpha: 0.14,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                child: Text(
                                  primLabel,
                                  style: Tg.text(
                                    13.5,
                                    color: palette.accentText,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 移动竖屏 Telegram 风格文件预览与外部程序打开页。
class MobileMediaDocument extends StatelessWidget {
  const MobileMediaDocument({
    required this.name,
    required this.extension,
    required this.description,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
    this.busy = false,
    this.progress,
    super.key,
  });

  final String name, extension, description;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final bool busy;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final accent = palette.accentText;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.isAmoledNight
                  ? const Color(0xff000000)
                  : const Color(0xff17212b),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0x22ffffff)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _TelegramFileBadge(
                    extension: extension,
                    size: 84,
                    dark: true,
                    onTap: busy ? null : onPrimary,
                    tapLabel: primaryLabel,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    name,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Tg.text(
                      16,
                      color: const Color(0xffffffff),
                      weight: FontWeight.w600,
                    ),
                  ),
                  if (description.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Tg.text(13, color: const Color(0xff9aa8b6)),
                    ),
                  ],
                  const SizedBox(height: 20),
                  if (busy) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const TgProgress(color: Color(0xffffffff), size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _InlineProgressBar(
                            progress: progress,
                            accent: accent,
                            track: const Color(0x33ffffff),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    if (primaryLabel case final label?)
                      SizedBox(
                        width: double.infinity,
                        child: TgButton(
                          key: const ValueKey('media_mobile_open_btn'),
                          label: label,
                          radius: 12,
                          padding: EdgeInsets.zero,
                          onPressed: onPrimary,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Center(
                                child: Text(
                                  label,
                                  style: Tg.text(
                                    14.5,
                                    color: const Color(0xffffffff),
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (secondaryLabel case final secLabel?) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: TgButton(
                          key: const ValueKey('media_mobile_save_btn'),
                          label: secLabel,
                          radius: 12,
                          padding: EdgeInsets.zero,
                          onPressed: onSecondary,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0x16ffffff),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              child: Center(
                                child: Text(
                                  secLabel,
                                  style: Tg.text(
                                    13.5,
                                    color: const Color(0xffd7e1ec),
                                    weight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineProgressBar extends StatelessWidget {
  const _InlineProgressBar({
    required this.progress,
    required this.accent,
    required this.track,
  });

  final double? progress;
  final Color accent;
  final Color track;

  @override
  Widget build(BuildContext context) {
    final value = progress?.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 5,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: track),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value ?? 0.35,
              child: ColoredBox(color: accent),
            ),
          ],
        ),
      ),
    );
  }
}
