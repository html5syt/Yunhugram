import 'dart:async';
import '../../../ui/controls/editable_text.dart';

import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../../../ui/toast.dart';
import '../attachment_kind.dart';
import '../media/page.dart';
import '../media/photo.dart';
import 'sticker_grid.dart';
import 'sticker_models.dart';
import 'sticker_pack_manager.dart';
import 'sticker_pack_sheet.dart';

/// 对照 Telegram 贴纸面板（桌面端弹窗与移动端抽屉）的贴纸包网格、搜索栏、快捷缩略图导航栏与管理入口。
class ChatStickerPacksView extends StatefulWidget {
  const ChatStickerPacksView({
    required this.client,
    required this.strings,
    required this.desktop,
    required this.onPick,
    this.selfId,
    this.onSearchModeChanged,
    super.key,
  });

  final CoreClient client;
  final Strings strings;
  final bool desktop;
  final ValueChanged<StickerPick> onPick;
  final String? selfId;
  final ValueChanged<bool>? onSearchModeChanged;

  @override
  ChatStickerPacksViewState createState() => ChatStickerPacksViewState();
}

class ChatStickerPacksViewState extends State<ChatStickerPacksView> {
  final _searchInput = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  final _packKeys = <int, GlobalKey>{};

  List<StickerPack> _packs = const [];
  bool _loading = true;
  String? _error;
  String _query = '';
  bool _searchActive = false;
  int _activePackId = 0;

  @override
  void initState() {
    super.initState();
    _searchInput.addListener(_onQueryChanged);
    _searchFocus.addListener(_onSearchFocus);
    final cached = StickerPackCache.instance.packs;
    if (cached != null) {
      _packs = cached;
      _loading = false;
      if (cached.isNotEmpty) _activePackId = cached.first.id;
    }
    unawaited(_load(force: cached == null));
  }

  @override
  void dispose() {
    _searchFocus.removeListener(_onSearchFocus);
    _searchInput.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    final next = _searchInput.text.trim().toLowerCase();
    if (next == _query) return;
    setState(() => _query = next);
  }

  void _onSearchFocus() {
    if (widget.desktop) return;
    if (_searchFocus.hasFocus && !_searchActive) {
      setState(() => _searchActive = true);
      widget.onSearchModeChanged?.call(true);
    }
  }

  /// 退出贴纸搜索状态并收起软键盘，返回本次是否处理了返回动作。
  bool closeSearch() {
    if (!_searchActive && _searchInput.text.isEmpty) return false;
    _searchInput.clear();
    if (_searchActive) {
      _searchFocus.unfocus();
      setState(() => _searchActive = false);
      widget.onSearchModeChanged?.call(false);
    }
    return true;
  }

  /// 打开贴纸包管理弹窗／抽屉（供移动端底栏与桌面端底栏齿轮按钮共用）。
  Future<void> openManager() => showStickerPackManager(
    context,
    client: widget.client,
    strings: widget.strings,
    selfId: widget.selfId,
    onPickSticker: widget.onPick,
    onChanged: () => unawaited(_load(force: true)),
  );

