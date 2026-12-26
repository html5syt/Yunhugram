import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../l10n/calendar.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/platform.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../video/viewer.dart';
import 'desktop_media_window.dart';
import 'document_card.dart';
import 'export.dart';
import 'photo.dart';
import 'photo_zoom.dart';
import 'transfer.dart';
import 'viewer_chrome.dart';
import 'viewer_transition.dart';

/// 照片画廊条目，用于在全屏查看器中左右切换同一会话的多张图片。
typedef ChatMediaItem = ({ChatMedia media, String sender, DateTime sentAt});

/// 全屏浏览照片和可读文件；多图会话支持左右滑动与方向键统一浏览。
Future<void> openChatMedia(
  BuildContext context,
  Strings s,
  ChatMedia media, {
  MediaOriginReader? origin,
  ({String sender, DateTime sentAt})? details,
  List<ChatMediaItem>? gallery,
  int initialIndex = 0,
}) async {
  if (media.kind == ChatAttachmentKind.video) {
    return openChatVideo(context, s, media, details: details);
  }
  if (!MediaViewerGuard.tryAcquire()) return;
  var openedNative = false;
  try {
    if (tgIsDesktopLayout(context)) {
      openedNative = await openNativeMediaViewer(
        media: media,
        strings: s,
        details: details,
        gallery: gallery,
        initialIndex: initialIndex,
      );
      if (openedNative || !context.mounted) return;
    }
    await pushMediaViewer<void>(
      context,
      origin: origin,
      builder: (_) => ChatMediaViewerPage(
        s,
        media,
        details,
        gallery: gallery,
        initialIndex: initialIndex,
      ),
    );
  } finally {
    MediaViewerGuard.release(clearCooldown: !openedNative);
  }
}

/// 独立媒体查看器页（可供应用内弹层或 Windows 独立查看器窗口直接复用）。
class ChatMediaViewerPage extends StatefulWidget {
  const ChatMediaViewerPage(
    this.s,
    this.media,
    this.details, {
    this.gallery,
    this.initialIndex = 0,
    this.onRequestClose,
    super.key,
  });
  final Strings s;
  final ChatMedia media;
  final ({String sender, DateTime sentAt})? details;
  final List<ChatMediaItem>? gallery;
  final int initialIndex;
  final VoidCallback? onRequestClose;

  @override
  State<ChatMediaViewerPage> createState() => _MediaPageState();
}

class _MediaPageState extends State<ChatMediaViewerPage> {
  static const _white = Color(0xffffffff);
  static const _textLimit = 128 * 1024;
  late int _index = _clampIndex(widget.initialIndex);
  PageController? _pager;

  int _clampIndex(int i) {
    final g = widget.gallery;
    if (g == null || g.isEmpty) return 0;
    return i.clamp(0, g.length - 1);
  }

  bool get _hasGallery =>
      widget.gallery != null && widget.gallery!.length > 1;

  ChatMedia get _currentMedia =>
      _hasGallery ? widget.gallery![_index].media : widget.media;

  ({String sender, DateTime sentAt})? get _currentDetails => _hasGallery
      ? (
          sender: widget.gallery![_index].sender,
          sentAt: widget.gallery![_index].sentAt,
        )
      : widget.details;

  String get _name => chatMediaFilename(_currentMedia);
  String get _ext =>
      _name.contains('.') ? _name.split('.').last.toLowerCase() : '';
  bool get _photo =>
      _currentMedia.kind == ChatAttachmentKind.image ||
      const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'}.contains(_ext);
  bool get _androidPhoto => !tgIsDesktopLayout(context) && _photo;
  bool get _plain => const {
    'txt',
    'log',
    'md',
    'csv',
    'json',
    'xml',
    'yaml',
    'yml',
  }.contains(_ext);
  ChatMediaTransfer? _download, _reader;
  static const _audioFileTypes = {
    'mp3',
    'flac',
    'wav',
    'aac',
    'ogg',
    'opus',
    'm4a',
    'wma',
    'ape',
    'alac',
    'aiff',
    'amr',
    'mid',
    'midi',
  };
  bool get _isAudioFile =>
      (_currentMedia.kind == ChatAttachmentKind.file ||
          _currentMedia.kind == ChatAttachmentKind.audio) &&
      _audioFileTypes.contains(_ext);
  Future<String>? _text;
  SavedChatMedia? _saved;
  final _status = ValueNotifier<(String, double?)?>(null);
  bool _saving = false, _controls = true, _zoomed = false;
  int _attempt = 0;

