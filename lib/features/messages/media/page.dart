import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/platform.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme.dart';
import '../attachment_kind.dart';
import 'document_card.dart';
import 'export.dart';
import 'photo.dart';
import 'photo_zoom.dart';
import 'transfer.dart';
import 'viewer_chrome.dart';

/// 全屏浏览照片和可读文件；其他文件仍可直接保存。
Future<void> openChatMedia(
  BuildContext context,
  Strings s,
  ChatMedia media,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final theme = InheritedTheme.capture(from: context, to: navigator.context);
  final reduce = MediaQuery.disableAnimationsOf(context);
  await navigator.push<void>(
    PageRouteBuilder(
      transitionDuration: Duration(milliseconds: reduce ? 0 : 200),
      reverseTransitionDuration: Duration(milliseconds: reduce ? 0 : 200),
      pageBuilder: (_, _, _) => theme.wrap(_MediaPage(s, media)),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class _MediaPage extends StatefulWidget {
  const _MediaPage(this.s, this.media);
  final Strings s;
  final ChatMedia media;

  @override
  State<_MediaPage> createState() => _MediaPageState();
}

class _MediaPageState extends State<_MediaPage> {
  static const _white = Color(0xffffffff), _dim = Color(0xffbbbbbb);
  static const _textLimit = 128 * 1024;
  late final _name = chatMediaFilename(widget.media);
  late final _ext = _name.contains('.')
      ? _name.split('.').last.toLowerCase()
      : '';
  bool get _photo =>
      widget.media.kind == ChatAttachmentKind.image ||
      const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'}.contains(_ext);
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
  static const _systemDocumentTypes = {
    'pdf',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'ppt',
    'pptx',
    'odt',
    'ods',
    'odp',
  };
  Future<String>? _text;
  SavedChatMedia? _saved;
  final _status = ValueNotifier<(String, double?)?>(null);
  bool _saving = false, _controls = true;
  int _attempt = 0;
  late final _image = ResizeImage(
    ChatPhoto(widget.media.uri!),
    width: 2560,
    height: 2560,
    policy: ResizeImagePolicy.fit,
  );

  Future<void> _retryPhoto() async {
    await _image.evict();
    if (mounted) setState(() => _attempt++);
  }

  @override
  void initState() {
    super.initState();
    if (_plain && !_photo) _text = _readText();
  }

  Future<String> _readText() async {
    if (widget.media.bytes > _textLimit) throw const FormatException();
    final transfer = _reader = ChatMediaTransfer();
    try {
      return utf8.decode(
        await transfer.bytes(widget.media.uri!, limit: _textLimit),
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
      final saved = await exportChatMedia(transfer, widget.media, origin, (
        value,
      ) {
        if (mounted) _status.value = ('attachmentDownloading', value);
      });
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

  Future<void> _openSaved({String? path, String? uri}) async {
    try {
      final opened = path != null
          ? await revealChatMedia(path)
          : await viewSavedChatMedia(uri!);
      if (opened) return;
    } on Exception {
      // 文件移动、删除或没有关联的应用时保留下载入口。
    }
    if (mounted) _status.value = ('attachmentOpenFailed', null);
  }

  @override
  void dispose() {
    _download?.close();
    _reader?.close();
    _status.dispose();
    super.dispose();
  }

  Widget _preview() {
    final s = widget.s;
    if (_photo) {
      return ChatPhotoZoom(
        onToggleControls: () => setState(() => _controls = !_controls),
        child: Image(
          key: ValueKey(_attempt),
          image: _image,
          fit: BoxFit.contain,
          semanticLabel: s('attachmentPhoto'),
          frameBuilder: (_, child, frame, sync) => frame != null || sync
              ? child
              : const Center(child: TgProgress(color: _white)),
          errorBuilder: (_, _, _) => Center(
            child: TgTextButton(
              s('attachmentOpenFailed'),
              textColor: _white,
              onPressed: _retryPhoto,
            ),
          ),
        ),
      );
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
            padding: EdgeInsets.fromLTRB(24, tgUsesDesktopUi ? 40 : 72, 24, 64),
            child: Text(snapshot.data!, style: Tg.text(15, color: _white)),
          );
        },
      );
    }
    return _file(s('attachmentNoPreview'));
  }

  Widget _file(String label) {
    final s = widget.s;
    final path = _saved?.path, uri = _saved?.androidUri;
    if (tgUsesDesktopUi) {
      return DesktopMediaDocument(
        name: _name,
        extension: _ext,
        description: widget.media.bytes > 0
            ? chatMediaSize(widget.media.bytes)
            : label,
        downloadLabel: _saving || (_plain && path == null)
            ? null
            : s(path == null ? 'attachmentDownload' : 'attachmentReveal'),
        onDownload: path == null ? _save : () => _openSaved(path: path),
      );
    }
    final open = uri != null && _systemDocumentTypes.contains(_ext);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const TgIcon('msg_input_attach2', size: 44, color: _dim),
            const SizedBox(height: 12),
            Text(
              _name,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Tg.text(17, color: _white),
            ),
            const SizedBox(height: 6),
            if (open)
              TgTextButton(
                s('attachmentOpen'),
                textColor: _white,
                onPressed: () => _openSaved(uri: uri),
              )
            else
              Text(label, style: Tg.text(14, color: _dim)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return ChatMediaViewer(
      strings: s,
      title: widget.media.kind == ChatAttachmentKind.image
          ? s('attachmentPhoto')
          : _name,
      controlsVisible: _controls,
      onDownload:
          _saving ||
              (tgUsesDesktopUi && !_photo && !_plain && _saved?.path == null)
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
