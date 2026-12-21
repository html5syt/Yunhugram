import '../../../core/client.dart';

/// 单个贴纸条目（对应云湖 `v1/sticker/*` 中的 `stickerItem`）。
typedef StickerItem = ({
  int id,
  String name,
  String key,
  String url,
  int packId,
  String createBy,
});

/// 单个贴纸包（对应云湖 `v1/sticker/list` 与 `v1/sticker/detail`）。
typedef StickerPack = ({
  int id,
  String name,
  String createBy,
  int userCount,
  int sort,
  List<StickerItem> items,
});

/// 贴纸包作者信息。
typedef StickerPackAuthor = ({
  String userId,
  String nickname,
  String avatarUrl,
});

/// 贴纸包详情（含包体与作者信息）。
typedef StickerPackDetail = ({
  StickerPack pack,
  StickerPackAuthor? author,
});

StickerItem parseStickerItem(Map<String, dynamic> map) => (
  id: (map['id'] as num?)?.toInt() ?? 0,
  name: (map['name'] as String?) ?? '',
  key: (map['key'] as String?) ?? '',
  url: (map['url'] as String?) ?? '',
  packId: (map['packId'] as num?)?.toInt() ?? 0,
  createBy: (map['createBy'] as String?) ?? '',
);

StickerPack parseStickerPack(Map<String, dynamic> map) {
  final rawItems = (map['items'] as List?) ?? const [];
  return (
    id: (map['id'] as num?)?.toInt() ?? 0,
    name: (map['name'] as String?) ?? '',
    createBy: (map['createBy'] as String?) ?? '',
    userCount: (map['userCount'] as num?)?.toInt() ?? 0,
    sort: (map['sort'] as num?)?.toInt() ?? 0,
    items: [
      for (final item in rawItems)
        if (item is Map) parseStickerItem(Map<String, dynamic>.from(item)),
    ],
  );
}

StickerPackDetail parseStickerPackDetail(Map<String, dynamic> map) {
  final packMap = map['pack'] is Map
      ? Map<String, dynamic>.from(map['pack'] as Map)
      : const <String, dynamic>{};
  final authorRaw = map['author'];
  StickerPackAuthor? author;
  if (authorRaw is Map) {
    final a = Map<String, dynamic>.from(authorRaw);
    final nick = (a['nickname'] as String?) ?? '';
    final uid = (a['userId'] as String?) ?? '';
    if (nick.isNotEmpty || uid.isNotEmpty) {
      author = (
        userId: uid,
        nickname: nick,
        avatarUrl: (a['avatarUrl'] as String?) ?? '',
      );
    }
  }
  return (pack: parseStickerPack(packMap), author: author);
}

/// 进程内轻量贴纸包列表缓存，避免反复切换面板标签页时闪烁加载。
class StickerPackCache {
  StickerPackCache._();

  static final StickerPackCache instance = StickerPackCache._();

  List<StickerPack>? _packs;
  int _version = 0;

  List<StickerPack>? get packs => _packs;
  int get version => _version;

  bool containsPack(int packId) =>
      _packs?.any((p) => p.id == packId) ?? false;

  Future<List<StickerPack>> load(
    CoreClient client, {
    bool force = false,
  }) async {
    if (!force && _packs != null) return _packs!;
    final res = await client.request('getStickerPacks');
    final raw = (res['packs'] as List?) ?? const [];
    final list = [
      for (final item in raw)
        if (item is Map) parseStickerPack(Map<String, dynamic>.from(item)),
    ];
    _packs = list;
    _version++;
    return list;
  }

  void invalidate() {
    _packs = null;
    _version++;
  }
}
