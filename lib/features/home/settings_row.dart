import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';

import '../../ui/button.dart';
import '../../ui/theme.dart';

/// 对应 Telegram 设置行的尺寸；图标底板由画布绘制。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    required this.title,
    this.icon,
    this.colors,
    this.subtitle,
    this.value,
    this.onTap,
    super.key,
  });
  final String title;
  final String? icon, subtitle, value;
  final (int, int)? colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: subtitle == null ? 50 : 60),
      child: TgButton(
        onPressed: onTap,
        padding: const EdgeInsetsDirectional.fromSTEB(
          18,
          4,
          20,
          4,
        ).resolve(Directionality.of(context)),
        child: Row(
          children: [
            if (icon case final icon?) ...[
              SizedBox.square(
                dimension: 28,
                child: CustomPaint(
                  painter: _IconBackground(
                    colors!,
                    p.brightness == Brightness.dark,
                  ),
                  child: Center(
                    child: VectorGraphic(
                      loader: AssetBytesLoader(
                        'assets/telegram/settings_$icon.vec',
                      ),
                      width: 24,
                      height: 24,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 18),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(16, color: p.primaryText),
                  ),
                  if (subtitle case final subtitle?) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tg.text(13, color: p.secondaryText),
                    ),
                  ],
                ],
              ),
            ),
            if (value case final value?) ...[
              const SizedBox(width: 20),
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tg.text(16, color: p.accentText),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IconBackground extends CustomPainter {
  const _IconBackground(this.colors, this.dark);
  final (int, int) colors;
  final bool dark;
  static const _edge = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x4dffffff), Color(0x00ffffff), Color(0x1affffff)],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final background = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    final fill = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(colors.$1), Color(colors.$2)],
    );
    canvas.drawRRect(background, Paint()..shader = fill.createShader(rect));
    if (dark) {
      canvas.drawRRect(
        background.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = _edge.createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_IconBackground old) =>
      colors != old.colors || dark != old.dark;
}
