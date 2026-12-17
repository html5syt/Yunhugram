part of 'render_bubble.dart';

/// 气泡内联按钮按压、语音波形拖动跳转与照片转场原位读取逻辑。
extension _BubbleInteraction on RenderMessageBubble {
  bool _voiceWaveAt(Offset position) {
    if (_media?.kind != ChatAttachmentKind.audio || _onVoiceSeek == null) {
      return false;
    }
    final bounds = _layout?.media;
    if (bounds == null) return false;
    final wave = BubbleVoicePainter.waveformRect(
      bounds,
      rtl: _env.direction == TextDirection.rtl,
      desktop: _desktop,
    ).inflate(6);
    return wave.contains(position);
  }

  void _seekVoice(Offset position) {
    final bounds = _layout?.media;
    final seek = _onVoiceSeek;
    if (bounds == null || seek == null) return;
    final wave = BubbleVoicePainter.waveformRect(
      bounds,
      rtl: _env.direction == TextDirection.rtl,
      desktop: _desktop,
    );
    if (wave.width <= 0) return;
    seek(((position.dx - wave.left) / wave.width).clamp(0.0, 1.0));
  }

  void _pressButton(TapDownDetails details) {
    _pressedKeyboard = _keyboard;
    _pressedIndex = _keyboard?.indexAt(details.localPosition) ?? -1;
    _keyboard?.press(_pressedIndex);
  }

  void _releaseButton(TapUpDetails details) {
    final keyboard = _pressedKeyboard;
    final index = _pressedIndex;
    _cancelButton();
    if (keyboard != null &&
        keyboard == _keyboard &&
        keyboard.indexAt(details.localPosition) == index) {
      keyboard.tap(index);
    }
  }

  void _cancelButton() {
    _pressedKeyboard?.release();
    _pressedKeyboard = null;
    _pressedIndex = -1;
  }

  void _activateMedia() {
    final media = _media;
    if (media?.kind == ChatAttachmentKind.image &&
        _mediaContent?.thumbnail == null) {
      return;
    }
    final read = !_desktop && media?.kind == ChatAttachmentKind.image;
    _openMedia?.call(read ? () => _photoOrigin(media!) : null);
  }

  MediaTransitionOrigin? _photoOrigin(ChatMedia media) {
    final bounds = _layout?.media;
    final image = _mediaContent?.thumbnail;
    if (_media != media || bounds == null || image == null) return null;
    return mediaTransitionOrigin(
      this,
      bounds,
      image,
      radius: BubbleMediaContent.photoRadius,
      setHidden: (hidden) {
        if (hidden) {
          _hiddenPhoto = media;
        } else if (_hiddenPhoto == media) {
          _hiddenPhoto = null;
        }
        if (attached) markNeedsPaint();
      },
    );
  }

  void _activateRole() => _openRole?.call();

  bool _bubbleContains(Offset position) {
    final layout = _layout;
    if (layout == null) return false;
    final rect = layout.desktop?.outerRect ?? layout.android?.getBounds();
    return rect?.contains(position) ?? false;
  }

