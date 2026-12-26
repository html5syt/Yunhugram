import 'dart:async';
import '../../../ui/controls/editable_text.dart';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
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
import '../attachment_kind.dart';
import '../media/page.dart';
import '../media/photo.dart';
import 'sticker_grid.dart';
import 'sticker_models.dart';

/// 对照 Telegram 贴纸包详情界面展示：桌面端为居中弹性弹窗，移动端为底部可关闭抽屉。
Future<void> showStickerPackSheet(
  BuildContext context, {
  required CoreClient client,
  required Strings strings,
  required int packId,
  String? selfId,
  StickerPack? initialPack,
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
    barrierLabel: strings('stickerPackView'),
    barrierColor: const Color(0x80000000),
    transitionDuration: reduced
        ? Duration.zero
        : Duration(milliseconds: desktop ? 190 : 240),
    pageBuilder: (dialogCtx, _, _) => themes.wrap(
      _StickerPackDialogBody(
        client: client,
        strings: strings,
        packId: packId,
        selfId: selfId,
        desktop: desktop,
        initialPack: initialPack,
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

class _StickerPackDialogBody extends StatefulWidget {
  const _StickerPackDialogBody({
    required this.client,
    required this.strings,
    required this.packId,
    required this.desktop,
    this.selfId,
    this.initialPack,
    this.onPickSticker,
    this.onChanged,
  });

  final CoreClient client;
  final Strings strings;
  final int packId;
  final bool desktop;
  final String? selfId;
  final StickerPack? initialPack;
  final ValueChanged<StickerPick>? onPickSticker;
  final VoidCallback? onChanged;

  @override
  State<_StickerPackDialogBody> createState() => _StickerPackDialogBodyState();
}

class _StickerPackDialogBodyState extends State<_StickerPackDialogBody> {
  StickerPack? _pack;
  StickerPackAuthor? _author;
  bool _loading = true;
  bool _busy = false;
  bool _inCollection = false;
  String? _error;

  bool get _isOwner =>
      _pack != null &&
      widget.selfId != null &&
      widget.selfId!.isNotEmpty &&
      _pack!.createBy == widget.selfId;

  @override
  void initState() {
    super.initState();
    _pack = widget.initialPack;
    _inCollection = StickerPackCache.instance.containsPack(widget.packId);
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = _pack == null;
      _error = null;
    });
    try {
      final packs = await StickerPackCache.instance.load(widget.client);
      final res = await widget.client.request('getStickerPackDetail', {
        'id': widget.packId,
      });
      if (!mounted) return;
      final detail = parseStickerPackDetail(res);
      setState(() {
        _pack = detail.pack;
        _author = detail.author;
        _inCollection = packs.any((p) => p.id == widget.packId);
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

  Future<void> _togglePack() async {
    final pack = _pack;
    if (_busy || pack == null) return;
    setState(() => _busy = true);
    try {
      if (_inCollection) {
        await widget.client.request('removeStickerPack', {'id': pack.id});
        StickerPackCache.instance.invalidate();
        widget.onChanged?.call();
        if (!mounted) return;
        setState(() => _inCollection = false);
        showTgToast(context, widget.strings('stickerPackRemoved'));
      } else {
        await widget.client.request('addStickerPack', {'id': pack.id});
        StickerPackCache.instance.invalidate();
        widget.onChanged?.call();
        if (!mounted) return;
        setState(() => _inCollection = true);
        showTgToast(context, widget.strings('stickerPackAdded'));
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addStickerImage() async {
    final pack = _pack;
    if (_busy || pack == null) return;
    const typeGroup = XTypeGroup(
      label: 'Images',
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'gif'],
    );
    final file = await openFile(acceptedTypeGroups: [typeGroup]);
    if (file == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.client.request('addStickerToPack', {
        'stickerPackId': pack.id,
        'path': file.path,
        'name': file.name.replaceAll(RegExp(r'\.[^.]+$'), ''),
      });
      StickerPackCache.instance.invalidate();
      widget.onChanged?.call();
      if (mounted) await _load();
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renamePack() async {
    final pack = _pack;
    if (pack == null) return;
    final next = await showStickerNameInput(
      context,
      strings: widget.strings,
      title: widget.strings('stickerPackRename'),
      hint: widget.strings('stickerPackCreateHint'),
      initialValue: pack.name,
    );
    if (next == null || next.isEmpty || next == pack.name || !mounted) return;
    try {
      await widget.client.request('renameStickerPack', {
        'id': pack.id,
        'name': next,
      });
      StickerPackCache.instance.invalidate();
      widget.onChanged?.call();
      if (mounted) await _load();
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    }
  }

  Future<void> _deletePack() async {
    final pack = _pack;
    if (pack == null) return;
    final ok = await confirmTg(
      context,
      widget.strings,
      widget.strings('stickerPackDelete'),
      widget.strings('stickerPackDeleteConfirm').replaceFirst('{name}', pack.name),
      action: 'delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await widget.client.request('deleteStickerPack', {'id': pack.id});
      StickerPackCache.instance.invalidate();
      widget.onChanged?.call();
      if (mounted) {
        showTgToast(context, widget.strings('stickerPackDeleted'));
        Navigator.of(context).pop();
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    }
  }

  Future<void> _openMoreMenu(BuildContext anchor) async {
    final pack = _pack;
    if (pack == null) return;
    final s = widget.strings;
    final action = await showTgMenu(
      anchor,
      [
        TgMenuItem('copy', s('stickerPackCopyId'), 'menu_copy_s'),
        if (_isOwner) TgMenuItem('add', s('stickerPackAddItem'), 'poll_add_plus'),
        if (_isOwner) TgMenuItem('rename', s('stickerPackRename'), 'msg_edit'),
        if (_isOwner)
          TgMenuItem(
            'delete',
            s('stickerPackDelete'),
            'msg_delete',
            destructive: true,
          ),
      ],
      label: s('more'),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: '${pack.id}'));
        if (mounted) showTgToast(context, s('copied'));
      case 'add':
        await _addStickerImage();
      case 'rename':
        await _renamePack();
      case 'delete':
        await _deletePack();
    }
  }

  Future<void> _openItemMenu(StickerItem item, Offset? pos) async {
    final s = widget.strings;
    final action = await showTgMenu(
      context,
      [
        if (widget.onPickSticker != null)
          TgMenuItem('send', s('stickerSend'), 'msg_send'),
        TgMenuItem('view', s('openMedia'), 'msg_gallery'),
        TgMenuItem('fav', s('addToExpressions'), 'msg_pin'),
        if (_isOwner) TgMenuItem('rename', s('stickerItemRename'), 'msg_edit'),
        if (_isOwner)
          TgMenuItem(
            'remove',
            s('stickerItemRemove'),
            'msg_delete',
            destructive: true,
          ),
      ],
      label: item.name.isNotEmpty ? item.name : s('stickersTab'),
      position: pos,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'send':
        widget.onPickSticker?.call((
          key: item.key,
          expressionId: '',
          itemId: item.id,
          packId: item.packId > 0 ? item.packId : widget.packId,
        ));
        Navigator.of(context).pop();
      case 'view':
        final fullUri = Uri.tryParse(item.url);
        if (fullUri != null) {
          await openChatMedia(
            context,
            s,
            (
              kind: ChatAttachmentKind.image,
              uri: fullUri,
              name: item.name.isNotEmpty ? item.name : (_pack?.name ?? ''),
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
      case 'rename':
        final next = await showStickerNameInput(
          context,
          strings: s,
          title: s('stickerItemRename'),
          hint: s('stickerItemNameHint'),
          initialValue: item.name,
        );
        if (next == null || next.isEmpty || !mounted) return;
        try {
          await widget.client.request('renameStickerItem', {
            'id': item.id,
            'name': next,
          });
          StickerPackCache.instance.invalidate();
          widget.onChanged?.call();
          if (mounted) await _load();
        } on ClientError catch (e) {
          if (mounted) showTgToast(context, e.message, error: true);
        }
      case 'remove':
        final ok = await confirmTg(
          context,
          s,
          s('stickerItemRemove'),
          s('stickerItemRemoveConfirm'),
          action: 'delete',
          destructive: true,
        );
        if (!ok || !mounted) return;
        try {
          await widget.client.request('removeStickerItem', {'id': item.id});
          StickerPackCache.instance.invalidate();
          widget.onChanged?.call();
          if (mounted) await _load();
        } on ClientError catch (e) {
          if (mounted) showTgToast(context, e.message, error: true);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    final pack = _pack;
    final items = pack?.items ?? const <StickerItem>[];
    final body = Column(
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      pack?.name.isNotEmpty == true
                          ? pack!.name
                          : s('stickersTab'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tg.text(
                        17,
                        color: p.primaryText,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (_author != null && _author!.nickname.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          s('stickerAuthor')
                              .replaceFirst('{name}', _author!.nickname),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(12.5, color: p.secondaryText),
                        ),
                      ),
                  ],
                ),
              ),
              Builder(
                builder: (btnCtx) => TgButton(
                  label: s('more'),
                  radius: 18,
                  padding: const EdgeInsets.all(8),
                  onPressed: pack == null ? null : () => _openMoreMenu(btnCtx),
                  child: TgIcon('media_more', size: 20, color: p.secondaryText),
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
        Flexible(
          child: _loading
              ? const SizedBox(height: 180, child: Center(child: TgProgress()))
              : _error != null && items.isEmpty
              ? SizedBox(
                  height: 160,
                  child: Center(
                    child: Text(
                      _error!,
                      style: Tg.text(13.5, color: p.secondaryText),
                    ),
                  ),
                )
              : GridView.builder(
                  shrinkWrap: true,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(120),
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final item = items[i];
                    final uri = Uri.tryParse(item.url);
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onPickSticker == null
                          ? null
                          : () {
                              widget.onPickSticker!((
                                key: item.key,
                                expressionId: '',
                                itemId: item.id,
                                packId: item.packId > 0
                                    ? item.packId
                                    : widget.packId,
                              ));
                              Navigator.of(context).pop();
                            },
                      onLongPressStart: (d) =>
                          _openItemMenu(item, d.globalPosition),
                      onSecondaryTapUp: (d) =>
                          _openItemMenu(item, d.globalPosition),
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
                    );
                  },
                ),
        ),
        if (pack != null)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
              child: _isOwner
                  ? _ActionPillButton(
                      label: s('stickerPackAddItem'),
                      bg: p.accentText,
                      fg: const Color(0xffffffff),
                      busy: _busy,
                      onPressed: _addStickerImage,
                    )
                  : _ActionPillButton(
                      label: _inCollection
                          ? s('stickerPackRemove')
                          : s('stickerPackAddCount')
                              .replaceFirst('{count}', '${items.length}'),
                      badge: _inCollection ? '${items.length}' : null,
                      bg: _inCollection
                          ? p.errorText.withValues(alpha: 0.14)
                          : p.accentText,
                      fg: _inCollection
                          ? p.errorText
                          : const Color(0xffffffff),
                      busy: _busy,
                      onPressed: _togglePack,
                    ),
            ),
          ),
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
                child: body,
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
          child: ColoredBox(color: p.panel.surface, child: body),
        ),
      ),
    );
  }
}

class _ActionPillButton extends StatelessWidget {
  const _ActionPillButton({
    required this.label,
    required this.bg,
    required this.fg,
    required this.busy,
    required this.onPressed,
    this.badge,
  });

  final String label;
  final String? badge;
  final Color bg, fg;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TgButton(
        label: label,
        radius: 12,
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
        onPressed: busy ? null : onPressed,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: Tg.text(15, color: fg, weight: FontWeight.w600),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badge!,
                  style: Tg.text(12.5, color: fg, weight: FontWeight.w600),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 贴纸包／贴纸名称或编号输入的 Telegram 风格弹窗（完全跟随当前主题配色）。
Future<String?> showStickerNameInput(
  BuildContext context, {
  required Strings strings,
  required String title,
  required String hint,
  String initialValue = '',
  TextInputType keyboardType = TextInputType.text,
}) {
  return showTgPanel<String>(
    context,
    (dialogCtx) => _StickerTextPrompt(
      strings: strings,
      title: title,
      hint: hint,
      initialValue: initialValue,
      keyboardType: keyboardType,
    ),
    label: title,
  );
}

class _StickerTextPrompt extends StatefulWidget {
  const _StickerTextPrompt({
    required this.strings,
    required this.title,
    required this.hint,
    required this.initialValue,
    required this.keyboardType,
  });

  final Strings strings;
  final String title, hint, initialValue;
  final TextInputType keyboardType;

  @override
  State<_StickerTextPrompt> createState() => _StickerTextPromptState();
}

class _StickerTextPromptState extends State<_StickerTextPrompt> {
  late final _controller = TextEditingController(text: widget.initialValue);
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: Tg.text(17, color: p.primaryText, weight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _controller,
                builder: (_, val, _) => val.text.isEmpty
                    ? Text(
                        widget.hint,
                        style: Tg.text(14.5, color: p.secondaryText),
                      )
                    : const SizedBox.shrink(),
              ),
              TgEditableText(
                controller: _controller,
                focusNode: _focus,
                autofocus: true,
                keyboardType: widget.keyboardType,
                style: Tg.text(14.5, color: p.primaryText),
                cursorColor: p.accentText,
                backgroundCursorColor: p.secondaryText,
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ColoredBox(color: p.accentText, child: const SizedBox(height: 1.5)),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TgTextButton(
                s('cancel'),
                textColor: p.accentText,
                onPressed: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 6),
              TgTextButton(
                s('save'),
                textColor: p.accentText,
                onPressed: _submit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
