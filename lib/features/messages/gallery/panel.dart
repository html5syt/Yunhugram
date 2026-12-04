import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import 'preview.dart';
import 'tile.dart';

typedef GalleryResult = ({List<ChatAttachment> items, bool browseFiles});

/// 打开手机相册，文件入口独立走系统选择器。
Future<GalleryResult?> showChatGallery(BuildContext context, Strings s) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final theme = InheritedTheme.capture(from: context, to: navigator.context);
  final reduce = MediaQuery.disableAnimationsOf(context);
  return navigator.push(
    PageRouteBuilder<GalleryResult>(
      opaque: false,
      barrierColor: const Color(0x66000000),
      barrierDismissible: true,
      barrierLabel: s('attach'),
      transitionDuration: Duration(milliseconds: reduce ? 0 : 380),
      reverseTransitionDuration: Duration(milliseconds: reduce ? 0 : 220),
      pageBuilder: (_, _, _) => theme.wrap(_Gallery(s)),
      transitionsBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
          CurvedAnimation(
            parent: animation,
            curve: const Cubic(.23, 1, .32, 1),
          ),
        ),
        child: child,
      ),
    ),
  );
}

class _Gallery extends StatefulWidget {
  const _Gallery(this.s);
  final Strings s;

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  static const _pageSize = 60;
  static const _selectionLimit = 10;
  final _scroll = ScrollController();
  final _chosen = <String, AssetEntity>{};
  final _assets = <AssetEntity>[];
  List<AssetPathEntity> _albums = [];
  PermissionState? _permission;
  int _album = 0, _page = 0;
  bool _more = true, _loading = false, _exporting = false, _failed = false;
  String? _error;
  Future<void>? _paging;
  bool _previewing = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
    unawaited(_loadAlbums());
  }

  void _nearEnd() {
    if (_scroll.position.extentAfter < 320) unawaited(_loadPage());
  }

  Future<void> _loadAlbums({bool updateLimited = false}) async {
    if (_loading || _exporting) return;
    setState(() => _loading = true);
    try {
      if (updateLimited) await PhotoManager.presentLimited();
      final permission = await PhotoManager.requestPermissionExtend();
      final albums = permission.hasAccess
          ? await PhotoManager.getAssetPathList(type: RequestType.common)
          : <AssetPathEntity>[];
      if (!mounted) return;
      _permission = permission;
      _albums = albums;
      _chosen.clear();
      _selectAlbum(0);
    } on Exception {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  void _selectAlbum(int index) {
    setState(() {
      _album = index;
      _assets.clear();
      _page = 0;
      _more = true;
      _failed = false;
      _error = null;
      _loading = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_loadPage());
  }

  Future<void> _loadPage() {
    // 预览和网格接近末尾时等待同一页请求。
    if (_paging case final pending?) return pending;
    if (_loading || !_more || _albums.isEmpty) return Future.value();
    return _paging = _fetchPage().whenComplete(() => _paging = null);
  }

  Future<void> _fetchPage() async {
    setState(() => _loading = true);
    try {
      final page = await _albums[_album].getAssetListPaged(
        page: _page,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _assets.addAll(page);
        _page++;
        _more = page.length == _pageSize;
        _failed = false;
      });
    } on Exception {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _chooseAlbum(BuildContext anchor) async {
    if (_albums.length < 2 || _loading || _exporting) return;
    final result = await showTgMenu(anchor, [
      for (var i = 0; i < _albums.length; i++)
        TgMenuItem(
          '$i',
          i == 0 ? widget.s('gallery') : _albums[i].name,
          'msg_gallery',
          selected: i == _album,
        ),
    ], label: widget.s('gallery'));
    final selected = int.tryParse(result ?? '');
    if (mounted && selected != null && selected != _album && !_loading) {
      _selectAlbum(selected);
    }
  }

  void _toggle(AssetEntity asset) => setState(() {
    _error = null;
    toggleGallerySelection(_chosen, asset, _selectionLimit);
  });

  Future<void> _preview(int index) async {
    if (_previewing || _exporting) return;
    _previewing = true;
    try {
      final send = await showGalleryPreview(
        context,
        widget.s,
        assets: _assets,
        initialIndex: index,
        chosen: _chosen,
        selectionLimit: _selectionLimit,
        loadMore: _loadPage,
        originFor: (asset) => GalleryTileKey(asset).readOrigin(),
      );
      if (!mounted) return;
      setState(() => _error = null);
      if (send == true) await _send();
    } finally {
      _previewing = false;
    }
  }

  Future<void> _send() async {
    setState(() {
      _exporting = true;
      _error = null;
    });
    try {
      final items = <ChatAttachment>[];
      for (final asset in _chosen.values) {
        final video = asset.type == AssetType.video;
        final file = await asset.file;
        if (!mounted) return;
        final ext = file?.path.split('.').last.toLowerCase();
        if (file == null ||
            (video
                ? ext != 'mp4'
                : !const {'jpeg', 'jpg', 'png', 'webp'}.contains(ext))) {
          setState(() => _error = 'galleryUnsupported');
          return;
        }
        final size = await file.length();
        if (!mounted) return;
        if (size == 0 || size > maxChatAttachmentBytes) {
          setState(() => _error = 'attachmentSizeLimit');
          return;
        }
        items.add((
          kind: video ? ChatAttachmentKind.video : ChatAttachmentKind.image,
          path: file.path,
          duration: video ? asset.duration : null,
        ));
      }
      if (mounted) Navigator.pop(context, (items: items, browseFiles: false));
    } on Exception {
      if (mounted) setState(() => _error = 'attachmentOpenFailed');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final palette = TgTheme.of(context);
    final media = MediaQuery.of(context);
    final columns =
        media.size.shortestSide >= 600 ||
            media.orientation == Orientation.landscape
        ? 4
        : 3;
    final orders = {
      for (final (index, id) in _chosen.keys.indexed) id: index + 1,
    };
    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: FractionallySizedBox(
          heightFactor: media.orientation == Orientation.landscape ? .96 : .76,
          widthFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              child: ColoredBox(
                color: palette.panel.surface,
                child: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      GestureDetector(
                        onVerticalDragEnd: (details) {
                          if ((details.primaryVelocity ?? 0) > 180 &&
                              !_exporting) {
                            Navigator.pop(context);
                          }
                        },
                        child: SizedBox(
                          height: 16,
                          width: double.infinity,
                          child: Center(
                            child: Container(
                              width: 36,
                              height: 4,
                              decoration: BoxDecoration(
                                color: palette.divider,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          TgBarButton(
                            'ic_ab_back',
                            label: s('cancel'),
                            height: 48,
                            onTap: () => Navigator.pop(context),
                          ),
                          Expanded(
                            child: Builder(
                              builder: (anchor) => TgTextButton(
                                _album == 0 || _albums.isEmpty
                                    ? s('gallery')
                                    : _albums[_album].name,
                                onPressed: () => _chooseAlbum(anchor),
                              ),
                            ),
                          ),
                          if (_permission == PermissionState.limited)
                            TgTextButton(
                              s('galleryManageAccess'),
                              onPressed: () => _loadAlbums(updateLimited: true),
                            ),
                        ],
                      ),
                      Expanded(
                        child: _assets.isEmpty
                            ? Center(
                                child: _loading
                                    ? const TgProgress()
                                    : _permission?.hasAccess == false
                                    ? TgTextButton(
                                        s('galleryAllowAccess'),
                                        onPressed: () =>
                                            PhotoManager.openSetting(),
                                      )
                                    : _failed
                                    ? TgTextButton(
                                        s('attachmentOpenFailed'),
                                        onPressed: _albums.isEmpty
                                            ? _loadAlbums
                                            : _loadPage,
                                      )
                                    : Text(
                                        s('galleryEmpty'),
                                        style: Tg.text(
                                          15,
                                          color: palette.secondaryText,
                                        ),
                                      ),
                              )
                            : GridView.builder(
                                controller: _scroll,
                                padding: const EdgeInsets.all(2),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: columns,
                                      mainAxisSpacing: 2,
                                      crossAxisSpacing: 2,
                                    ),
                                itemCount: _assets.length,
                                itemBuilder: (_, index) {
                                  final asset = _assets[index];
                                  final selected = orders[asset.id] ?? 0;
                                  return GalleryTile(
                                    key: GalleryTileKey(asset),
                                    asset: asset,
                                    order: selected,
                                    label: s(
                                      asset.type == AssetType.video
                                          ? 'attachmentVideo'
                                          : 'attachmentPhoto',
                                    ),
                                    selectionLabel: s(
                                      selected == 0
                                          ? 'gallerySelect'
                                          : 'galleryDeselect',
                                    ),
                                    onSelect: _exporting
                                        ? null
                                        : () => _toggle(asset),
                                    onPreview: _exporting
                                        ? null
                                        : () => _preview(index),
                                  );
                                },
                              ),
                      ),
                      if (_error case final error?)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            s(error),
                            style: Tg.text(14, color: palette.errorText),
                          ),
                        ),
                      Row(
                        children: [
                          TgBarButton(
                            'msg_input_attach2',
                            label: s('attachmentFile'),
                            height: 48,
                            onTap: () {
                              if (!_exporting) {
                                Navigator.pop(context, (
                                  items: <ChatAttachment>[],
                                  browseFiles: true,
                                ));
                              }
                            },
                          ),
                          const Spacer(),
                          if (_exporting)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 14),
                              child: TgProgress(),
                            )
                          else if (_chosen.isNotEmpty)
                            TgTextButton(
                              '${s('send')} (${_chosen.length})',
                              onPressed: _send,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
