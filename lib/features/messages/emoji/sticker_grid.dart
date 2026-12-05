import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../media/photo.dart';

/// 选中贴纸或个人收藏表情时传出的结构化数据。
typedef StickerPick = ({
  String key,
  String expressionId,
  int itemId,
  int packId,
});

/// 展示云湖收藏贴纸包（`v1/sticker/list`）或个人收藏表情（`v1/expression/list`）。
class ChatStickerGrid extends StatefulWidget {
  const ChatStickerGrid({
    required this.client,
    required this.strings,
    required this.favorites,
    required this.desktop,
    required this.onPick,
    super.key,
  });

  final CoreClient client;
  final Strings strings;
  final bool favorites, desktop;
  final ValueChanged<StickerPick> onPick;

  @override
  State<ChatStickerGrid> createState() => _ChatStickerGridState();
}

class _ChatStickerGridState extends State<ChatStickerGrid> {
  List<Map<String, dynamic>>? _packs;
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
    if (oldWidget.favorites != widget.favorites ||
        oldWidget.client != widget.client) {
      _load();
    }
  }

  Future<void> _load() async {
    if (widget.favorites && _favorites != null) {
      setState(() => _loading = false);
      return;
    }
    if (!widget.favorites && _packs != null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (widget.favorites) {
        final res = await widget.client.request('getExpressions');
        if (!mounted) return;
        _favorites = (res['expressions'] as List? ?? const [])
            .cast<Map<String, dynamic>>();
      } else {
        final res = await widget.client.request('getStickers');
        if (!mounted) return;
        _packs = (res['packs'] as List? ?? const [])
            .cast<Map<String, dynamic>>();
      }
    } on ClientError catch (e) {
      if (mounted) _error = e.message;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteFavorite(Map<String, dynamic> item) async {
    final id = (item['id'] as num?)?.toInt() ?? 0;
    if (id <= 0) return;
    final s = widget.strings;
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
      if (mounted) await noticeTg(context, s, e.message);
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
    if (widget.favorites) {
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
        padding: const EdgeInsets.all(8),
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
          return _StickerTile(
            url: url,
            onTap: () => widget.onPick((
              key: key,
              expressionId: id > 0 ? '$id' : '',
              itemId: 0,
              packId: 0,
            )),
            onLongPress: () => _deleteFavorite(item),
          );
        },
      );
    }
    final packs = _packs ?? const [];
    if (packs.isEmpty) {
      return Center(
        child: Text(
          s('noStickers'),
          style: Tg.text(14, color: palette.secondaryText),
        ),
      );
    }
    return CustomScrollView(
      slivers: [
        for (final pack in packs) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Text(
                (pack['name'] as String?) ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Tg.text(
                  13,
                  color: palette.secondaryText,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: (pack['items'] as List? ?? const []).length,
              itemBuilder: (context, i) {
                final item = (pack['items'] as List)[i] as Map<String, dynamic>;
                final url = (item['url'] as String?) ?? '';
                final key = (item['key'] as String?) ?? url;
                return _StickerTile(
                  url: url,
                  onTap: () => widget.onPick((
                    key: key,
                    expressionId: '',
                    itemId: (item['id'] as num?)?.toInt() ?? 0,
                    packId: (item['packId'] as num?)?.toInt() ?? 0,
                  )),
                );
              },
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
      ],
    );
  }
}

class _StickerTile extends StatelessWidget {
  const _StickerTile({
    required this.url,
    required this.onTap,
    this.onLongPress,
  });

  final String url;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url);
    final palette = TgTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: uri == null
            ? ColoredBox(color: palette.groupedSurface)
            : Image(
                image: ResizeImage(
                  ChatPhoto(uri),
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