  bool _mayAnimate(ChatMedia media) {
    final path = media.uri?.path.toLowerCase() ?? '';
    final name = media.name.toLowerCase();
    return path.endsWith('.gif') ||
        path.endsWith('.webp') ||
        name.endsWith('.gif') ||
        name.endsWith('.webp') ||
        !path.contains('.');
  }

  ImageProvider _imageFor(ChatMedia media) {
    final base = ChatPhoto(media.uri!);
    if (_mayAnimate(media)) return base;
    return ResizeImage(
      base,
      width: 2560,
      height: 2560,
      policy: ResizeImagePolicy.fit,
    );
  }

  Future<void> _retryPhoto() async {
    await _imageFor(_currentMedia).evict();
    if (mounted) setState(() => _attempt++);
  }

  @override
  void initState() {
    super.initState();
    if (_hasGallery) _pager = PageController(initialPage: _index);
    if (_plain && !_photo) _text = _readText();
  }

  void _step(int delta) {
    final pager = _pager;
    if (!_hasGallery || pager == null) return;
    final next = (_index + delta).clamp(0, widget.gallery!.length - 1);
    if (next == _index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      pager.jumpToPage(next);
    } else {
      pager.animateToPage(
        next,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<String> _readText() async {
    if (_currentMedia.bytes > _textLimit) throw const FormatException();
    final transfer = _reader = ChatMediaTransfer();
    try {
      return utf8.decode(
        await transfer.bytes(_currentMedia.uri!, limit: _textLimit),
      );
    } finally {
      transfer.close();
      if (identical(_reader, transfer)) _reader = null;
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final box = context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    setState(() => _saving = true);
    _status.value = ('attachmentDownloading', null);
    final transfer = _download = ChatMediaTransfer();
    try {
      final saved = await exportChatMedia(transfer, _currentMedia, origin, (
        value,
      ) {
        if (mounted) _status.value = ('attachmentDownloading', value);
      }, toGallery: _androidPhoto);
      if (mounted) {
        if (saved != null) _saved = saved;
        _status.value = saved == null ? null : ('attachmentSaved', null);
      }
    } on Exception {
      if (mounted) _status.value = ('attachmentDownloadFailed', null);
    } finally {
      transfer.close();
      _download = null;
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openSaved({
    String? path,
    String? uri,
    bool revealOnly = false,
  }) async {
    try {
      final opened = path != null
          ? (revealOnly
                ? await revealChatMedia(path)
                : await openChatMediaExternally(path))
          : await viewSavedChatMedia(
              uri!,
              mime: _isAudioFile ? 'audio/*' : chatMediaMimeForName(_name),
            );
      if (opened) return;
    } on Exception {
      // 文件移动、删除或没有关联的应用时保留下载入口。
    }
    if (mounted) _status.value = ('attachmentOpenFailed', null);
  }

  Future<void> _openFileExternal() async {
    if (_saving) return;
    if (_saved?.path case final savedPath?) {
      await _openSaved(path: savedPath, revealOnly: false);
      return;
    }
    if (_saved?.androidUri case final savedUri?) {
      await _openSaved(uri: savedUri);
      return;
    }
    if (_currentMedia.uri == null) {
      if (mounted) _status.value = ('attachmentOpenFailed', null);
      return;
    }
    final box = context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    setState(() => _saving = true);
    _status.value = ('attachmentDownloading', null);
    final transfer = _download = ChatMediaTransfer();
    try {
      final saved = await openChatFileExternally(
        transfer,
        _currentMedia,
        origin,
        (value) {
          if (mounted) _status.value = ('attachmentDownloading', value);
        },
      );
      if (mounted) {
        if (saved != null) _saved = saved;
        _status.value = saved == null ? ('attachmentOpenFailed', null) : null;
      }
    } on Exception {
      if (mounted) _status.value = ('attachmentOpenFailed', null);
    } finally {
      transfer.close();
      _download = null;
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _pager?.dispose();
    _download?.close();
    _reader?.close();
    _status.dispose();
    super.dispose();
  }

  Widget _photoZoom(ChatMedia media, int keyId) => ChatPhotoZoom(
    key: ValueKey((keyId, _attempt)),
    image: _imageFor(media),
    onZoomChanged: (zoomed) {
      if (_zoomed != zoomed && mounted) {
        setState(() => _zoomed = zoomed);
      }
    },
    onToggleControls: () => setState(() => _controls = !_controls),
    semanticLabel: widget.s('attachmentPhoto'),
    loading: const Center(child: TgProgress(color: _white)),
    errorBuilder: (_, _, _) => Center(
      child: TgTextButton(
        widget.s('attachmentOpenFailed'),
        textColor: _white,
        onPressed: _retryPhoto,
      ),
    ),
  );

  Widget _preview() {
    final s = widget.s;
    if (_photo) {
      if (_hasGallery) {
        final items = widget.gallery!;
        final desktop = tgIsDesktopLayout(context);
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                _step(-1),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                _step(1),
          },
          child: Focus(
            autofocus: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  controller: _pager,
                  physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
                  itemCount: items.length,
                  onPageChanged: (i) => setState(() {
                    _index = i;
                    _zoomed = false;
                  }),
                  itemBuilder: (_, i) => _photoZoom(items[i].media, i),
                ),
                if (desktop && _controls && _index > 0)
                  PositionedDirectional(
                    start: 16,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: _GalleryArrowButton(
                        isNext: false,
                        label: s('back'),
                        onTap: () => _step(-1),
                      ),
                    ),
                  ),
                if (desktop && _controls && _index + 1 < items.length)
                  PositionedDirectional(
                    end: 16,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: _GalleryArrowButton(
                        isNext: true,
                        label: s('next'),
                        onTap: () => _step(1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      }
      return _photoZoom(_currentMedia, 0);
    }
    if (_text case final text?) {
      return FutureBuilder<String>(
        future: text,
        builder: (_, snapshot) {
          if (snapshot.hasError) return _file(s('attachmentNoPreview'));
          if (!snapshot.hasData) {
            return const Center(child: TgProgress(color: _white));
          }
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              24,
              tgIsDesktopLayout(context) ? 40 : 72,
              24,
              64,
            ),
            child: Text(snapshot.data!, style: Tg.text(15, color: _white)),
          );
        },
      );
    }
    return _file(s('attachmentNoPreview'));
  }

  Widget _file(String label) {
    final s = widget.s;
    final path = _saved?.path;
    final sizeText = _currentMedia.bytes > 0
        ? chatMediaSize(_currentMedia.bytes)
        : (_ext.isNotEmpty
              ? '${_ext.toUpperCase()}  ${s('attachmentTapToOpen')}'
              : label);
    final openLabel = _isAudioFile
        ? s('attachmentOpenExternal')
        : s('attachmentOpenWithApp');
    return ValueListenableBuilder<(String, double?)?>(
      valueListenable: _status,
      builder: (_, status, _) {
        final progress = status?.$1 == 'attachmentDownloading'
            ? status?.$2
            : null;
        if (tgIsDesktopLayout(context)) {
          return DesktopMediaDocument(
            name: _name,
            extension: _ext,
            description: sizeText,
            busy: _saving,
            progress: progress,
            downloadLabel: _currentMedia.uri == null ? null : openLabel,
            onDownload: _currentMedia.uri == null ? null : _openFileExternal,
            secondaryLabel: _currentMedia.uri == null
                ? null
                : (path != null ? s('attachmentReveal') : s('attachmentSaveAs')),
            onSecondary: _currentMedia.uri == null
                ? null
                : (path != null
                      ? () => _openSaved(path: path, revealOnly: true)
                      : _save),
          );
        }
        return MobileMediaDocument(
          name: _name,
          extension: _ext,
          description: sizeText,
          busy: _saving,
          progress: progress,
          primaryLabel: _currentMedia.uri == null ? null : openLabel,
          onPrimary: _currentMedia.uri == null ? null : _openFileExternal,
          secondaryLabel: _currentMedia.uri == null
              ? null
              : (path != null
                    ? s('attachmentReveal')
                    : s('attachmentSaveToDevice')),
          onSecondary: _currentMedia.uri == null
              ? null
              : (path != null
                    ? () => _openSaved(path: path, revealOnly: true)
                    : _save),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final details = _photo ? _currentDetails : null;
    final sender = details?.sender;
    final counter = _hasGallery
        ? '${_index + 1} / ${widget.gallery!.length}'
        : null;
    final baseTitle = sender != null && sender.isNotEmpty
        ? sender
        : _currentMedia.kind == ChatAttachmentKind.image
        ? s('attachmentPhoto')
        : _name;
    final dateText = details == null
        ? null
        : chatMediaDateLabel(
            s,
            details.sentAt,
            DateTime.now(),
            use24h: MediaQuery.alwaysUse24HourFormatOf(context),
          );
    final subtitle = switch ((dateText, counter)) {
      (final d?, final c?) => '$d  $c',
      (final d?, null) => d,
      (null, final c?) => c,
      _ => null,
    };
    return ChatMediaViewer(
      strings: s,
      title: baseTitle,
      subtitle: subtitle,
      photoMenu: _androidPhoto,
      controlsVisible: _controls,
      onClose: widget.onRequestClose,
      onBackdropTap: tgIsDesktopLayout(context)
          ? (widget.onRequestClose ?? () => Navigator.pop(context))
          : null,
      onDownload:
          (_saving && !_androidPhoto) ||
              (tgIsDesktopLayout(context) &&
                  !_photo &&
                  !_plain &&
                  _saved?.path == null)
          ? null
          : _save,
      footer: ValueListenableBuilder(
        valueListenable: _status,
        builder: (_, status, _) {
          if (status == null) return const SizedBox.shrink();
          final (key, amount) = status;
          final suffix = amount == null ? '' : ' ${(amount * 100).round()}%';
          return Semantics(
            liveRegion: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x99000000),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Text(
                  '${s(key)}$suffix',
                  style: Tg.text(14, color: _white),
                ),
              ),
            ),
          );
        },
      ),
      child: _preview(),
    );
  }
}

class _GalleryArrowButton extends StatelessWidget {
  const _GalleryArrowButton({
    required this.isNext,
    required this.label,
    required this.onTap,
  });

  final bool isNext;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 48,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0xe020242a),
        shape: BoxShape.circle,
      ),
      child: TgButton(
        label: label,
        radius: 24,
        padding: EdgeInsets.zero,
        highlightColor: const Color(0x33ffffff),
        onPressed: onTap,
        child: Center(
          child: CustomPaint(
            size: const Size.square(24),
            painter: _ViewerChevronPainter(isNext: isNext),
          ),
        ),
      ),
    ),
  );
}

class _ViewerChevronPainter extends CustomPainter {
  const _ViewerChevronPainter({required this.isNext});

  final bool isNext;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final tipX = isNext ? c.dx + 4.5 : c.dx - 4.5;
    final tailX = isNext ? c.dx - 4.5 : c.dx + 4.5;
    final path = Path()
      ..moveTo(tailX, c.dy - 8.5)
      ..lineTo(tipX, c.dy)
      ..lineTo(tailX, c.dy + 8.5);
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..color = const Color(0xffffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ViewerChevronPainter old) => old.isNext != isNext;
}
