import 'package:flutter/widgets.dart';
import '../theme/theme.dart';
import 'desktop_text.dart';
import 'text_layout.dart';

/// 按 `AvatarDrawable` 绘制渐变底色和首字。非数字账号编号也始终对应同一组颜色。
class AvatarLayout {
  final _text = TgTextLayout();
  Shader? _gradient;
  (String, String, double, CellEnvironment, bool)? _key;
  static final _space = RegExp(r'\s+');
  static const _colors = [
    (0xffff845e, 0xffd45246),
    (0xfffebb5b, 0xfff68136),
    (0xffb694f9, 0xff6c61df),
    (0xff9ad164, 0xff46ba43),
    (0xff5bcbe3, 0xff359ad4),
    (0xff5caffa, 0xff408acf),
    (0xffff8aac, 0xffd95574),
  ];

  void layout(
    String id,
    String title,
    double size,
    CellEnvironment env, {
    bool desktop = false,
  }) {
    final key = (id, title, size, env, desktop);
    if (_key == key) return;
    _key = key;
    final raw = id.split(':').last;
    final colorId =
        int.tryParse(raw) ??
        raw.codeUnits.fold<int>(0, (a, b) => (31 * a + b) & 0x7fffffff);
    final (top, bottom) = _colors[colorId.abs() % _colors.length];
    _gradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(top), Color(bottom)],
    ).createShader(Rect.fromLTWH(0, 0, size, size));
    final words = title
        .trim()
        .split(_space)
        .where((w) => w.isNotEmpty)
        .toList();
    String initial(String w) =>
        String.fromCharCode(w.runes.first).toUpperCase();
    final initials = words.isEmpty
        ? ''
        : initial(words.first) + (words.length > 1 ? initial(words.last) : '');
    _text.layout(
      initials,
      desktop
          ? tgDesktopText(
              (size * 13 / 33).floorToDouble(),
              Tg.background,
              semibold: true,
            )
          : Tg.text(size * .42, color: Tg.background, weight: FontWeight.w500),
      (
        scale: TextScaler.noScaling,
        direction: env.direction,
        locale: env.locale,
      ),
      size,
    );
  }

  void paint(Canvas canvas, Rect rect, Paint paint) {
    canvas.save();
    canvas.translate(rect.left, rect.top);
    final radius = rect.width / 2;
    canvas.drawCircle(
      Offset(radius, radius),
      radius,
      paint..shader = _gradient,
    );
    paint.shader = null;
    _text.paint(
      canvas,
      Offset(radius - _text.width / 2, radius - _text.height / 2),
    );
    canvas.restore();
  }

  void dispose() => _text.dispose();
}
