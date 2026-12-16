import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 统一的 Telegram 风格上下文菜单矢量图标，保证所有菜单项线条粗细与视觉一致。
enum TgMenuGlyph {
  reply,
  forward,
  fullscreen,
  select,
  selectRange,
  copy,
  copyLink,
  edit,
  history,
  delete,
  media,
  download,
  pin,
  unpin,
  mute,
  unmute,
  check,
  newWindow,
  info,
  search,
  refresh,
  members,
  addMember,
  bot,
  shield,
  settings,
  logout,
  folder,
  camera,
  file,
  sort,
  favorite,
}

/// 按菜单图标名称与动作键映射到对应的矢量图标枚举。
TgMenuGlyph? tgMenuGlyphForIcon(String icon, {String key = ''}) {
  if (key == 'selectRange') return TgMenuGlyph.selectRange;
  if (key == 'editHistory') return TgMenuGlyph.history;
  if (key == 'newWindow') return TgMenuGlyph.newWindow;
  if (key == 'copyLink') return TgMenuGlyph.copyLink;
  if (key == 'unpin') return TgMenuGlyph.unpin;
  if (key == 'addExpression') return TgMenuGlyph.favorite;
  return switch (icon) {
    'menu_copy_s' || 'msg_copy' => TgMenuGlyph.copy,
    'bot_link' || 'msg_link' => TgMenuGlyph.copyLink,
    'msg_edit' => TgMenuGlyph.edit,
    'msg_delete' => TgMenuGlyph.delete,
    'msg_gallery' || 'msg_photo' || 'msg_photos' => TgMenuGlyph.media,
    'msg_download' || 'msg_saved' => TgMenuGlyph.download,
    'msg_pin' => TgMenuGlyph.pin,
    'msg_unpin' => TgMenuGlyph.unpin,
    'msg_mute' => TgMenuGlyph.mute,
    'msg_unmute' => TgMenuGlyph.unmute,
    'ic_ab_done' || 'msg_markread' || 'msg_markunread' => TgMenuGlyph.check,
    'msg_openprofile' || 'msg_info' => TgMenuGlyph.info,
    'msg_search' => TgMenuGlyph.search,
    'msg_retry' => TgMenuGlyph.refresh,
    'msg_groups' || 'msg_contacts' => TgMenuGlyph.members,
    'msg_addcontact' => TgMenuGlyph.addMember,
    'msg_addbot' || 'msg_bot' => TgMenuGlyph.bot,
    'msg_permissions' || 'msg_admins' => TgMenuGlyph.shield,
    'msg_settings' => TgMenuGlyph.settings,
    'msg_leave' => TgMenuGlyph.logout,
    'msg_folders' || 'msg_archive' => TgMenuGlyph.folder,
    'msg_camera' => TgMenuGlyph.camera,
    'msg_file' || 'msg_media' => TgMenuGlyph.file,
    'msg_contacts_time' || 'msg_contacts_name' => TgMenuGlyph.sort,
    'msg_arrow_forward' || 'msg_forward' => TgMenuGlyph.forward,
    'msg_reply' => TgMenuGlyph.reply,
    'msg_select' => TgMenuGlyph.select,
    'msg_openin' => TgMenuGlyph.newWindow,
    'msg_fave' || 'msg_fave_add' => TgMenuGlyph.favorite,
    _ => null,
  };
}