  /// 按 Telegram 样式绘制气泡内引用条（左侧竖条、淡色底框与单行摘要）。
  void _paintQuoteBlock(
    Canvas canvas,
    Rect rect,
    bool outgoing,
    TgBubbleColors colors,
  ) {
    final accent = outgoing
        ? (_dark ? const Color(0xffffffff) : const Color(0xff5ea356))
        : _senderColor;
    final bg = accent.withValues(alpha: outgoing && _dark ? 0.16 : 0.12);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      _paint..color = bg,
    );
    final rtl = _env.direction == TextDirection.rtl;
    final bar = Rect.fromLTWH(
      rtl ? rect.right - 3 : rect.left,
      rect.top,
      3,
      rect.height,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(bar, const Radius.circular(1.5)),
      _paint..color = accent,
    );
    final textX = rtl
        ? rect.right - 10 - _quote.width
        : rect.left + 10;
    _quote.paint(
      canvas,
      Offset(textX, rect.top + (rect.height - _quote.height) / 2),
      color: colors.text.withValues(alpha: 0.85),
    );
  }

  void _paintBubble(PaintingContext context, Offset offset) =>
      _paintToCanvas(context.canvas, offset);

  void _paintToCanvas(Canvas canvas, Offset offset) {
    final layout = _layout!, data = _data!;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.clipRect(Offset.zero & size);
    if (_selected || _highlightOpacity > 0) {
      final bandAlpha = _selected ? 0.16 : 0.22 * _highlightOpacity;
      canvas.drawRect(
        Offset.zero & size,
        _paint..color = _senderColor.withValues(alpha: bandAlpha),
      );
    }
    final swipe = _swipe;
    if (swipe != null && swipe.offset != 0) {
      swipe.paintBadge(canvas, size);
      canvas.translate(swipe.offset, 0);
    }
    final colors = _colors!;
    if (layout.desktop case final outline?) {
      paintDesktopBubble(
        canvas,
        outline,
        _paint,
        fill: colors.fill,
        shadow: _shadow!,
        tail: _tail,
        right: layout.right,
        joinedBelow: data.joinBelow,
      );
      if (_recalledMarked) {
        final rr = RRect.fromRectAndRadius(
          outline.outerRect,
          Radius.circular(_cornerRadius.clamp(4, 18)),
        );
        canvas.drawRRect(
          rr,
          Paint()
            ..isAntiAlias = true
            ..color = _recalledBorder.withValues(alpha: _dark ? 0.14 : 0.08),
        );
        canvas.drawRRect(
          rr,
          Paint()
            ..isAntiAlias = true
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.35
            ..color = _recalledBorder.withValues(alpha: 0.72),
        );
      }
    } else if (_surface case final surface?) {
      surface.paintBubble(canvas, this, layout.android!, colors.gradient!);
      if (_recalledMarked) {
        canvas.drawPath(
          layout.android!,
          Paint()
            ..isAntiAlias = true
            ..color = _recalledBorder.withValues(alpha: _dark ? 0.16 : 0.09),
        );
        canvas.drawPath(
          layout.android!,
          Paint()
            ..isAntiAlias = true
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.35
            ..color = _recalledBorder.withValues(alpha: 0.72),
        );
      }
    } else {
      canvas.drawPath(layout.android!, _paint..color = colors.fill);
      if (_recalledMarked) {
        canvas.drawPath(
          layout.android!,
          Paint()
            ..isAntiAlias = true
            ..color = _recalledBorder.withValues(alpha: _dark ? 0.16 : 0.09),
        );
        canvas.drawPath(
          layout.android!,
          Paint()
            ..isAntiAlias = true
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.35
            ..color = _recalledBorder.withValues(alpha: 0.72),
        );
      }
    }
    if (data.sender.isNotEmpty) {
      _sender.paint(canvas, layout.sender, color: _senderColor);
    }
    if (layout.role case final role?) {
      _role.paint(canvas, role.topLeft, color: _dimmedColor);
    }
    if (layout.quote case final quoteRect?) {
      _paintQuoteBlock(canvas, quoteRect, data.outgoing, colors);
    }
    if (layout.media case final bounds? when _media != null || _a2uiCard != null) {
      if (_media == null || _hiddenPhoto != _media) {
        _mediaContent?.paint(
          canvas,
          bounds,
          _media,
          data.body,
          layout.time,
          _time,
          _env,
          _mediaAccent!,
          colors,
          desktop: _desktop,
          outgoing: data.outgoing,
          dark: _dark,
          pending: data.outgoing && data.pending && !data.dimmed,
          voicePlayback: _voicePlayback,
          a2uiCard: _a2uiCard,
        );
      }
      final isFrameMedia =
          _media != null &&
          (_media!.kind == ChatAttachmentKind.image ||
              _media!.kind == ChatAttachmentKind.video);
      if (!isFrameMedia) {
        _time.paint(canvas, layout.time, color: colors.time);
        if (data.outgoing && data.pending && !data.dimmed) {
          _paintPendingClock(canvas, layout.time, colors.time);
        }
      } else if (data.outgoing && data.pending && !data.dimmed) {
        _paintPendingClock(canvas, layout.time, BubbleMediaContent.white);
      }
    } else {
      _body.paint(
        canvas,
        layout.text,
        color: data.dimmed ? _dimmedColor : colors.text,
      );
      _time.paint(canvas, layout.time, color: colors.time);
      if (data.outgoing && data.pending && !data.dimmed) {
        _paintPendingClock(canvas, layout.time, colors.time);
      }
    }
    _keyboard?.paint(canvas);
    if (_selectionMode) {
      _paintSelectionCheck(canvas, size, layout, data.outgoing);
    }
    canvas.restore();
  }


  /// 发送中或断网待发消息显示 Telegram 样式时钟图标；发送成功后不显示对勾。
  void _paintPendingClock(Canvas canvas, Offset timeOrigin, Color color) {
    final center = Offset(
      timeOrigin.dx + _time.width + 8.5,
      timeOrigin.dy + _time.height * 0.52,
    );
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawCircle(center, 4.8, stroke);
    final hands = Path()
      ..moveTo(center.dx, center.dy - 2.6)
      ..lineTo(center.dx, center.dy + 0.3)
      ..lineTo(center.dx + 2.2, center.dy + 1.4);
    canvas.drawPath(hands, stroke);
  }

  void _paintSelectionCheck(
    Canvas canvas,
    Size size,
    BubbleLayout layout,
    bool outgoing,
  ) {
    final bubble = layout.desktop?.outerRect ?? layout.android!.getBounds();
    final center = Offset(
      outgoing ? 20.0 : size.width - 20.0,
      bubble.center.dy,
    );
    const radius = 10.5;
    if (_selected) {
      canvas.drawCircle(center, radius, _paint..color = _senderColor);
      final tick = Paint()
        ..isAntiAlias = true
        ..color = const Color(0xffffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final path = Path()
        ..moveTo(center.dx - 4.2, center.dy + 0.2)
        ..lineTo(center.dx - 1.2, center.dy + 3.2)
        ..lineTo(center.dx + 4.8, center.dy - 3.2);
      canvas.drawPath(path, tick);
    } else {
      canvas.drawCircle(
        center,
        radius - 1,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = _dimmedColor.withValues(alpha: 0.7),
      );
    }
  }

  void _handleBubbleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (_selectionMode) {
      if (event is PointerDownEvent) {
        if (_onContextMenu != null &&
            (event.buttons & kSecondaryMouseButton) != 0 &&
            _bubbleContains(event.localPosition)) {
          _onContextMenu!(event.position);
          return;
        }
        if (_onContextMenu != null && _bubbleContains(event.localPosition)) {
          (_longPress ??= LongPressGestureRecognizer()
                ..onLongPressStart = (details) =>
                    _onContextMenu?.call(details.globalPosition))
              .addPointer(event);
        }
        if (_onToggleSelect != null) {
          (_selectTap ??= TapGestureRecognizer()
                ..onTap = () => _onToggleSelect?.call())
              .addPointer(event);
        }
      }
      return;
    }
    _swipe?.handlePointer(event);
    if (event is PointerDownEvent) {
      if (_onContextMenu != null &&
          (event.buttons & kSecondaryMouseButton) != 0 &&
          _bubbleContains(event.localPosition)) {
        _onContextMenu!(event.position);
        return;
      }
      if ((_keyboard?.indexAt(event.localPosition) ?? -1) >= 0) {
        (_buttonTap ??= TapGestureRecognizer()
              ..onTapDown = _pressButton
              ..onTapUp = _releaseButton
              ..onTapCancel = _cancelButton)
            .addPointer(event);
        return;
      }
      if (_onContextMenu != null && _bubbleContains(event.localPosition)) {
        (_longPress ??= LongPressGestureRecognizer()
              ..onLongPressStart = (details) =>
                  _onContextMenu?.call(details.globalPosition))
            .addPointer(event);
      }
      if (_onQuoteTap != null &&
          (_layout?.quote?.contains(event.localPosition) ?? false)) {
        (_quoteTap ??= TapGestureRecognizer()
              ..onTap = () => _onQuoteTap?.call())
            .addPointer(event);
        return;
      }
      if (_mediaAt(event.localPosition)) {
        if (_voiceWaveAt(event.localPosition)) {
          (_voiceDrag ??= HorizontalDragGestureRecognizer()
                ..onUpdate = (details) => _seekVoice(details.localPosition))
              .addPointer(event);
        }
        (_mediaTap ??= TapGestureRecognizer()
              ..onTapUp = (details) {
                if (_mediaAt(details.localPosition)) _activateMedia();
              })
            .addPointer(event);
        return;
      }
      if (_onOpenLink != null && _linkAt(event.localPosition) != null) {
        (_linkTap ??= TapGestureRecognizer()
              ..onTapUp = (details) {
                final href = _linkAt(details.localPosition);
                if (href != null) _onOpenLink?.call(href);
              })
            .addPointer(event);
        return;
      }
      if (_openRole != null &&
          (_layout?.role?.inflate(6).contains(event.localPosition) ?? false)) {
        (_roleTap ??= TapGestureRecognizer()..onTap = _activateRole)
            .addPointer(event);
      }
    }
  }

}