  Future<void> _load({bool force = false}) async {
    if (force && _packs.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final packs = await StickerPackCache.instance.load(
        widget.client,
        force: force,
      );
      if (!mounted) return;
      setState(() {
        _packs = packs;
        _loading = false;
        _error = null;
        if (packs.isNotEmpty && !packs.any((p) => p.id == _activePackId)) {
          _activePackId = packs.first.id;
        }
      });
    } on ClientError catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  void _jumpToPack(int packId) {
    setState(() => _activePackId = packId);
    final ctx = _packKeys[packId]?.currentContext;
    if (ctx == null) return;
    unawaited(
      Scrollable.ensureVisible(
        ctx,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  Future<void> _removePackQuick(StickerPack pack) async {
    final s = widget.strings;
    final owner = widget.selfId != null &&
        widget.selfId!.isNotEmpty &&
        pack.createBy == widget.selfId;
    final ok = await confirmTg(
      context,
      s,
      s(owner ? 'stickerPackDelete' : 'stickerPackRemove'),
      s(owner ? 'stickerPackDeleteConfirm' : 'stickerPackRemoveConfirm')
          .replaceFirst('{name}', pack.name),
      action: 'delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await widget.client.request(
        owner ? 'deleteStickerPack' : 'removeStickerPack',
        {'id': pack.id},
      );
      StickerPackCache.instance.invalidate();
      if (mounted) {
        showTgToast(
          context,
          s(owner ? 'stickerPackDeleted' : 'stickerPackRemoved'),
        );
        await _load(force: true);
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    }
  }

  Future<void> _openItemMenu(
    StickerPack pack,
    StickerItem item,
    Offset? pos,
  ) async {
    final s = widget.strings;
    final action = await showTgMenu(
      context,
      [
        TgMenuItem('send', s('stickerSend'), 'msg_send'),
        TgMenuItem('view', s('openMedia'), 'msg_gallery'),
        TgMenuItem('fav', s('addToExpressions'), 'msg_pin'),
        TgMenuItem('pack', s('stickerPackView'), 'msg_search'),
      ],
      label: item.name.isNotEmpty ? item.name : pack.name,
      position: pos,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'send':
        widget.onPick((
          key: item.key,
          expressionId: '',
          itemId: item.id,
          packId: pack.id,
        ));
      case 'view':
        final fullUri = Uri.tryParse(item.url);
        if (fullUri != null) {
          await openChatMedia(
            context,
            s,
            (
              kind: ChatAttachmentKind.image,
              uri: fullUri,
              name: item.name.isNotEmpty ? item.name : pack.name,
              seconds: 0,
              bytes: 0,
              aspect: null,
            ),
          );
        }
      case 'fav':
        try {
          await widget.client.request('addExpression', {'url': item.url});
          if (mounted) showTgToast(context, s('addedToExpressions'));
        } on ClientError catch (e) {
          if (mounted) showTgToast(context, e.message, error: true);
        }
      case 'pack':
        await showStickerPackSheet(
          context,
          client: widget.client,
          strings: s,
          packId: pack.id,
          selfId: widget.selfId,
          initialPack: pack,
          onPickSticker: widget.onPick,
          onChanged: () => unawaited(_load(force: true)),
        );
    }
  }

  List<StickerPack> get _filteredPacks {
    if (_query.isEmpty) return _packs;
    final out = <StickerPack>[];
    for (final pack in _packs) {
      if (pack.name.toLowerCase().contains(_query)) {
        out.add(pack);
        continue;
      }
      final matched = [
        for (final item in pack.items)
          if (item.name.toLowerCase().contains(_query)) item,
      ];
      if (matched.isNotEmpty) {
        out.add((
          id: pack.id,
          name: pack.name,
          createBy: pack.createBy,
          userCount: pack.userCount,
          sort: pack.sort,
          items: matched,
        ));
      }
    }
    return out;
  }

  Widget _buildSearchBar(TgPalette p, Strings s) {
    final fill = p.brightness == Brightness.dark
        ? const Color(0x18ffffff)
        : const Color(0x12000000);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        10,
        widget.desktop ? 8 : 6,
        10,
        widget.desktop ? 6 : 6,
      ),
      child: Container(
        height: widget.desktop ? 32 : 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(widget.desktop ? 16 : 18),
        ),
        child: Row(
          children: [
            TgIcon('msg_search', size: 16, color: p.secondaryText),
            const SizedBox(width: 8),
            Expanded(
              child: Stack(
                alignment: AlignmentDirectional.centerStart,
                children: [
                  if (_query.isEmpty)
                    Text(
                      s('searchStickers'),
                      style: Tg.text(13.5, color: p.secondaryText),
                    ),
                  TgEditableText(
                    controller: _searchInput,
                    focusNode: _searchFocus,
                    style: Tg.text(13.5, color: p.primaryText),
                    cursorColor: p.accentText,
                    backgroundCursorColor: p.secondaryText,
                  ),
                ],
              ),
            ),
            if (_query.isNotEmpty || _searchActive)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (_query.isNotEmpty) {
                    _searchInput.clear();
                  } else {
                    closeSearch();
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: TgIcon(
                    'miniplayer_close',
                    size: 14,
                    color: p.secondaryText,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPackStrip(TgPalette p, Strings s, {required bool showGear}) {
    final activeBg = p.accentText.withValues(alpha: 0.16);
    return SizedBox(
      height: widget.desktop ? 42 : 40,
      child: Row(
        children: [
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              itemCount: _packs.length,
              itemBuilder: (context, i) {
                final pack = _packs[i];
                final active = pack.id == _activePackId;
                final uri = pack.items.isNotEmpty
                    ? Uri.tryParse(pack.items.first.url)
                    : null;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _jumpToPack(pack.id),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 34,
                      height: 34,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: active ? activeBg : const Color(0x00000000),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: uri == null
                          ? Center(
                              child: Text(
                                pack.name.isEmpty ? '?' : pack.name[0],
                                style: Tg.text(
                                  12,
                                  color: active
                                      ? p.accentText
                                      : p.secondaryText,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            )
                          : Image(
                              image: ResizeImage(
                                ChatPhoto(uri, thumbnailWidth: 80, persistCache: false),
                                width: 96,
                                height: 96,
                                policy: ResizeImagePolicy.fit,
                              ),
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (showGear)
            TgButton(
              key: const ValueKey('sticker_pack_settings_btn'),
              label: s('stickerPackManage'),
              radius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              onPressed: openManager,
              child: TgIcon('msg_settings', size: 19, color: p.secondaryText),
            ),
        ],
      ),
    );
  }

  Widget _buildContent(TgPalette p, Strings s) {
    if (_loading) {
      return const Center(child: TgProgress());
    }
    if (_error != null && _packs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: Tg.text(13, color: p.secondaryText),
          ),
        ),
      );
    }
    final visible = _filteredPacks;
    if (visible.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _query.isEmpty ? s('noStickers') : s('searchEmpty'),
              style: Tg.text(14, color: p.secondaryText),
            ),
            if (_query.isEmpty) ...[
              const SizedBox(height: 10),
              TgTextButton(
                s('stickerPackManage'),
                textColor: p.accentText,
                onPressed: openManager,
              ),
            ],
          ],
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      scrollCacheExtent: const ScrollCacheExtent.pixels(120),
      padding: EdgeInsets.fromLTRB(
        10,
        2,
        10,
        widget.desktop ? 10 : 56,
      ),
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final pack = visible[index];
        final key = _packKeys.putIfAbsent(pack.id, GlobalKey.new);
        return Padding(
          key: key,
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 4, 2, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => showStickerPackSheet(
                          context,
                          client: widget.client,
                          strings: s,
                          packId: pack.id,
                          selfId: widget.selfId,
                          initialPack: pack,
                          onPickSticker: widget.onPick,
                          onChanged: () => unawaited(_load(force: true)),
                        ),
                        child: Text(
                          pack.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(
                            13,
                            color: p.secondaryText,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    if (widget.desktop)
                      TgButton(
                        label: s('stickerPackRemove'),
                        radius: 12,
                        padding: const EdgeInsets.all(4),
                        onPressed: () => _removePackQuick(pack),
                        child: TgIcon(
                          'miniplayer_close',
                          size: 13,
                          color: p.secondaryText,
                        ),
                      ),
                  ],
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 5,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemCount: pack.items.length,
                itemBuilder: (context, i) {
                  final item = pack.items[i];
                  return _StickerThumbTile(
                    url: item.url,
                    onTap: () => widget.onPick((
                      key: item.key,
                      expressionId: '',
                      itemId: item.id,
                      packId: pack.id,
                    )),
                    onMenu: (pos) => _openItemMenu(pack, item, pos),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    if (widget.desktop) {
      return Column(
        children: [
          _buildSearchBar(p, s),
          Expanded(child: _buildContent(p, s)),
          ColoredBox(color: p.divider, child: const SizedBox(height: 0.5)),
          _buildPackStrip(p, s, showGear: true),
        ],
      );
    }
    return Column(
      children: [
        if (_packs.isNotEmpty) _buildPackStrip(p, s, showGear: false),
        _buildSearchBar(p, s),
        Expanded(child: _buildContent(p, s)),
      ],
    );
  }
}

class _StickerThumbTile extends StatefulWidget {
  const _StickerThumbTile({
    required this.url,
    required this.onTap,
    required this.onMenu,
  });

  final String url;
  final VoidCallback onTap;
  final ValueChanged<Offset?> onMenu;

  @override
  State<_StickerThumbTile> createState() => _StickerThumbTileState();
}

class _StickerThumbTileState extends State<_StickerThumbTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(widget.url);
    final p = TgTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPressStart: (d) => widget.onMenu(d.globalPosition),
        onSecondaryTapUp: (d) => widget.onMenu(d.globalPosition),
        child: AnimatedScale(
          scale: _hovered ? 1.07 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: uri == null
                ? ColoredBox(color: p.groupedSurface)
                : Image(
                    image: ResizeImage(
                      ChatPhoto(uri, thumbnailWidth: 160, persistCache: false),
                      width: 192,
                      height: 192,
                      policy: ResizeImagePolicy.fit,
                    ),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        ColoredBox(color: p.groupedSurface),
                  ),
          ),
        ),
      ),
    );
  }
}
