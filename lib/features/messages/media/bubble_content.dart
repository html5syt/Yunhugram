import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';

import '../../../ui/painting/cell_image.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../voice/voice_playback.dart';
import 'file_downloads.dart';
import 'photo.dart';
import 'voice_bubble.dart';

/// A2UI 卡片在气泡内的展示标题与副标题。
typedef A2uiBubbleCard = ({String title, String subtitle});

/// 统一绘制图片、文件、语音与 A2UI 卡片等气泡媒体内容。
class BubbleMediaContent {
  BubbleMediaContent(this._repaint)
    : _thumb = TgCellImage(_repaint),
      _voice = BubbleVoicePainter(_repaint);

  final VoidCallback _repaint;
  final TgCellImage _thumb;
  final BubbleVoicePainter _voice;
  final _name = TgTextLayout(), _size = TgTextLayout();
  final _paint = Paint()..isAntiAlias = true;

  Uri? _fileUri;
  bool _photoActive = false;
  bool _reduceMotion = false;
  Ticker? _spinner;
  double _spinAngle = 0;

  ui.Image? get thumbnail => _thumb.image;

  static const photoRadius = Radius.circular(10);
  static const white = Color(0xffffffff);
  static const _shade = Color(0x88000000);
  static const _videoFill = Color(0xff1c2733);

  void _ensureSpinner(bool active) {
    if (!active || _reduceMotion) {
      _spinner?.stop();
      return;
    }
    final ticker = _spinner ??= Ticker((elapsed) {
      _spinAngle = (elapsed.inMilliseconds % 1100) / 1100.0 * math.pi * 2;
      _repaint();
    });
    if (!ticker.isActive) ticker.start();
  }

  void bind(
    ChatMedia? media,
    ImageConfiguration configuration, {
    bool reduceMotion = false,
  }) {
    _reduceMotion = reduceMotion;
    final photo = media?.kind == ChatAttachmentKind.image && media?.uri != null;
    _photoActive = photo;
    _thumb.bind(
      photo
          ? ResizeImage(
              ChatPhoto(media!.uri!),
              width: 540,
              height: 540,
              policy: ResizeImagePolicy.fit,
            )
          : null,
      configuration,
    );
    _voice.bind(media?.kind == ChatAttachmentKind.audio ? media?.uri : null);
    final nextFileUri =
        media?.kind == ChatAttachmentKind.file ? media?.uri : null;
    if (_fileUri != nextFileUri) {
      if (_fileUri != null) {
        ChatFileDownloads.instance.unsubscribe(_fileUri!, _repaint);
      }
      _fileUri = nextFileUri;
      if (nextFileUri != null) {
        ChatFileDownloads.instance.subscribe(nextFileUri, _repaint);
      }
    }
    _syncSpinner();
  }

  void _syncSpinner() {
    final photoLoading = _photoActive && _thumb.image == null && !_thumb.failed;
    final fileLoading =
        _fileUri != null &&
        ChatFileDownloads.instance.stateOf(_fileUri!).phase ==
            ChatFileDownloadPhase.downloading;
    _ensureSpinner(photoLoading || fileLoading);
  }

