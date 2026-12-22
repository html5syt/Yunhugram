import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/platform.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../../../ui/toast.dart';
import '../media/photo.dart';
import 'sticker_grid.dart';
import 'sticker_models.dart';
import 'sticker_pack_sheet.dart';

/// 对照 Telegram 贴纸包管理弹窗／抽屉：支持创建贴纸包、按编号添加、上下调整排序、重命名与移除。
Future<void> showStickerPackManager(
  BuildContext context, {
  required CoreClient client,
  required Strings strings,
  String? selfId,
  ValueChanged<StickerPick>? onPickSticker,
  VoidCallback? onChanged,
}) {
  final desktop = tgIsDesktopLayout(context);
  final nav = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: nav.context);
  final reduced = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: strings('stickerPackManage'),
    barrierColor: const Color(0x80000000),
    transitionDuration: reduced
        ? Duration.zero
        : Duration(milliseconds: desktop ? 190 : 240),
    pageBuilder: (dialogCtx, _, _) => themes.wrap(
      _StickerPackManagerBody(
        client: client,
        strings: strings,
        desktop: desktop,
        selfId: selfId,
        onPickSticker: onPickSticker,
        onChanged: onChanged,
      ),
    ),
    transitionBuilder: (_, animation, _, child) {
      if (desktop) {
        final curve = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curve,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curve),
            child: child,
          ),
        );
      }
      final slide = Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(
        CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      );
      return SlideTransition(position: slide, child: child);
    },
  );
}

class _StickerPackManagerBody extends StatefulWidget {
  const _StickerPackManagerBody({
    required this.client,
    required this.strings,
    required this.desktop,
    this.selfId,
    this.onPickSticker,
    this.onChanged,
  });

  final CoreClient client;
  final Strings strings;
  final bool desktop;
  final String? selfId;
  final ValueChanged<StickerPick>? onPickSticker;
  final VoidCallback? onChanged;

  @override
  State<_StickerPackManagerBody> createState() =>
      _StickerPackManagerBodyState();
}

