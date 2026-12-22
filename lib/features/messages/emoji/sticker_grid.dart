import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../media/page.dart';
import '../media/photo.dart';
import '../../../ui/toast.dart';

/// 选中个人收藏表情时传出的结构化数据。
typedef StickerPick = ({
  String key,
  String expressionId,
  int itemId,
  int packId,
});

/// 展示云湖个人收藏表情（`v1/expression/list`），支持发送、置顶与移除。
class ChatStickerGrid extends StatefulWidget {
  const ChatStickerGrid({
    required this.client,
    required this.strings,
    required this.desktop,
    required this.onPick,
    super.key,
  });

  final CoreClient client;
  final Strings strings;
  final bool desktop;
  final ValueChanged<StickerPick> onPick;

  @override
  State<ChatStickerGrid> createState() => _ChatStickerGridState();
}

class _ChatStickerGridState extends State<ChatStickerGrid> {
  List<Map<String, dynamic>>? _favorites;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ChatStickerGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.client != widget.client) {
      _favorites = null;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = _favorites == null;
      _error = null;
    });
    try {
      final res = await widget.client.request('getExpressions');
      if (!mounted) return;
      _favorites = (res['expressions'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
    } on ClientError catch (e) {
      if (mounted) _error = e.message;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openMenu(Map<String, dynamic> item, Offset? position) async {
    final id = (item['id'] as num?)?.toInt() ?? 0;
    if (id <= 0) return;
    final s = widget.strings;
    final action = await showTgMenu(
      context,
      [
        TgMenuItem('view', s('openMedia'), 'msg_gallery'),
        TgMenuItem('pin', s('pinExpression'), 'msg_pin'),
        TgMenuItem(
          'delete',
          s('removeFavorite'),
          'msg_delete',
          destructive: true,
        ),
      ],
      label: s('favoritesTab'),
      position: position,
    );
    if (!mounted || action == null) return;
    if (action == 'view') {
      final fullUri = Uri.tryParse((item['url'] as String?) ?? '');
      if (fullUri != null) {
        await openChatMedia(
          context,
          s,
          (
            kind: ChatAttachmentKind.image,
            uri: fullUri,
            name: (item['name'] as String?) ?? s('favoritesTab'),
            seconds: 0,
            bytes: 0,
            aspect: null,
          ),
        );
      }
      return;
    }
    if (action == 'pin') {
      try {
        await widget.client.request('toppingExpression', {'id': id});
        if (mounted) await _load();
      } on ClientError catch (e) {
        if (mounted) showTgToast(context, e.message, error: true);
      }
      return;
    }
    if (action == 'delete') {
      if (!await confirmTg(
        context,
        s,
        s('removeFavorite'),
        s('removeFavoriteConfirm'),
        action: 'delete',
        destructive: true,
      )) {
        return;
      }
      try {
        await widget.client.request('deleteExpression', {'id': id});
        if (!mounted) return;
        setState(() {
          _favorites = [
            for (final e in _favorites ?? const [])
              if ((e['id'] as num?)?.toInt() != id) e,
          ];
        });
      } on ClientError catch (e) {
        if (mounted) showTgToast(context, e.message, error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final s = widget.strings;
    if (_loading) {
      return const Center(child: TgProgress());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: Tg.text(13, color: palette.secondaryText),
          ),
        ),
      );
    }
    final columns = widget.desktop ? 4 : 5;
    final list = _favorites ?? const [];
    if (list.isEmpty) {
      return Center(
        child: Text(
          s('noFavorites'),
          style: Tg.text(14, color: palette.secondaryText),
        ),
      );
    }
    return GridView.builder(
      scrollCacheExtent: const ScrollCacheExtent.pixels(120),
      padding: EdgeInsets.fromLTRB(8, 8, 8, widget.desktop ? 8 : 56),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: list.length,
      itemBuilder: (context, i) {
        final item = list[i];
        final url = (item['url'] as String?) ?? '';
        final key = (item['key'] as String?) ?? url;
        final id = (item['id'] as num?)?.toInt() ?? 0;
        return _ExpressionTile(
          url: url,
          onTap: () => widget.onPick((
            key: key,
            expressionId: id > 0 ? '$id' : '',
            itemId: 0,
            packId: 0,
          )),
          onMenu: (pos) => _openMenu(item, pos),
        );
      },
    );
  }
}

class _ExpressionTile extends StatelessWidget {
  const _ExpressionTile({
    required this.url,
    required this.onTap,
    required this.onMenu,
  });

  final String url;
  final VoidCallback onTap;
  final ValueChanged<Offset?> onMenu;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url);
    final palette = TgTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPressStart: (details) => onMenu(details.globalPosition),
      onSecondaryTapUp: (details) => onMenu(details.globalPosition),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: uri == null
            ? ColoredBox(color: palette.groupedSurface)
            : Image(
                image: ResizeImage(
                  ChatPhoto(uri, thumbnailWidth: 160, persistCache: false),
                  width: 192,
                  height: 192,
                  policy: ResizeImagePolicy.fit,
                ),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    ColoredBox(color: palette.groupedSurface),
              ),
      ),
    );
  }
}
