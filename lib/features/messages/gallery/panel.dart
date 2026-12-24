import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../core/notifications.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import 'attach_bottom_bar.dart';
import 'camera_tile.dart';
import 'chrome.dart';
import 'files_tab.dart';
import 'local_media_source.dart';
import 'preview.dart';
import 'swipe_select.dart';
import 'tile.dart';

typedef GalleryResult = ({
  List<ChatAttachment> items,
  bool browseFiles,
  ChatAttachmentKind? browseKind,
  String caption,
});

/// 竖屏/移动端 Telegram 样式附件发送面板（对照 `ChatAttachAlert` 与 `ChatAttachAlertPhotoLayout`）：
/// 包含左上角 1x2 实时相机格、三列照片/视频网格、文件页签与底部悬浮毛玻璃胶囊栏。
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
      transitionDuration: Duration(milliseconds: reduce ? 0 : 250),
      reverseTransitionDuration: Duration(milliseconds: reduce ? 0 : 220),
      pageBuilder: (_, _, _) => theme.wrap(_AttachSheet(s)),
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

class _AttachSheet extends StatefulWidget {
  const _AttachSheet(this.s);
  final Strings s;

  @override
  State<_AttachSheet> createState() => _AttachSheetState();
}

class _AttachSheetState extends State<_AttachSheet> {
  static const _pageSize = 60;
  static const _selectionLimit = 10;
  final _usePhotoManager = Platform.isAndroid || Platform.isIOS;
  final _scroll = ScrollController();
  final _caption = TextEditingController();
  final _captionFocus = FocusNode();

  // 移动端相册状态
  final _chosenAssets = <String, AssetEntity>{};
  final _assets = <AssetEntity>[];
  List<AssetPathEntity> _albums = [];
  Map<String, int> _albumCounts = const {};
  PermissionState? _permission;
  int _album = 0, _page = 0, _loadRevision = 0;
  bool _albumPickerOpen = false;
  bool _more = true, _loading = false, _exporting = false, _failed = false;
  Future<void>? _paging;
  bool _previewing = false;

  // 桌面竖屏本地媒体与文件状态
  List<LocalMediaEntry> _localMedia = const [];
  List<LocalMediaEntry> _recentFiles = const [];
  final _chosenLocal = <String, LocalMediaEntry>{};
  bool _loadingLocal = false;
  bool _loadingFiles = false;

  AttachSheetTab _tab = AttachSheetTab.gallery;
  double _heightFactor = 0.68;
  String? _error;

  // 滑动批量多选状态（触屏长按滑动 & 桌面鼠标拖曳）
  final _slotKeys = <int, GlobalKey>{};
  bool _swipeDragging = false;
  bool _swipeSuppressTap = false;
  int _swipeAnchor = -1;
  bool _swipeSelectMode = true;
  Map<String, AssetEntity> _swipeBaseAssets = const {};
  Map<String, LocalMediaEntry> _swipeBaseLocal = const {};

