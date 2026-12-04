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
      rtl ? rect.right - 2.5 : rect.left,
      rect.top,
      2.5,
      rect.height,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(bar, const Radius.circular(1.25)),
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
}
