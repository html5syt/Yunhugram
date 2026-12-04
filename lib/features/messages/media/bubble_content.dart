import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../../ui/painting/cell_image.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../voice/voice_playback.dart';
import 'photo.dart';
import 'voice_bubble.dart';

/// 图片、视频、语音与文件均在消息气泡内自绘，不为列表项创建额外子控件。
class BubbleMediaContent {
  BubbleMediaContent(VoidCallback repaint)
    : _thumb = TgCellImage(repaint),
      _icon = TgCellImage(repaint),
      _voice = BubbleVoicePainter(repaint);

  final TgCellImage _thumb, _icon;
  final BubbleVoicePainter _voice;
  final _name = TgTextLayout(), _size = TgTextLayout();
  final _paint = Paint()..isAntiAlias = true;

  ui.Image? get thumbnail => _thumb.image;

  static const photoRadius = Radius.circular(10);
  static const white = Color(0xffffffff);
  static const _shade = Color(0x88000000);
  static const _videoFill = Color(0xff1c2733);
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
    _icon.bind(
      photo
          ? _photo
          : media.kind == ChatAttachmentKind.file
          ? _download
          : null,
      configuration,
    );
    _voice.bind(media.kind == ChatAttachmentKind.audio ? media.uri : null);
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
    required bool outgoing,
    required bool dark,
    VoicePlaybackState? voicePlayback,
  }) {
    switch (media.kind) {
      case ChatAttachmentKind.image:
        _paintPhoto(canvas, bounds, timeOrigin, time, accent, colors);
      case ChatAttachmentKind.video:
        _paintVideo(canvas, bounds, media, timeOrigin, time, env);
      case ChatAttachmentKind.audio:
        _voice.paint(
          canvas,
          bounds,
          media,
          voicePlayback,
          env,
          outgoing: outgoing,
          dark: dark,
          accent: accent,
          colors: colors,
          desktop: desktop,
        );
      case ChatAttachmentKind.file:
        _paintFile(
          canvas,
          bounds,
          media,
          name,
          env,
          accent,
          colors,
          desktop: desktop,
        );
    }
  }

  void _paintPhoto(
    Canvas canvas,
    Rect bounds,
    Offset timeOrigin,
    TgTextLayout time,
    Color accent,
    TgBubbleColors colors,
  ) {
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
    _paintTimePill(canvas, timeOrigin, time);
    canvas.restore();
  }

  void _paintVideo(
    Canvas canvas,
    Rect bounds,
    ChatMedia media,
    Offset timeOrigin,
    TgTextLayout time,
    CellEnvironment env,
  ) {
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(bounds, photoRadius));
    canvas.drawRect(bounds, _paint..color = _videoFill);
    // 居中 44 dp 半透明播放圆形按钮与播放三角。
    canvas.drawCircle(bounds.center, 22, _paint..color = _shade);
    final c = bounds.center;
    final play = Path()
      ..moveTo(c.dx - 5, c.dy - 8.5)
      ..lineTo(c.dx + 9, c.dy)
      ..lineTo(c.dx - 5, c.dy + 8.5)
      ..close();
    canvas.drawPath(play, _paint..color = white);
    if (media.seconds > 0) {
      final sec = math.max(0, media.seconds);
      final label = '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';
      _size.layout(label, Tg.text(12, color: white), env, bounds.width - 16);
      final rtl = env.direction == TextDirection.rtl;
      final badge = Rect.fromLTWH(
        rtl ? bounds.right - _size.width - 18 : bounds.left + 6,
        bounds.top + 6,
        _size.width + 12,
        _size.height + 4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(badge, const Radius.circular(8)),
        _paint..color = _shade,
      );
      _size.paint(canvas, badge.topLeft + const Offset(6, 2), color: white);
    }
    _paintTimePill(canvas, timeOrigin, time);
    canvas.restore();
  }

  void _paintTimePill(Canvas canvas, Offset timeOrigin, TgTextLayout time) {
    final stamp = (timeOrigin & Size(time.width, time.height)).inflate(3);
    canvas.drawRRect(
      RRect.fromRectAndRadius(stamp, const Radius.circular(8)),
      _paint..color = _shade,
    );
    time.paint(canvas, timeOrigin, color: white);
  }

  void _paintFile(
    Canvas canvas,
    Rect bounds,
    ChatMedia media,
    String name,
    CellEnvironment env,
    Color accent,
    TgBubbleColors colors, {
    required bool desktop,
  }) {
    final rtl = env.direction == TextDirection.rtl;
    // Android 文档按钮为 44 dp，标题和文件大小相对按钮定位。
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
    _voice.unbind();
  }

  void dispose() {
    unbind();
    _voice.dispose();
    _name.dispose();
    _size.dispose();
  }
}
