part of 'voice_button.dart';

/// 锁定录音后的分段封装、裁剪确认与试听草稿切换逻辑。
extension _VoiceDraftSession on _ChatVoiceButtonState {
  Future<String> _sealSegment() async {
    final recorder = _recorder!;
    // 续录后立即停止时，编码器可能还没有输出 AAC 帧。
    if (_sealed case final previous? when _clock.elapsedMilliseconds < 160) {
      await _segments.cancelActive(recorder);
      _levels.length = _sealedLevels;
      _clock.reset();
      return previous;
    }
    final path = await _segments.seal(recorder);
    _sealedTime = _elapsed;
    _sealedLevels = _levels.length;
    _clock.reset();
    return path;
  }

  void _pauseControl() {
    if (_task != null || !_active || _closing) return;
    if (_draft == null) {
      if (_elapsed.inMilliseconds < _minimumMilliseconds) return;
      _stopSegmentClock();
    }
    _task = _switchDraft();
  }

  ChatVoiceDraft _makeDraft(String path) => ChatVoiceDraft(
    path,
    _sealedTime,
    List<double>.of(_levels, growable: false),
    () => _notice('voicePreviewFailed'),
    minimumTrim: Duration(
      milliseconds: ChatVoiceSegments.isWindows ? 200 : 1000,
    ),
  );

  Future<String> _trimDraft(ChatVoiceDraft draft) async {
    if (!draft.trimmed) return draft.path;
    final path = await _segments.trim(draft.left, draft.right);
    final start = (draft.left * _levels.length).floor();
    final end = (draft.right * _levels.length).ceil();
    _levels.removeRange(end, _levels.length);
    _levels.removeRange(0, start);
    _sealedLevels = _levels.length;
    _sealedTime = draft.selection;
    return path;
  }

  bool _trimOnResume(ChatVoiceDraft draft) => ChatVoiceSegments.isWindows
      ? draft.trimmed
      : draft.left > .01 || draft.right < .99;

  Future<bool> _confirmTrim(ChatVoiceDraft draft) async {
    if (ChatVoiceSegments.isWindows || !_trimOnResume(draft)) return true;
    final preferences = Credentials();
    try {
      if (await preferences.readVoiceTrimConfirmed()) return true;
    } on Exception {
      // 无法读取偏好时仍提示，不直接裁剪。
    }
    if (!mounted || _closing || _interrupted) return false;
    draft.pause();
    final confirmed = await confirmTg(
      context,
      widget.strings,
      widget.strings('voiceTrimTitle'),
      widget.strings('voiceTrimResumeMessage'),
    );
    if (confirmed) {
      try {
        await preferences.saveVoiceTrimConfirmed();
      } on Exception {
        // 保存偏好失败不影响本次确认。
      }
    }
    return confirmed;
  }

  Future<void> _switchDraft() async {
    var failed = false;
    try {
      if (_draft case final draft?) {
        if (!await _confirmTrim(draft) || _closing || _interrupted) return;
        _draft = null;
        widget.recording.draft.value = null;
        await draft.close();
        if (_closing || _interrupted) return;
        try {
          if (_trimOnResume(draft)) await _trimDraft(draft);
          final micId = mounted ? TgPreferences.readOf(context).preferredMicId : '';
          await _segments.start(_recorder!, deviceId: micId);
        } on Exception {
          if (!_closing && !_interrupted) {
            final restored = _makeDraft(_sealed!);
            if (_sealed == draft.path) restored.restoreSelection(draft);
            widget.recording.draft.value = restored;
            _update(() => _draft = restored);
            _notice('voiceRecordFailed');
          }
          return;
        }
        if (_closing || _interrupted) {
          await _segments.cancelActive(_recorder!);
          return;
        }
        _update(_startSegmentClock);
      } else {
        final path = await _sealSegment();
        if (_closing || _interrupted) return;
        final draft = _makeDraft(path);
        widget.recording.draft.value = draft;
        _update(() => _draft = draft);
      }
    } on Exception {
      failed = true;
      _notice('voiceRecordFailed');
    } finally {
      _task = null;
      if (!_closing && (_interrupted || failed)) _finish(send: false);
    }
  }

}