class _StickerPackManagerBodyState extends State<_StickerPackManagerBody> {
  List<StickerPack> _packs = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(force: false));
  }

  Future<void> _load({bool force = true}) async {
    setState(() {
      _loading = _packs.isEmpty;
      _error = null;
    });
    try {
      final list = await StickerPackCache.instance.load(
        widget.client,
        force: force,
      );
      if (!mounted) return;
      setState(() {
        _packs = List<StickerPack>.from(list);
        _loading = false;
      });
    } on ClientError catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  bool _isOwner(StickerPack pack) =>
      widget.selfId != null &&
      widget.selfId!.isNotEmpty &&
      pack.createBy == widget.selfId;

  Future<void> _createPack() async {
    final s = widget.strings;
    final name = await showStickerNameInput(
      context,
      strings: s,
      title: s('stickerPackCreate'),
      hint: s('stickerPackCreateHint'),
    );
    if (name == null || name.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final res = await widget.client.request('createStickerPack', {
        'name': name,
      });
      final newId = (res['id'] as num?)?.toInt() ?? 0;
      StickerPackCache.instance.invalidate();
      widget.onChanged?.call();
      if (!mounted) return;
      showTgToast(context, s('stickerPackCreated'));
      await _load(force: true);
      if (newId > 0 && mounted) {
        await showStickerPackSheet(
          context,
          client: widget.client,
          strings: s,
          packId: newId,
          selfId: widget.selfId,
          onPickSticker: widget.onPickSticker,
          onChanged: () {
            widget.onChanged?.call();
            unawaited(_load(force: true));
          },
        );
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addById() async {
    final s = widget.strings;
    final raw = await showStickerNameInput(
      context,
      strings: s,
      title: s('stickerPackAddById'),
      hint: s('stickerPackIdHint'),
      keyboardType: TextInputType.number,
    );
    if (raw == null || raw.isEmpty || !mounted) return;
    final id = int.tryParse(raw.trim());
    if (id == null || id <= 0) {
      showTgToast(context, s('stickerPackIdHint'), error: true);
      return;
    }
    await showStickerPackSheet(
      context,
      client: widget.client,
      strings: s,
      packId: id,
      selfId: widget.selfId,
      onPickSticker: widget.onPickSticker,
      onChanged: () {
        widget.onChanged?.call();
        unawaited(_load(force: true));
      },
    );
  }

  Future<void> _movePack(int index, int delta) async {
    final next = index + delta;
    if (_busy || next < 0 || next >= _packs.length) return;
    final updated = List<StickerPack>.from(_packs);
    final moved = updated.removeAt(index);
    updated.insert(next, moved);
    setState(() {
      _packs = updated;
      _busy = true;
    });
    try {
      await widget.client.request('sortStickerPacks', {
        'ids': [for (final p in updated) p.id],
      });
      StickerPackCache.instance.invalidate();
      widget.onChanged?.call();
    } on ClientError catch (e) {
      if (mounted) {
        showTgToast(context, e.message, error: true);
        await _load(force: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _packMenu(BuildContext anchor, StickerPack pack, int index) async {
    final s = widget.strings;
    final owner = _isOwner(pack);
    final action = await showTgMenu(
      anchor,
      [
        TgMenuItem('view', s('stickerPackView'), 'msg_search'),
        if (index > 0) TgMenuItem('up', s('stickerMoveUp'), 'msg_pin'),
        if (index < _packs.length - 1)
          TgMenuItem('down', s('stickerMoveDown'), 'msg_arrowright'),
        if (owner) TgMenuItem('rename', s('stickerPackRename'), 'msg_edit'),
        TgMenuItem(
          owner ? 'delete' : 'remove',
          s(owner ? 'stickerPackDelete' : 'stickerPackRemove'),
          'msg_delete',
          destructive: true,
        ),
      ],
      label: pack.name,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'view':
        await showStickerPackSheet(
          context,
          client: widget.client,
          strings: s,
          packId: pack.id,
          selfId: widget.selfId,
          initialPack: pack,
          onPickSticker: widget.onPickSticker,
          onChanged: () {
            widget.onChanged?.call();
            unawaited(_load(force: true));
          },
        );
      case 'up':
        await _movePack(index, -1);
      case 'down':
        await _movePack(index, 1);
      case 'rename':
        final next = await showStickerNameInput(
          context,
          strings: s,
          title: s('stickerPackRename'),
          hint: s('stickerPackCreateHint'),
          initialValue: pack.name,
        );
        if (next == null || next.isEmpty || !mounted) return;
        try {
          await widget.client.request('renameStickerPack', {
            'id': pack.id,
            'name': next,
          });
          StickerPackCache.instance.invalidate();
          widget.onChanged?.call();
          if (mounted) await _load(force: true);
        } on ClientError catch (e) {
          if (mounted) showTgToast(context, e.message, error: true);
        }
      case 'remove':
      case 'delete':
        final isDelete = action == 'delete';
        final ok = await confirmTg(
          context,
          s,
          s(isDelete ? 'stickerPackDelete' : 'stickerPackRemove'),
          s(isDelete ? 'stickerPackDeleteConfirm' : 'stickerPackRemoveConfirm')
              .replaceFirst('{name}', pack.name),
          action: 'delete',
          destructive: true,
        );
        if (!ok || !mounted) return;
        try {
          await widget.client.request(
            isDelete ? 'deleteStickerPack' : 'removeStickerPack',
            {'id': pack.id},
          );
          StickerPackCache.instance.invalidate();
          widget.onChanged?.call();
          if (mounted) {
            showTgToast(
              context,
              s(isDelete ? 'stickerPackDeleted' : 'stickerPackRemoved'),
            );
            await _load(force: true);
          }
        } on ClientError catch (e) {
          if (mounted) showTgToast(context, e.message, error: true);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.desktop)
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: p.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  s('stickerPackManage'),
                  style: Tg.text(
                    17,
                    color: p.primaryText,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.desktop)
                TgButton(
                  label: s('close'),
                  radius: 18,
                  padding: const EdgeInsets.all(8),
                  onPressed: () => Navigator.of(context).pop(),
                  child: TgIcon(
                    'miniplayer_close',
                    size: 18,
                    color: p.secondaryText,
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.groupedSurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: TgButton(
                    label: s('stickerPackCreate'),
                    radius: 10,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    onPressed: _busy ? null : _createPack,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TgIcon('poll_add_plus', size: 17, color: p.accentText),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            s('stickerPackCreate'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tg.text(
                              13.5,
                              color: p.accentText,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.groupedSurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: TgButton(
                    label: s('stickerPackAddById'),
                    radius: 10,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    onPressed: _busy ? null : _addById,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TgIcon('msg_search', size: 17, color: p.accentText),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            s('stickerPackAddById'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tg.text(
                              13.5,
                              color: p.accentText,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        ColoredBox(color: p.divider, child: const SizedBox(height: 0.5)),
        Flexible(
          child: _loading
              ? const SizedBox(height: 180, child: Center(child: TgProgress()))
              : _error != null && _packs.isEmpty
              ? SizedBox(
                  height: 160,
                  child: Center(
                    child: Text(
                      _error!,
                      style: Tg.text(13.5, color: p.secondaryText),
                    ),
                  ),
                )
              : _packs.isEmpty
              ? SizedBox(
                  height: 160,
                  child: Center(
                    child: Text(
                      s('noStickers'),
                      style: Tg.text(14, color: p.secondaryText),
                    ),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: _packs.length,
                  separatorBuilder: (_, _) => Padding(
                    padding: const EdgeInsets.only(left: 68),
                    child: ColoredBox(
                      color: p.divider,
                      child: const SizedBox(height: 0.5),
                    ),
                  ),
                  itemBuilder: (context, i) {
                    final pack = _packs[i];
                    final thumb = pack.items.isNotEmpty
                        ? Uri.tryParse(pack.items.first.url)
                        : null;
                    return TgButton(
                      radius: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      onPressed: () => showStickerPackSheet(
                        context,
                        client: widget.client,
                        strings: s,
                        packId: pack.id,
                        selfId: widget.selfId,
                        initialPack: pack,
                        onPickSticker: widget.onPickSticker,
                        onChanged: () {
                          widget.onChanged?.call();
                          unawaited(_load(force: true));
                        },
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox.square(
                              dimension: 42,
                              child: thumb == null
                                  ? ColoredBox(color: p.groupedSurface)
                                  : Image(
                                      image: ResizeImage(
                                        ChatPhoto(thumb, thumbnailWidth: 96, persistCache: false),
                                        width: 128,
                                        height: 128,
                                        policy: ResizeImagePolicy.fit,
                                      ),
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) =>
                                          ColoredBox(color: p.groupedSurface),
                                    ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  pack.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Tg.text(
                                    14.5,
                                    color: p.primaryText,
                                    weight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  s('stickerCountLabel').replaceFirst(
                                    '{count}',
                                    '${pack.items.length}',
                                  ),
                                  style: Tg.text(12.5, color: p.secondaryText),
                                ),
                              ],
                            ),
                          ),
                          Builder(
                            builder: (btnCtx) => TgButton(
                              label: s('more'),
                              radius: 16,
                              padding: const EdgeInsets.all(6),
                              onPressed: () => _packMenu(btnCtx, pack, i),
                              child: TgIcon(
                                'media_more',
                                size: 19,
                                color: p.secondaryText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        if (!widget.desktop)
          SizedBox(height: MediaQuery.paddingOf(context).bottom),
      ],
    );

    if (widget.desktop) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380, maxHeight: 520),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.panel.surface,
                  boxShadow: [
                    BoxShadow(
                      color: p.brightness == Brightness.dark
                          ? const Color(0x88000000)
                          : const Color(0x33000000),
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: content,
              ),
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          child: ColoredBox(color: p.panel.surface, child: content),
        ),
      ),
    );
  }
}