  int get _selectedCount =>
      _usePhotoManager ? _chosenAssets.length : _chosenLocal.length;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
    if (_usePhotoManager) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadAlbums());
      });
    } else {
      final cached = cachedDesktopRecentMedia();
      if (cached != null) {
        _localMedia = cached;
      } else {
        _loadingLocal = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_loadDesktopMedia());
        });
      }
    }
  }

  @override
  void dispose() {
    _caption.dispose();
    _captionFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _nearEnd() {
    if (_usePhotoManager && _scroll.position.extentAfter < 320) {
      unawaited(_loadPage());
    }
  }

  Future<void> _loadDesktopMedia() async {
    setState(() => _loadingLocal = true);
    final items = await loadDesktopRecentMedia();
    if (!mounted) return;
    setState(() {
      _localMedia = items;
      _loadingLocal = false;
    });
  }

  Future<void> _ensureRecentFiles() async {
    if (_usePhotoManager || _loadingFiles || _recentFiles.isNotEmpty) return;
    setState(() => _loadingFiles = true);
    final files = await loadDesktopRecentFiles();
    if (!mounted) return;
    setState(() {
      _recentFiles = files;
      _loadingFiles = false;
    });
  }

  Future<void> _loadAlbums({bool updateLimited = false}) async {
    if (_loading || _exporting) return;
    setState(() => _loading = true);
    try {
      if (updateLimited) await PhotoManager.presentLimited();
      var permission = await PhotoManager.requestPermissionExtend();
      if (Platform.isAndroid && !permission.hasAccess) {
        final granted = await NotificationService.instance
            .requestRuntimePermission('media');
        if (granted) {
          permission = await PhotoManager.requestPermissionExtend();
        }
      }
      final rawAlbums = permission.hasAccess
          ? await PhotoManager.getAssetPathList(
              type: RequestType.common,
              hasAll: true,
              filterOption: FilterOptionGroup(
                orders: const [
                  OrderOption(type: OrderOptionType.createDate, asc: false),
                  OrderOption(type: OrderOptionType.updateDate, asc: false),
                ],
              ),
            )
          : <AssetPathEntity>[];
      final counts = <String, int>{};
      final albums = <AssetPathEntity>[];
      for (final album in rawAlbums) {
        final count = await album.assetCountAsync;
        if (count > 0 || album.isAll) {
          counts[album.id] = count;
          albums.add(album);
        }
      }
      albums.sort((a, b) {
        if (a.isAll != b.isAll) return a.isAll ? -1 : 1;
        return (counts[b.id] ?? 0).compareTo(counts[a.id] ?? 0);
      });
      if (!mounted) return;
      _permission = permission;
      _albums = albums;
      _albumCounts = counts;
      _chosenAssets.clear();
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
    final safeIndex = _albums.isEmpty ? 0 : index.clamp(0, _albums.length - 1);
    _loadRevision++;
    _paging = null;
    setState(() {
      _album = safeIndex;
      _assets.clear();
      _page = 0;
      _more = _albums.isNotEmpty;
      _failed = false;
      _error = null;
      _loading = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (_albums.isNotEmpty) {
      unawaited(_loadPage());
    }
  }

  Future<void> _loadPage() {
    if (_paging case final pending?) return pending;
    if (_loading || !_more || _albums.isEmpty) return Future.value();
    final revision = _loadRevision;
    late final Future<void> task;
    task = _fetchPage(revision).whenComplete(() {
      if (identical(_paging, task)) _paging = null;
    });
    return _paging = task;
  }

  Future<void> _fetchPage(int revision) async {
    final targetAlbum = _albums[_album];
    final targetPage = _page;
    setState(() => _loading = true);
    try {
      final page = await targetAlbum.getAssetListPaged(
        page: targetPage,
        size: _pageSize,
      );
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _assets.addAll(page);
        _page = targetPage + 1;
        _more = page.length == _pageSize;
        _loading = false;
      });
    } on Exception {
      if (mounted && revision == _loadRevision) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  void _toggleAsset(AssetEntity asset) {
    if (_exporting) return;
    setState(() {
      _error = null;
      if (_chosenAssets.remove(asset.id) != null) return;
      if (_chosenAssets.length >= _selectionLimit) {
        _error = widget.s('gallerySelectionLimit');
        return;
      }
      _chosenAssets[asset.id] = asset;
    });
  }

  void _toggleLocal(LocalMediaEntry entry) {
    if (_exporting) return;
    setState(() {
      _error = null;
      if (_chosenLocal.remove(entry.path) != null) return;
      if (_chosenLocal.length >= _selectionLimit) {
        _error = widget.s('gallerySelectionLimit');
        return;
      }
      _chosenLocal[entry.path] = entry;
    });
  }

  void _clearSelection() => setState(() {
    _chosenAssets.clear();
    _chosenLocal.clear();
    _error = null;
  });

  Future<void> _previewAsset(int index) async {
    if (_exporting || _previewing || index < 0 || index >= _assets.length) {
      return;
    }
    _previewing = true;
    try {
      final sendNow = await showGalleryPreview(
        context,
        widget.s,
        assets: _assets,
        initialIndex: index,
        chosen: _chosenAssets,
        selectionLimit: _selectionLimit,
        loadMore: _loadPage,
        originFor: (asset) => GalleryTileKey(asset).readOrigin(),
        captionController: _caption,
      );
      if (mounted) setState(() {});
      if (sendNow == true && mounted) {
        if (_chosenAssets.isEmpty && index < _assets.length) {
          _chosenAssets[_assets[index].id] = _assets[index];
        }
        await _sendSelected();
      }
    } finally {
      _previewing = false;
    }
  }

  Future<void> _sendSelected() async {
    if (_exporting) return;
    if (!_usePhotoManager) {
      final items = <ChatAttachment>[
        for (final entry in _chosenLocal.values)
          (kind: entry.kind, path: entry.path, duration: null),
      ];
      if (items.isNotEmpty && mounted) {
        Navigator.pop<GalleryResult>(context, (
          items: items,
          browseFiles: false,
          browseKind: null,
          caption: _caption.text.trim(),
        ));
      }
      return;
    }
    if (_chosenAssets.isEmpty) return;
    setState(() {
      _exporting = true;
      _error = null;
    });
    final exported = <ChatAttachment>[];
    var oversize = false;
    try {
      for (final asset in _chosenAssets.values) {
        final file = await asset.file;
        if (file == null) continue;
        final length = await file.length();
        if (length <= 0 || length > maxChatAttachmentBytes) {
          oversize = true;
          continue;
        }
        final isVideo = asset.type == AssetType.video;
        exported.add((
          kind: isVideo ? ChatAttachmentKind.video : ChatAttachmentKind.image,
          path: file.path,
          duration: isVideo ? asset.duration : null,
        ));
      }
    } on Exception {
      if (mounted) {
        setState(() {
          _exporting = false;
          _error = widget.s('attachmentOpenFailed');
        });
      }
      return;
    }
    if (!mounted) return;
    if (exported.isEmpty) {
      setState(() {
        _exporting = false;
        _error = widget.s(
          oversize ? 'attachmentSizeLimit' : 'attachmentOpenFailed',
        );
      });
      return;
    }
    Navigator.pop<GalleryResult>(context, (
      items: exported,
      browseFiles: false,
      browseKind: null,
      caption: _caption.text.trim(),
    ));
  }

  void _finishBrowse(ChatAttachmentKind kind) =>
      Navigator.pop<GalleryResult>(context, (
        items: const [],
        browseFiles: true,
        browseKind: kind,
        caption: _caption.text.trim(),
      ));

  void _sendCapturedPhoto(String path) =>
      _sendCapturedMedia(path, isVideo: false);

  void _sendCapturedMedia(String path, {required bool isVideo}) =>
      Navigator.pop<GalleryResult>(context, (
        items: [
          (
            kind: isVideo
                ? ChatAttachmentKind.video
                : ChatAttachmentKind.image,
            path: path,
            duration: null,
          ),
        ],
        browseFiles: false,
        browseKind: null,
        caption: _caption.text.trim(),
      ));

  void _onDragHandleUpdate(DragUpdateDetails details, double screenHeight) {
    if (screenHeight <= 0) return;
    final next = _heightFactor - details.delta.dy / screenHeight;
    setState(() => _heightFactor = next.clamp(0.40, 0.95));
  }

  void _onDragHandleEnd(DragEndDetails details) {
    final vel = details.primaryVelocity ?? 0;
    if ((vel > 360 || _heightFactor < 0.48) && !_exporting) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      if (vel < -240 || _heightFactor > 0.80) {
        _heightFactor = 0.94;
      } else {
        _heightFactor = 0.68;
      }
    });
  }

  String _localizedAlbumName(AssetPathEntity album) {
    final raw = album.name.trim();
    final isZh = widget.s('gallery') != 'Gallery';
    if (album.isAll || raw.isEmpty) {
      return isZh ? '最近' : 'Recent';
    }
    if (!isZh) return raw;
    return switch (raw.toLowerCase()) {
      'recent' || 'recents' || 'all' || 'all photos' || 'all media' => '最近',
      'camera' || 'dcim' => '相机',
      'screenshots' || 'screenshot' => '截屏',
      'download' || 'downloads' => '下载',
      'pictures' => '图片',
      'movies' || 'video' || 'videos' => '视频',
      'favorites' || 'favourites' => '收藏',
      'weixin' || 'wechat' => '微信',
      'screenrecords' || 'screen recordings' => '录屏',
      _ => raw,
    };
  }

  void _toggleAlbumPicker() {
    if (_albums.length <= 1) return;
    setState(() => _albumPickerOpen = !_albumPickerOpen);
  }

  GlobalKey _keyForSlot(int index) =>
      _slotKeys.putIfAbsent(index, () => GlobalKey());

  int? _hitTestSlotIndex(Offset globalPos) {
    for (final entry in _slotKeys.entries) {
      final ro = entry.value.currentContext?.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      final topLeft = ro.localToGlobal(Offset.zero);
      final rect = topLeft & ro.size;
      if (rect.contains(globalPos)) return entry.key;
    }
    return null;
  }

  void _startSwipeAssets(List<AssetEntity> list, int anchor) {
    if (anchor < 0 || anchor >= list.length || _exporting) return;
    final target = list[anchor];
    final selectMode = !_chosenAssets.containsKey(target.id);
    _swipeAnchor = anchor;
    _swipeSelectMode = selectMode;
    _swipeBaseAssets = Map<String, AssetEntity>.of(_chosenAssets);
    setState(() {
      _swipeDragging = true;
      _error = null;
      _applySwipeAssets(list, anchor);
    });
  }

  void _updateSwipeAssets(List<AssetEntity> list, int current) {
    if (!_swipeDragging || current < 0 || current >= list.length) return;
    setState(() => _applySwipeAssets(list, current));
  }

  void _applySwipeAssets(List<AssetEntity> list, int current) {
    final next = computeGalleryRangeSelection<AssetEntity>(
      items: list,
      idOf: (a) => a.id,
      baseSelection: _swipeBaseAssets,
      anchorIndex: _swipeAnchor,
      currentIndex: current,
      selectMode: _swipeSelectMode,
      limit: _selectionLimit,
    );
    _chosenAssets
      ..clear()
      ..addAll(next);
  }

  void _startSwipeLocal(List<LocalMediaEntry> items, int anchor) {
    if (anchor < 0 || anchor >= items.length || _exporting) return;
    final target = items[anchor];
    final selectMode = !_chosenLocal.containsKey(target.path);
    _swipeAnchor = anchor;
    _swipeSelectMode = selectMode;
    _swipeBaseLocal = Map<String, LocalMediaEntry>.of(_chosenLocal);
    setState(() {
      _swipeDragging = true;
      _error = null;
      _applySwipeLocal(items, anchor);
    });
  }

  void _updateSwipeLocal(List<LocalMediaEntry> items, int current) {
    if (!_swipeDragging || current < 0 || current >= items.length) return;
    setState(() => _applySwipeLocal(items, current));
  }

  void _applySwipeLocal(List<LocalMediaEntry> items, int current) {
    final next = computeGalleryRangeSelection<LocalMediaEntry>(
      items: items,
      idOf: (e) => e.path,
      baseSelection: _swipeBaseLocal,
      anchorIndex: _swipeAnchor,
      currentIndex: current,
      selectMode: _swipeSelectMode,
      limit: _selectionLimit,
    );
    _chosenLocal
      ..clear()
      ..addAll(next);
  }

  void _endSwipeSelection() {
    if (!_swipeDragging) return;
    _swipeSuppressTap = true;
    setState(() => _swipeDragging = false);
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      _swipeSuppressTap = false;
    });
  }

  Widget _buildMediaContent(BuildContext context, {required bool videosOnly}) {
    final palette = TgTheme.of(context);
    final s = widget.s;
    if (_usePhotoManager) {
      final list = videosOnly
          ? _assets.where((a) => a.type == AssetType.video).toList()
          : _assets;
      final denied = _permission != null && !_permission!.hasAccess;
      if (list.isEmpty && videosOnly) {
        return _buildVideoFallback(palette, s);
      }
      if (_assets.isEmpty && (_loading || denied || _failed)) {
        return GalleryEmptyView(
          strings: s,
          loading: _loading,
          denied: denied,
          failed: _failed,
          onOpenSettings: PhotoManager.openSetting,
          onRetry: _loadAlbums,
        );
      }
      final orders = {
        for (final (i, id) in _chosenAssets.keys.indexed) id: i + 1,
      };
      return _buildTelegramThreeColumnGrid(
        showCameraTile: !videosOnly,
        itemCount: list.length,
        onStartRange: (idx) => _startSwipeAssets(list, idx),
        onUpdateRange: (idx) => _updateSwipeAssets(list, idx),
        itemBuilder: (index, {double topRightRadius = 0}) {
          final asset = list[index];
          final fullIndex = _assets.indexOf(asset);
          return ClipRRect(
            borderRadius: BorderRadius.only(
              topRight: Radius.circular(topRightRadius),
            ),
            child: GalleryTile(
              key: GalleryTileKey(asset),
              asset: asset,
              order: orders[asset.id] ?? 0,
              label: s(
                asset.type == AssetType.video
                    ? 'attachmentVideo'
                    : 'attachmentPhoto',
              ),
              selectionLabel: s('select'),
              onPreview: () {
                if (!_swipeSuppressTap) _previewAsset(fullIndex);
              },
              onSelect: () {
                if (!_swipeSuppressTap) _toggleAsset(asset);
              },
            ),
          );
        },
        header: videosOnly ? _buildVideoSystemButton(palette, s) : null,
      );
    }

    // 桌面端竖屏：真实本地近期照片/视频网格 + 左上角 1x2 实时摄像头
    final items = videosOnly
        ? _localMedia.where((e) => e.kind == ChatAttachmentKind.video).toList()
        : _localMedia;
    if (_loadingLocal && videosOnly) {
      return GalleryEmptyView(
        strings: s,
        loading: true,
        denied: false,
        failed: false,
        onOpenSettings: () {},
        onRetry: _loadDesktopMedia,
      );
    }
    if (videosOnly && items.isEmpty) {
      return _buildVideoFallback(palette, s);
    }
    final orders = {
      for (final (i, path) in _chosenLocal.keys.indexed) path: i + 1,
    };
    return _buildTelegramThreeColumnGrid(
      showCameraTile: !videosOnly,
      itemCount: items.length,
      onStartRange: (idx) => _startSwipeLocal(items, idx),
      onUpdateRange: (idx) => _updateSwipeLocal(items, idx),
      itemBuilder: (index, {double topRightRadius = 0}) => LocalMediaTile(
        entry: items[index],
        order: orders[items[index].path] ?? 0,
        topRightRadius: topRightRadius,
        onToggle: () {
          if (!_swipeSuppressTap) _toggleLocal(items[index]);
        },
      ),
      header: videosOnly ? _buildVideoSystemButton(palette, s) : null,
    );
  }

  Widget _buildVideoSystemButton(TgPalette p, Strings s) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: p.accentText.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: TgButton(
        label: s('attachBrowseVideos'),
        radius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        onPressed: () => _finishBrowse(ChatAttachmentKind.video),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TgIcon('msg_video', size: 18, color: p.accentText),
            const SizedBox(width: 8),
            Text(
              s('attachBrowseVideos'),
              style: Tg.text(14, color: p.accentText, weight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildVideoFallback(TgPalette p, Strings s) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TgIcon('msg_video', size: 40, color: p.secondaryText),
        const SizedBox(height: 12),
        Text(s('galleryEmpty'), style: Tg.text(14, color: p.secondaryText)),
        const SizedBox(height: 14),
        TgTextButton(
          s('attachBrowseVideos'),
          onPressed: () => _finishBrowse(ChatAttachmentKind.video),
        ),
      ],
    ),
  );

  /// 精准还原 Telegram Android `ChatAttachAlertPhotoLayout`：
  /// 顶部两行左侧为 1x2 实时相机大格、右侧为 2x2 媒体格，下方衔接完整三列网格。
  Widget _buildTelegramThreeColumnGrid({
    required bool showCameraTile,
    required int itemCount,
    required Widget Function(int index, {double topRightRadius}) itemBuilder,
    required void Function(int anchorIndex) onStartRange,
    required void Function(int currentIndex) onUpdateRange,
    Widget? header,
  }) {
    const gap = 2.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        final cell = ((totalWidth - gap * 2) / 3).clamp(48.0, 260.0);
        final topCount = showCameraTile ? (itemCount >= 4 ? 4 : itemCount) : 0;
        final restStart = topCount;
        final restCount = itemCount - restStart;

        Widget buildSlot(int idx, {double topRight = 0}) => idx < itemCount
            ? KeyedSubtree(
                key: _keyForSlot(idx),
                child: itemBuilder(idx, topRightRadius: topRight),
              )
            : const SizedBox.shrink();

        return GallerySwipeSelectRegion(
          scrollController: _scroll,
          hitTestIndex: _hitTestSlotIndex,
          onStartRange: onStartRange,
          onUpdateRange: onUpdateRange,
          onEndRange: _endSwipeSelection,
          child: CustomScrollView(
            controller: _scroll,
            physics: _swipeDragging
                ? const NeverScrollableScrollPhysics()
                : null,
          slivers: [
            if (header != null) SliverToBoxAdapter(child: header),
            if (showCameraTile)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: gap),
                  child: SizedBox(
                    height: cell * 2 + gap,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: cell,
                          child: AttachCameraTile(
                            strings: widget.s,
                            onPhotoCaptured: _sendCapturedPhoto,
                            onMediaCaptured: _sendCapturedMedia,
                            onFallbackPick: () =>
                                _finishBrowse(ChatAttachmentKind.image),
                          ),
                        ),
                        const SizedBox(width: gap),
                        Expanded(
                          child: Column(
                            children: [
                              Expanded(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(child: buildSlot(0)),
                                    const SizedBox(width: gap),
                                    Expanded(
                                      child: buildSlot(1, topRight: 14),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: gap),
                              Expanded(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(child: buildSlot(2)),
                                    const SizedBox(width: gap),
                                    Expanded(child: buildSlot(3)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (restCount > 0)
              SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: gap,
                  crossAxisSpacing: gap,
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) => KeyedSubtree(
                    key: _keyForSlot(restStart + i),
                    child: itemBuilder(restStart + i),
                  ),
                  childCount: restCount,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 92)),
          ],
        ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final s = widget.s;
    final screenH = MediaQuery.sizeOf(context).height;
    final dark = palette.brightness == Brightness.dark;
    final sheetBg = dark ? const Color(0xff141c24) : palette.panel.surface;

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: FractionallySizedBox(
          heightFactor: _heightFactor,
          widthFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(18),
              ),
              child: ColoredBox(
                color: sheetBg,
                child: Stack(
                  children: [
                    Column(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragUpdate: (d) =>
                              _onDragHandleUpdate(d, screenH),
                          onVerticalDragEnd: _onDragHandleEnd,
                          child: SizedBox(
                            height: 22,
                            width: double.infinity,
                            child: Center(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: palette.divider,
                                  borderRadius: BorderRadius.circular(2.5),
                                ),
                                child: const SizedBox(width: 36, height: 4),
                              ),
                            ),
                          ),
                        ),
                        if ((_tab == AttachSheetTab.gallery ||
                                _tab == AttachSheetTab.video) &&
                            _usePhotoManager &&
                            _albums.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: TgButton(
                              label: _localizedAlbumName(_albums[_album]),
                              radius: 14,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              onPressed: _albums.length > 1
                                  ? _toggleAlbumPicker
                                  : null,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _localizedAlbumName(_albums[_album]),
                                    style: Tg.text(
                                      14.5,
                                      color: palette.primaryText,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  if (_albums.length > 1) ...[
                                    const SizedBox(width: 4),
                                    AnimatedRotation(
                                      turns: _albumPickerOpen ? 0.5 : 0.0,
                                      duration: const Duration(
                                        milliseconds: 160,
                                      ),
                                      child: TgIcon(
                                        'expand_arrow_small',
                                        size: 12,
                                        color: palette.secondaryText,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        if (_error case final msg?)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                            child: Text(
                              msg,
                              style: Tg.text(12.5, color: palette.errorText),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        Expanded(
                          child: switch (_tab) {
                            AttachSheetTab.gallery => _buildMediaContent(
                              context,
                              videosOnly: false,
                            ),
                            AttachSheetTab.video => _buildMediaContent(
                              context,
                              videosOnly: true,
                            ),
                            AttachSheetTab.file => AttachFilesTab(
                              strings: s,
                              loading: _loadingFiles,
                              recentFiles: _recentFiles,
                              onBrowseStorage: () =>
                                  _finishBrowse(ChatAttachmentKind.file),
                              onBrowseMediaAsFile: () =>
                                  _finishBrowse(ChatAttachmentKind.file),
                              onPickRecentFile: (file) =>
                                  Navigator.pop<GalleryResult>(context, (
                                    items: [
                                      (
                                        kind: ChatAttachmentKind.file,
                                        path: file.path,
                                        duration: null,
                                      ),
                                    ],
                                    browseFiles: false,
                                    browseKind: null,
                                    caption: _caption.text.trim(),
                                  )),
                            ),
                          },
                        ),
                      ],
                    ),
                    if (_albumPickerOpen && _albums.length > 1) ...[
                      Positioned.fill(
                        top: 56,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _albumPickerOpen = false),
                          child: const ColoredBox(color: Color(0x66000000)),
                        ),
                      ),
                      Positioned(
                        top: 56,
                        left: 16,
                        right: 16,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: screenH * 0.48,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: palette.panel.surface,
                                border: Border.all(
                                  color: palette.divider,
                                  width: 0.5,
                                ),
                              ),
                              child: ListView.separated(
                                shrinkWrap: true,
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                itemCount: _albums.length,
                                separatorBuilder: (_, _) => ColoredBox(
                                  color: palette.divider,
                                  child: const SizedBox(height: 0.5),
                                ),
                                itemBuilder: (_, i) {
                                  final album = _albums[i];
                                  final count = _albumCounts[album.id];
                                  final selected = i == _album;
                                  return TgButton(
                                    label: _localizedAlbumName(album),
                                    radius: 0,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    onPressed: () {
                                      setState(() => _albumPickerOpen = false);
                                      _selectAlbum(i);
                                    },
                                    child: Row(
                                      children: [
                                        TgIcon(
                                          'msg_gallery',
                                          size: 20,
                                          color: selected
                                              ? palette.accentText
                                              : palette.secondaryText,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            _localizedAlbumName(album),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Tg.text(
                                              15,
                                              color: selected
                                                  ? palette.accentText
                                                  : palette.primaryText,
                                              weight: selected
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                        if (count != null)
                                          Text(
                                            '$count',
                                            style: Tg.text(
                                              13,
                                              color: palette.secondaryText,
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.viewInsetsOf(context).bottom,
                      child: AttachBottomBar(
                        captionController: _caption,
                        captionFocus: _captionFocus,
                        strings: s,
                        tab: _tab,
                        selectedCount: _selectedCount,
                        exporting: _exporting,
                        onSelectTab: (next) {
                          setState(() {
                            _tab = next;
                            _albumPickerOpen = false;
                            _error = null;
                          });
                          if (next == AttachSheetTab.file) {
                            unawaited(_ensureRecentFiles());
                          }
                        },
                        onSend: _sendSelected,
                        onClearSelection: _clearSelection,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
