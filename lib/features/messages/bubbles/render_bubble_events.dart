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
}