/// 在指定矩形区域内按统一线宽绘制 Telegram 风格菜单矢量图标。
void paintTgMenuGlyph(
  Canvas canvas,
  Rect rect,
  TgMenuGlyph glyph,
  Color color,
) {
  final s = rect.shortestSide;
  final scale = s / 24.0;
  canvas.save();
  canvas.translate(
    rect.left + (rect.width - s) / 2,
    rect.top + (rect.height - s) / 2,
  );
  canvas.scale(scale, scale);

  final stroke = Paint()
    ..isAntiAlias = true
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.8
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  switch (glyph) {
    case TgMenuGlyph.reply:
      canvas.drawPath(
        Path()
          ..moveTo(9.5, 6.2)
          ..lineTo(4.2, 11.2)
          ..lineTo(9.5, 16.2),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(4.8, 11.2)
          ..lineTo(14.0, 11.2)
          ..cubicTo(17.8, 11.2, 19.8, 13.4, 19.8, 17.6),
        stroke,
      );
    case TgMenuGlyph.forward:
      canvas.drawPath(
        Path()
          ..moveTo(14.5, 6.2)
          ..lineTo(19.8, 11.2)
          ..lineTo(14.5, 16.2),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(19.2, 11.2)
          ..lineTo(10.0, 11.2)
          ..cubicTo(6.2, 11.2, 4.2, 13.4, 4.2, 17.6),
        stroke,
      );
    case TgMenuGlyph.fullscreen:
      canvas.drawPath(
        Path()
          ..moveTo(14.2, 4.8)
          ..lineTo(19.2, 4.8)
          ..lineTo(19.2, 9.8),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(9.8, 19.2)
          ..lineTo(4.8, 19.2)
          ..lineTo(4.8, 14.2),
        stroke,
      );
      canvas.drawLine(const Offset(19.0, 5.0), const Offset(13.6, 10.4), stroke);
      canvas.drawLine(const Offset(5.0, 19.0), const Offset(10.4, 13.6), stroke);
    case TgMenuGlyph.select:
      canvas.drawCircle(const Offset(12, 12), 8.5, stroke);
      canvas.drawPath(
        Path()
          ..moveTo(8.4, 12.2)
          ..lineTo(10.9, 14.7)
          ..lineTo(15.8, 9.6),
        stroke,
      );
    case TgMenuGlyph.selectRange:
      canvas.drawLine(const Offset(5.5, 6.5), const Offset(18.5, 6.5), stroke);
      canvas.drawLine(const Offset(5.5, 12.0), const Offset(13.5, 12.0), stroke);
      canvas.drawLine(const Offset(5.5, 17.5), const Offset(11.5, 17.5), stroke);
      canvas.drawPath(
        Path()
          ..moveTo(14.2, 15.6)
          ..lineTo(16.2, 17.6)
          ..lineTo(19.8, 13.6),
        stroke,
      );
    case TgMenuGlyph.copy:
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(8.5, 8.5, 10.5, 11.0),
          const Radius.circular(2.4),
        ),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(15.2, 8.5)
          ..lineTo(15.2, 6.4)
          ..quadraticBezierTo(15.2, 4.5, 13.3, 4.5)
          ..lineTo(6.9, 4.5)
          ..quadraticBezierTo(5.0, 4.5, 5.0, 6.4)
          ..lineTo(5.0, 13.6)
          ..quadraticBezierTo(5.0, 15.5, 6.9, 15.5)
          ..lineTo(8.5, 15.5),
        stroke,
      );
    case TgMenuGlyph.copyLink:
      canvas.save();
      canvas.translate(12, 12);
      canvas.rotate(-math.pi / 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-9.2, -3.4, 8.4, 6.8),
          const Radius.circular(3.4),
        ),
        stroke,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(0.8, -3.4, 8.4, 6.8),
          const Radius.circular(3.4),
        ),
        stroke,
      );
      canvas.drawLine(const Offset(-3.2, 0), const Offset(3.2, 0), stroke);
      canvas.restore();
    case TgMenuGlyph.edit:
      canvas.drawPath(
        Path()
          ..moveTo(5.0, 19.0)
          ..lineTo(8.6, 18.2)
          ..lineTo(18.2, 8.6)
          ..quadraticBezierTo(19.4, 7.4, 18.2, 6.2)
          ..lineTo(17.8, 5.8)
          ..quadraticBezierTo(16.6, 4.6, 15.4, 5.8)
          ..lineTo(5.8, 15.4)
          ..close(),
        stroke,
      );
      canvas.drawLine(const Offset(13.6, 7.6), const Offset(16.4, 10.4), stroke);
    case TgMenuGlyph.history:
      canvas.drawArc(
        const Rect.fromLTWH(4.2, 4.2, 15.6, 15.6),
        -math.pi * 0.72,
        math.pi * 1.58,
        false,
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(4.6, 6.6)
          ..lineTo(4.6, 10.2)
          ..lineTo(8.2, 10.2),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(12, 8.2)
          ..lineTo(12, 12.2)
          ..lineTo(15.0, 13.8),
        stroke,
      );
    case TgMenuGlyph.delete:
      canvas.drawLine(const Offset(5.2, 7.2), const Offset(18.8, 7.2), stroke);
      canvas.drawPath(
        Path()
          ..moveTo(9.4, 7.2)
          ..lineTo(9.4, 5.6)
          ..quadraticBezierTo(9.4, 4.6, 10.4, 4.6)
          ..lineTo(13.6, 4.6)
          ..quadraticBezierTo(14.6, 4.6, 14.6, 5.6)
          ..lineTo(14.6, 7.2),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(7.0, 7.2)
          ..lineTo(7.8, 17.8)
          ..quadraticBezierTo(8.0, 19.4, 9.6, 19.4)
          ..lineTo(14.4, 19.4)
          ..quadraticBezierTo(16.0, 19.4, 16.2, 17.8)
          ..lineTo(17.0, 7.2),
        stroke,
      );
      canvas.drawLine(const Offset(10.4, 10.8), const Offset(10.4, 16.0), stroke);
      canvas.drawLine(const Offset(13.6, 10.8), const Offset(13.6, 16.0), stroke);
    case TgMenuGlyph.media:
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(4.5, 5.5, 15.0, 13.0),
          const Radius.circular(2.6),
        ),
        stroke,
      );
      canvas.drawCircle(const Offset(9.0, 9.6), 1.3, stroke);
      canvas.drawPath(
        Path()
          ..moveTo(5.6, 16.8)
          ..lineTo(10.0, 12.4)
          ..lineTo(13.0, 15.0)
          ..lineTo(15.6, 12.2)
          ..lineTo(18.6, 16.8),
        stroke,
      );
    case TgMenuGlyph.download:
      canvas.drawLine(const Offset(12, 4.8), const Offset(12, 15.0), stroke);
      canvas.drawPath(
        Path()
          ..moveTo(8.2, 11.4)
          ..lineTo(12, 15.2)
          ..lineTo(15.8, 11.4),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(5.5, 16.2)
          ..lineTo(5.5, 18.2)
          ..quadraticBezierTo(5.5, 19.2, 6.5, 19.2)
          ..lineTo(17.5, 19.2)
          ..quadraticBezierTo(18.5, 19.2, 18.5, 18.2)
          ..lineTo(18.5, 16.2),
        stroke,
      );
    case TgMenuGlyph.pin || TgMenuGlyph.unpin:
      canvas.save();
      canvas.translate(12, 12);
      canvas.rotate(math.pi / 4);
      canvas.drawLine(const Offset(-3.8, -6.5), const Offset(3.8, -6.5), stroke);
      canvas.drawPath(
        Path()
          ..moveTo(-2.6, -6.5)
          ..lineTo(-2.6, -0.8)
          ..lineTo(-5.2, 2.2)
          ..lineTo(5.2, 2.2)
          ..lineTo(2.6, -0.8)
          ..lineTo(2.6, -6.5),
        stroke,
      );
      canvas.drawLine(const Offset(0, 2.2), const Offset(0, 7.6), stroke);
      canvas.restore();
      if (glyph == TgMenuGlyph.unpin) {
        canvas.drawLine(const Offset(4.8, 4.8), const Offset(19.2, 19.2), stroke);
      }
    case TgMenuGlyph.mute || TgMenuGlyph.unmute:
      canvas.drawPath(
        Path()
          ..moveTo(5.2, 9.8)
          ..lineTo(8.6, 9.8)
          ..lineTo(13.2, 5.8)
          ..lineTo(13.2, 18.2)
          ..lineTo(8.6, 14.2)
          ..lineTo(5.2, 14.2)
          ..close(),
        stroke,
      );
      if (glyph == TgMenuGlyph.mute) {
        canvas.drawLine(const Offset(16.0, 9.6), const Offset(19.6, 14.4), stroke);
        canvas.drawLine(const Offset(19.6, 9.6), const Offset(16.0, 14.4), stroke);
      } else {
        canvas.drawArc(
          const Rect.fromLTWH(13.8, 8.6, 4.2, 6.8),
          -math.pi / 3,
          math.pi * 2 / 3,
          false,
          stroke,
        );
        canvas.drawArc(
          const Rect.fromLTWH(15.2, 6.2, 5.6, 11.6),
          -math.pi / 3,
          math.pi * 2 / 3,
          false,
          stroke,
        );
      }
    case TgMenuGlyph.check:
      canvas.drawPath(
        Path()
          ..moveTo(5.2, 12.4)
          ..lineTo(9.8, 16.8)
          ..lineTo(18.8, 7.4),
        stroke,
      );
    case TgMenuGlyph.newWindow:
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(4.6, 6.4, 13.0, 13.0),
          const Radius.circular(2.4),
        ),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(13.6, 4.6)
          ..lineTo(19.4, 4.6)
          ..lineTo(19.4, 10.4),
        stroke,
      );
      canvas.drawLine(const Offset(12.2, 11.8), const Offset(19.2, 4.8), stroke);
    case TgMenuGlyph.info:
      canvas.drawCircle(const Offset(12, 12), 8.5, stroke);
      canvas.drawLine(const Offset(12, 11.2), const Offset(12, 16.0), stroke);
      canvas.drawCircle(
        const Offset(12, 8.2),
        0.8,
        Paint()
          ..isAntiAlias = true
          ..color = color,
      );
    case TgMenuGlyph.search:
      canvas.drawCircle(const Offset(10.8, 10.8), 5.8, stroke);
      canvas.drawLine(const Offset(15.2, 15.2), const Offset(19.2, 19.2), stroke);
    case TgMenuGlyph.refresh:
      canvas.drawArc(
        const Rect.fromLTWH(4.8, 4.8, 14.4, 14.4),
        -math.pi * 0.25,
        math.pi * 1.55,
        false,
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(15.2, 5.0)
          ..lineTo(18.8, 5.4)
          ..lineTo(18.2, 9.0),
        stroke,
      );
    case TgMenuGlyph.members:
      canvas.drawCircle(const Offset(9.8, 8.8), 3.0, stroke);
      canvas.drawPath(
        Path()
          ..moveTo(4.6, 18.2)
          ..quadraticBezierTo(4.6, 14.0, 9.8, 14.0)
          ..quadraticBezierTo(15.0, 14.0, 15.0, 18.2),
        stroke,
      );
      canvas.drawCircle(const Offset(15.6, 9.6), 2.2, stroke);
      canvas.drawPath(
        Path()
          ..moveTo(15.6, 14.2)
          ..quadraticBezierTo(19.4, 14.4, 19.4, 18.0),
        stroke,
      );
    case TgMenuGlyph.addMember:
      canvas.drawCircle(const Offset(10.0, 8.8), 3.2, stroke);
      canvas.drawPath(
        Path()
          ..moveTo(4.6, 18.4)
          ..quadraticBezierTo(4.6, 14.0, 10.0, 14.0)
          ..quadraticBezierTo(14.0, 14.0, 15.0, 16.4),
        stroke,
      );
      canvas.drawLine(const Offset(17.4, 9.4), const Offset(17.4, 14.6), stroke);
      canvas.drawLine(const Offset(14.8, 12.0), const Offset(20.0, 12.0), stroke);
    case TgMenuGlyph.bot:
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(5.0, 7.6, 14.0, 10.8),
          const Radius.circular(3.0),
        ),
        stroke,
      );
      canvas.drawLine(const Offset(12, 7.6), const Offset(12, 4.8), stroke);
      canvas.drawCircle(const Offset(9.4, 12.6), 1.0, stroke);
      canvas.drawCircle(const Offset(14.6, 12.6), 1.0, stroke);
      canvas.drawLine(const Offset(9.6, 15.8), const Offset(14.4, 15.8), stroke);
    case TgMenuGlyph.shield:
      canvas.drawPath(
        Path()
          ..moveTo(12, 4.4)
          ..lineTo(18.2, 6.8)
          ..lineTo(18.2, 12.0)
          ..cubicTo(18.2, 15.8, 15.4, 18.4, 12, 19.6)
          ..cubicTo(8.6, 18.4, 5.8, 15.8, 5.8, 12.0)
          ..lineTo(5.8, 6.8)
          ..close(),
        stroke,
      );
    case TgMenuGlyph.settings:
      canvas.drawCircle(const Offset(12, 12), 3.0, stroke);
      canvas.drawCircle(const Offset(12, 12), 7.2, stroke);
    case TgMenuGlyph.logout:
      canvas.drawPath(
        Path()
          ..moveTo(11.6, 5.2)
          ..lineTo(6.8, 5.2)
          ..quadraticBezierTo(5.4, 5.2, 5.4, 6.6)
          ..lineTo(5.4, 17.4)
          ..quadraticBezierTo(5.4, 18.8, 6.8, 18.8)
          ..lineTo(11.6, 18.8),
        stroke,
      );
      canvas.drawLine(const Offset(10.0, 12.0), const Offset(18.8, 12.0), stroke);
      canvas.drawPath(
        Path()
          ..moveTo(15.4, 8.6)
          ..lineTo(18.8, 12.0)
          ..lineTo(15.4, 15.4),
        stroke,
      );
    case TgMenuGlyph.folder:
      canvas.drawPath(
        Path()
          ..moveTo(4.6, 7.6)
          ..quadraticBezierTo(4.6, 6.2, 6.0, 6.2)
          ..lineTo(9.8, 6.2)
          ..lineTo(11.4, 8.0)
          ..lineTo(18.0, 8.0)
          ..quadraticBezierTo(19.4, 8.0, 19.4, 9.4)
          ..lineTo(19.4, 16.8)
          ..quadraticBezierTo(19.4, 18.2, 18.0, 18.2)
          ..lineTo(6.0, 18.2)
          ..quadraticBezierTo(4.6, 18.2, 4.6, 16.8)
          ..close(),
        stroke,
      );
    case TgMenuGlyph.camera:
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(4.6, 7.4, 14.8, 11.2),
          const Radius.circular(2.6),
        ),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(8.6, 7.4)
          ..lineTo(9.8, 5.4)
          ..lineTo(14.2, 5.4)
          ..lineTo(15.4, 7.4),
        stroke,
      );
      canvas.drawCircle(const Offset(12, 13.0), 2.8, stroke);
    case TgMenuGlyph.file:
      canvas.drawPath(
        Path()
          ..moveTo(7.4, 4.8)
          ..lineTo(13.6, 4.8)
          ..lineTo(17.4, 8.6)
          ..lineTo(17.4, 17.8)
          ..quadraticBezierTo(17.4, 19.2, 16.0, 19.2)
          ..lineTo(7.4, 19.2)
          ..quadraticBezierTo(6.0, 19.2, 6.0, 17.8)
          ..lineTo(6.0, 6.2)
          ..quadraticBezierTo(6.0, 4.8, 7.4, 4.8)
          ..close(),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(13.4, 4.8)
          ..lineTo(13.4, 8.8)
          ..lineTo(17.4, 8.8),
        stroke,
      );
    case TgMenuGlyph.sort:
      canvas.drawLine(const Offset(5.2, 7.2), const Offset(18.8, 7.2), stroke);
      canvas.drawLine(const Offset(5.2, 12.0), const Offset(15.2, 12.0), stroke);
      canvas.drawLine(const Offset(5.2, 16.8), const Offset(11.6, 16.8), stroke);
    case TgMenuGlyph.favorite:
      // 仿 Telegram 收藏星标轮廓，用于「添加到表情」等收藏类菜单项。
      final star = Path();
      const cx = 12.0;
      const cy = 12.2;
      const outer = 7.8;
      const inner = 3.55;
      for (var i = 0; i < 10; i++) {
        final r = i.isEven ? outer : inner;
        final angle = -math.pi / 2 + i * math.pi / 5;
        final x = cx + r * math.cos(angle);
        final y = cy + r * math.sin(angle);
        if (i == 0) {
          star.moveTo(x, y);
        } else {
          star.lineTo(x, y);
        }
      }
      star.close();
      canvas.drawPath(star, stroke);
  }
  canvas.restore();
}

/// 用于常规组件树中的矢量菜单图标组件。
class TgMenuGlyphIcon extends StatelessWidget {
  const TgMenuGlyphIcon(
    this.glyph, {
    required this.color,
    this.size = 22,
    super.key,
  });

  final TgMenuGlyph glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _TgMenuGlyphPainter(glyph, color),
  );
}

class _TgMenuGlyphPainter extends CustomPainter {
  const _TgMenuGlyphPainter(this.glyph, this.color);

  final TgMenuGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      paintTgMenuGlyph(canvas, Offset.zero & size, glyph, color);

  @override
  bool shouldRepaint(_TgMenuGlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