  void paint(
    Canvas canvas,
    Rect bounds,
    ChatMedia? media,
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
    A2uiBubbleCard? a2uiCard,
  }) {
    if (a2uiCard != null && media == null) {
      _ensureSpinner(false);
      _paintA2uiCard(
        canvas,
        bounds,
        a2uiCard,
        env,
        accent,
        colors,
        desktop: desktop,
        outgoing: outgoing,
        dark: dark,
      );
      return;
    }
    if (media == null) return;
    switch (media.kind) {
      case ChatAttachmentKind.image:
        _paintPhoto(
          canvas,
          bounds,
          timeOrigin,
          time,
          accent,
          dark: dark,
        );
      case ChatAttachmentKind.video:
        _ensureSpinner(false);
        _paintVideo(canvas, bounds, media, timeOrigin, time, env);
      case ChatAttachmentKind.audio:
        _ensureSpinner(false);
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
          outgoing: outgoing,
          dark: dark,
        );
    }
  }

  /// 仿照 Telegram `RadialProgress2` 绘制图片缩略图及加载中的圆形旋转进度。
  void _paintPhoto(
    Canvas canvas,
    Rect bounds,
    Offset timeOrigin,
    TgTextLayout time,
    Color accent, {
    required bool dark,
  }) {
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(bounds, photoRadius));
    canvas.drawRect(
      bounds,
      _paint
        ..style = PaintingStyle.fill
        ..color = dark
            ? const Color(0xff1e2a38)
            : accent.withValues(alpha: .14),
    );
    final loaded = _thumb.paint(canvas, bounds, fit: BoxFit.cover);
    _syncSpinner();
    if (!loaded && !_thumb.failed) {
      _paintRadialLoader(canvas, bounds.center, 22, white, backdrop: _shade);
    }
    _paintTimePill(canvas, timeOrigin, time);
    canvas.restore();
  }

  void _paintRadialLoader(
    Canvas canvas,
    Offset center,
    double radius,
    Color fg, {
    Color? backdrop,
    double? fraction,
  }) {
    if (backdrop != null) {
      canvas.drawCircle(
        center,
        radius,
        _paint
          ..style = PaintingStyle.fill
          ..color = backdrop,
      );
    }
    final arcRadius = radius - 3.5;
    final sweep = fraction != null && fraction > 0
        ? math.max(0.22, fraction.clamp(0.0, 1.0)) * math.pi * 2
        : math.pi * 1.18;
    final start = -math.pi / 2 + _spinAngle;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: arcRadius),
      start,
      sweep,
      false,
      _paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..color = fg,
    );
    // 居中关闭图标。
    const arm = 5.2;
    _paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = fg;
    canvas.drawLine(
      Offset(center.dx - arm, center.dy - arm),
      Offset(center.dx + arm, center.dy + arm),
      _paint,
    );
    canvas.drawLine(
      Offset(center.dx + arm, center.dy - arm),
      Offset(center.dx - arm, center.dy + arm),
      _paint,
    );
    _paint.style = PaintingStyle.fill;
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
    canvas.drawRect(
      bounds,
      _paint
        ..style = PaintingStyle.fill
        ..color = _videoFill,
    );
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
      _paint
        ..style = PaintingStyle.fill
        ..color = _shade,
    );
    time.paint(canvas, timeOrigin, color: white);
  }

  (Color fill, Color glyph) _circleColors({
    required bool outgoing,
    required bool dark,
    required Color accent,
    required TgBubbleColors colors,
  }) {
    if (outgoing) {
      if (dark) return (white, colors.fill);
      return (const Color(0xff78c272), white);
    }
    return (dark ? const Color(0xff64b5ef) : accent, white);
  }

  /// 仿照 Telegram 文件气泡绘制：圆形下载按钮，下载中显示进度弧与取消图标，完成后切换为文件图标并更新大小说明。
  void _paintFile(
    Canvas canvas,
    Rect bounds,
    ChatMedia media,
    String name,
    CellEnvironment env,
    Color accent,
    TgBubbleColors colors, {
    required bool desktop,
    required bool outgoing,
    required bool dark,
  }) {
    final rtl = env.direction == TextDirection.rtl;
    final radius = desktop ? 21.0 : 22.0;
    final center = Offset(
      rtl ? bounds.right - radius : bounds.left + radius,
      bounds.center.dy,
    );
    final buttonTop = center.dy - radius;
    final (buttonFill, glyphColor) = _circleColors(
      outgoing: outgoing,
      dark: dark,
      accent: accent,
      colors: colors,
    );
    final dl = media.uri == null
        ? (
            phase: ChatFileDownloadPhase.idle,
            received: 0,
            total: media.bytes,
            path: null,
          )
        : ChatFileDownloads.instance.stateOf(media.uri!);
    _syncSpinner();

    canvas.drawCircle(
      center,
      radius,
      _paint
        ..style = PaintingStyle.fill
        ..color = buttonFill,
    );
    if (dl.phase == ChatFileDownloadPhase.downloading) {
      final frac = dl.total > 0 ? dl.received / dl.total : null;
      _paintRadialLoader(canvas, center, radius, glyphColor, fraction: frac);
    } else if (dl.phase == ChatFileDownloadPhase.done) {
      _paintDocumentGlyph(canvas, center, glyphColor);
    } else {
      _paintDownloadArrow(canvas, center, glyphColor);
    }

    final leading = desktop ? 54.0 : 54.0;
    final width = bounds.width - leading;
    if (width <= 0) return;

    final ext = _fileExtension(name);
    final subtitle = switch (dl.phase) {
      ChatFileDownloadPhase.downloading =>
        dl.total > 0
            ? '${chatMediaSize(dl.received)} / ${chatMediaSize(dl.total)}'
            : chatMediaSize(dl.received),
      ChatFileDownloadPhase.done =>
        media.bytes > 0
            ? (ext.isNotEmpty
                  ? '${chatMediaSize(media.bytes)}  $ext'
                  : chatMediaSize(media.bytes))
            : ext,
      ChatFileDownloadPhase.failed => '下载失败，点击重试',
      ChatFileDownloadPhase.idle =>
        media.bytes > 0
            ? (ext.isNotEmpty
                  ? '${chatMediaSize(media.bytes)}  $ext'
                  : chatMediaSize(media.bytes))
            : ext,
    };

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
        subtitle.isEmpty
            ? bounds.center.dy - _name.height / 2
            : desktop
            ? bounds.top + 4
            : buttonTop + 4,
      ),
    );
    if (subtitle.isNotEmpty) {
      _size.layout(subtitle, Tg.text(12, color: colors.time), env, width);
      _size.paint(
        canvas,
        Offset(
          rtl ? bounds.right - leading - _size.width : bounds.left + leading,
          desktop ? bounds.bottom - 5 - _size.height : buttonTop + 26,
        ),
      );
    }
  }

  /// 将 A2UI 消息绘制为带圆形按钮和标题副标题的交互卡片，点击即可打开详情。
  void _paintA2uiCard(
    Canvas canvas,
    Rect bounds,
    A2uiBubbleCard card,
    CellEnvironment env,
    Color accent,
    TgBubbleColors colors, {
    required bool desktop,
    required bool outgoing,
    required bool dark,
  }) {
    final btnRect = Rect.fromLTWH(
      bounds.left,
      bounds.center.dy - 19,
      bounds.width,
      38,
    );
    final rrect = RRect.fromRectAndRadius(btnRect, const Radius.circular(10));
    final fillColor = outgoing && !dark
        ? accent.withValues(alpha: 0.16)
        : accent.withValues(alpha: dark ? 0.22 : 0.12);
    final fgColor = outgoing && dark ? white : accent;
    canvas.drawRRect(
      rrect,
      _paint
        ..style = PaintingStyle.fill
        ..color = fillColor,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = fgColor.withValues(alpha: 0.28),
    );

    final maxLabelWidth = math.max(20.0, btnRect.width - 42);
    _name.layout(
      card.title,
      Tg.text(desktop ? 13.5 : 14.5, color: fgColor, weight: FontWeight.w600),
      env,
      maxLabelWidth,
    );
    const iconSize = 15.0;
    const gap = 7.0;
    final totalW = iconSize + gap + _name.width;
    final startX = btnRect.center.dx - totalW / 2;
    _paintFullscreenGlyph(
      canvas,
      Offset(startX + iconSize / 2, btnRect.center.dy),
      fgColor,
    );
    _name.paint(
      canvas,
      Offset(
        startX + iconSize + gap,
        btnRect.center.dy - _name.height / 2,
      ),
    );
  }

  void _paintFullscreenGlyph(Canvas canvas, Offset c, Color color) {
    final p = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const arm = 5.5;
    const leg = 3.2;
    // 左上与右下对角展开箭头
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - arm, c.dy - arm + leg)
        ..lineTo(c.dx - arm, c.dy - arm)
        ..lineTo(c.dx - arm + leg, c.dy - arm),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(c.dx + arm - leg, c.dy - arm)
        ..lineTo(c.dx + arm, c.dy - arm)
        ..lineTo(c.dx + arm, c.dy - arm + leg),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - arm, c.dy + arm - leg)
        ..lineTo(c.dx - arm, c.dy + arm)
        ..lineTo(c.dx - arm + leg, c.dy + arm),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(c.dx + arm - leg, c.dy + arm)
        ..lineTo(c.dx + arm, c.dy + arm)
        ..lineTo(c.dx + arm, c.dy + arm - leg),
      p,
    );
  }

  void _paintDownloadArrow(Canvas canvas, Offset c, Color color) {
    final p = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(Offset(c.dx, c.dy - 7.5), Offset(c.dx, c.dy + 4.5), p);
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - 5.0, c.dy - 0.5)
        ..lineTo(c.dx, c.dy + 4.8)
        ..lineTo(c.dx + 5.0, c.dy - 0.5),
      p,
    );
    canvas.drawLine(
      Offset(c.dx - 6.0, c.dy + 8.0),
      Offset(c.dx + 6.0, c.dy + 8.0),
      p,
    );
  }

  void _paintDocumentGlyph(Canvas canvas, Offset c, Color color) {
    final p = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - 5.5, c.dy - 8.0)
        ..lineTo(c.dx + 1.5, c.dy - 8.0)
        ..lineTo(c.dx + 6.0, c.dy - 3.5)
        ..lineTo(c.dx + 6.0, c.dy + 7.5)
        ..quadraticBezierTo(c.dx + 6.0, c.dy + 8.5, c.dx + 5.0, c.dy + 8.5)
        ..lineTo(c.dx - 5.0, c.dy + 8.5)
        ..quadraticBezierTo(c.dx - 6.0, c.dy + 8.5, c.dx - 6.0, c.dy + 7.5)
        ..lineTo(c.dx - 6.0, c.dy - 7.0)
        ..quadraticBezierTo(c.dx - 6.0, c.dy - 8.0, c.dx - 5.5, c.dy - 8.0)
        ..close(),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(c.dx + 1.2, c.dy - 8.0)
        ..lineTo(c.dx + 1.2, c.dy - 3.3)
        ..lineTo(c.dx + 6.0, c.dy - 3.3),
      p,
    );
  }


  static String _fileExtension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot >= name.length - 1) return '';
    final ext = name.substring(dot + 1).trim().toUpperCase();
    return ext.length <= 6 ? ext : '';
  }

  void unbind() {
    _ensureSpinner(false);
    _photoActive = false;
    _thumb.unbind();
    _voice.unbind();
    if (_fileUri != null) {
      ChatFileDownloads.instance.unsubscribe(_fileUri!, _repaint);
      _fileUri = null;
    }
  }

  void dispose() {
    unbind();
    _spinner?.dispose();
    _spinner = null;
    _voice.dispose();
    _name.dispose();
    _size.dispose();
  }
}
