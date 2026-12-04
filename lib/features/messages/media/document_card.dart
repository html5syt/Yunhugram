import 'package:flutter/widgets.dart';

import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';

/// 桌面媒体查看器的 340×116 文件卡片。标签和底板同一画布绘制。
class DesktopMediaDocument extends StatelessWidget {
  const DesktopMediaDocument({
    required this.name,
    required this.extension,
    required this.description,
    required this.downloadLabel,
    required this.onDownload,
    super.key,
  });

  final String name, extension, description;
  final String? downloadLabel;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final direction = Directionality.of(context);
    final scale = MediaQuery.textScalerOf(context);
    final dark = palette.brightness == Brightness.dark;
    final (fill, fold) = switch (extension) {
      'pdf' || 'ppt' || 'pptx' => (
        dark ? const Color(0xffd6454c) : const Color(0xffe47272),
        const Color(0xffd55959),
      ),
      'zip' || 'rar' || '7z' || 'tar' || 'gz' => (
        dark ? const Color(0xffd99546) : const Color(0xffefc274),
        const Color(0xffe8a659),
      ),
      'xls' || 'xlsx' || 'csv' => (
        dark ? const Color(0xff3ea34a) : const Color(0xff5fbe67),
        const Color(0xff49a957),
      ),
      _ => (
        dark ? const Color(0xff3e7eba) : const Color(0xff72b1df),
        const Color(0xff599dcf),
      ),
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: SizedBox(
          width: 340,
          height: 116,
          child: Semantics(
            label: '$name\n$description',
            container: true,
            explicitChildNodes: true,
            child: CustomPaint(
              painter: _DocumentPaint(
                name,
                extension,
                description,
                fill,
                palette,
                direction,
                scale,
              ),
              child: Stack(
                children: [
                  PositionedDirectional(
                    start: 73,
                    top: 18,
                    child: Image.asset(
                      'assets/telegram/desktop_media_file_corner.png',
                      width: 25,
                      height: 25,
                      color: fold,
                      matchTextDirection: true,
                      excludeFromSemantics: true,
                    ),
                  ),
                  if (downloadLabel case final label?)
                    PositionedDirectional(
                      start: 112,
                      end: 12,
                      top: 64,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TgButton(
                          label: label,
                          onPressed: onDownload,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 10,
                          ),
                          child: ExcludeSemantics(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tg.text(13, color: palette.accentText),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DocumentPaint extends CustomPainter {
  const _DocumentPaint(
    this.name,
    this.ext,
    this.description,
    this.fill,
    this.palette,
    this.direction,
    this.scale,
  );
  final String name, ext, description;
  final Color fill;
  final TgPalette palette;
  final TextDirection direction;
  final TextScaler scale;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = palette.brightness == Brightness.dark;
    final bg = dark ? const Color(0xff17212b) : const Color(0xffffffff);
    final paint = Paint()..color = bg;
    canvas.drawRect(Offset.zero & size, paint);
    final ltr = direction == TextDirection.ltr;
    final iconX = ltr ? 18.0 : size.width - 98;
    canvas.drawRect(Rect.fromLTWH(iconX, 18, 80, 80), paint..color = fill);
    final foldX = ltr ? iconX + 55 : iconX;
    canvas.drawRect(Rect.fromLTWH(foldX, 18, 25, 25), paint..color = bg);
    final remaining = size.width - 134;
    if (remaining <= 0) return;
    void line(
      String value,
      TextStyle style,
      double x,
      double y,
      double width, {
      bool center = false,
    }) {
      final text = TextPainter(
        text: TextSpan(text: value, style: style),
        textDirection: direction,
        textScaler: scale,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: width);
      text.paint(
        canvas,
        Offset(
          x +
              (center
                  ? (width - text.width) / 2
                  : ltr
                  ? 0
                  : width - text.width),
          y,
        ),
      );
      text.dispose();
    }

    line(
      ext,
      Tg.text(18, color: const Color(0xffffffff), weight: FontWeight.w600),
      iconX + 10,
      53,
      60,
      center: true,
    );
    line(
      name,
      Tg.text(14, color: palette.primaryText, weight: FontWeight.w600),
      ltr ? 116 : 18,
      22,
      remaining,
    );
    line(
      description,
      Tg.text(13, color: palette.secondaryText),
      ltr ? 116 : 18,
      47,
      remaining,
    );
  }

  @override
  bool shouldRepaint(_DocumentPaint old) =>
      old.name != name ||
      old.ext != ext ||
      old.description != description ||
      old.fill != fill ||
      old.palette != palette ||
      old.direction != direction ||
      old.scale != scale;
}
