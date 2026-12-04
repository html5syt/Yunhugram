import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../../ui/painting/cell_image.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import 'photo.dart';

/// 图片与文件绘制在气泡内。只有出现在列表中的气泡请求缩略图。
class BubbleMediaContent {
  BubbleMediaContent(VoidCallback repaint)
    : _thumb = TgCellImage(repaint),
      _icon = TgCellImage(repaint);

  final TgCellImage _thumb, _icon;
  final _name = TgTextLayout(), _size = TgTextLayout();
  final _paint = Paint();
  ui.Image? get thumbnail => _thumb.image;
  static const photoRadius = Radius.circular(10);
  static const white = Color(0xffffffff);
  static const _shade = Color(0x88000000);
  static const _download = AssetImage('assets/telegram/msg_download.webp');
  static const _photo = AssetImage('assets/telegram/msg_gallery.webp');

  void bind(ChatMedia media, ImageConfiguration configuration) {
    final photo = media.kind == ChatAttachmentKind.image;
    _thumb.bind(
      photo
          ? ResizeImage(
              ChatPhoto(media.uri!),
              width: 540,
              height: 540,
              policy: ResizeImagePolicy.fit,
            )
          : null,
      configuration,
    );
    _icon.bind(photo ? _photo : _download, configuration);
  }

  void paint(
    Canvas canvas,
    Rect bounds,
    ChatMedia media,
    String name,
    Offset timeOrigin,
    TgTextLayout time,
    CellEnvironment env,
    Color accent,
    TgBubbleColors colors, {
    required bool desktop,
  }) {
    if (media.kind == ChatAttachmentKind.image) {
      canvas.save();
      canvas.clipRRect(RRect.fromRectAndRadius(bounds, photoRadius));
      canvas.drawRect(bounds, _paint..color = accent.withValues(alpha: .15));
      if (!_thumb.paint(canvas, bounds, fit: BoxFit.cover)) {
        _icon.paint(
          canvas,
          Rect.fromCenter(center: bounds.center, width: 24, height: 24),
          tint: colors.time,
        );
      }
      final stamp = (timeOrigin & Size(time.width, time.height)).inflate(3);
      canvas.drawRRect(
        RRect.fromRectAndRadius(stamp, const Radius.circular(8)),
        _paint..color = _shade,
      );
      time.paint(canvas, timeOrigin, color: white);
      canvas.restore();
      return;
    }

    final rtl = env.direction == TextDirection.rtl;
    // Android 的文档按钮为 44dp，标题和副标题相对按钮定位。
    final radius = desktop ? 21.0 : 22.0;
    final center = Offset(
      rtl ? bounds.right - 22 : bounds.left + 22,
      bounds.center.dy,
    );
    final buttonTop = center.dy - radius;
    canvas.drawCircle(center, radius, _paint..color = accent);
    _icon.paint(
      canvas,
      Rect.fromCenter(center: center, width: 22, height: 22),
      tint: white,
    );
    final leading = desktop ? 54.0 : 53.0;
    final width = bounds.width - leading;
    if (width <= 0) return;
    _name.layout(
      name,
      Tg.text(desktop ? 14 : 15, color: colors.text, weight: FontWeight.w500),
      env,
      width,
    );
    _name.paint(
      canvas,
      Offset(
        rtl ? bounds.right - leading - _name.width : bounds.left + leading,
        media.bytes <= 0
            ? bounds.center.dy - _name.height / 2
            : desktop
            ? bounds.top + 4
            : buttonTop + 4,
      ),
    );
    if (media.bytes > 0) {
      _size.layout(
        chatMediaSize(media.bytes),
        Tg.text(12, color: colors.time),
        env,
        width,
      );
      _size.paint(
        canvas,
        Offset(
          rtl ? bounds.right - leading - _size.width : bounds.left + leading,
          desktop ? bounds.bottom - 5 - _size.height : buttonTop + 27,
        ),
      );
    }
  }

  void unbind() {
    _thumb.unbind();
    _icon.unbind();
  }

  void dispose() {
    unbind();
    _name.dispose();
    _size.dispose();
  }
}
