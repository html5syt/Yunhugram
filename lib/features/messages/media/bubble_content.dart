import 'package:flutter/painting.dart';

import '../../../ui/painting/cell_image.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/theme.dart';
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
    TgBubbleColors colors,
  ) {
    if (media.kind == ChatAttachmentKind.image) {
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(bounds, const Radius.circular(10)),
      );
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
    final center = Offset(
      rtl ? bounds.right - 22 : bounds.left + 22,
      bounds.center.dy,
    );
    canvas.drawCircle(center, 21, _paint..color = accent);
    _icon.paint(
      canvas,
      Rect.fromCenter(center: center, width: 22, height: 22),
      tint: white,
    );
    final width = bounds.width - 54;
    if (width <= 0) return;
    _name.layout(
      name,
      Tg.text(14, color: colors.text, weight: FontWeight.w500),
      env,
      width,
    );
    _name.paint(
      canvas,
      Offset(
        rtl ? bounds.right - 54 - _name.width : bounds.left + 54,
        bounds.top + (media.bytes > 0 ? 4 : (bounds.height - _name.height) / 2),
      ),
    );
    if (media.bytes > 0) {
      _size.layout(
        _sizeLabel(media.bytes),
        Tg.text(12, color: colors.time),
        env,
        width,
      );
      _size.paint(
        canvas,
        Offset(
          rtl ? bounds.right - 54 - _size.width : bounds.left + 54,
          bounds.bottom - 5 - _size.height,
        ),
      );
    }
  }

  String _sizeLabel(int bytes) {
    var size = bytes.toDouble(), i = 0;
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    while (size >= 1024 && i < units.length - 1) {
      size /= 1024;
      i++;
    }
    return '${size.toStringAsFixed(i == 0 || size >= 10 ? 0 : 1)} ${units[i]}';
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
