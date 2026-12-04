import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models.dart';

enum FolderChatType {
  contacts(1),
  groups(2),
  bots(3);

  const FolderChatType(this.peerType);
  final int peerType;
}

/// 会话键包含类型；手动添加的会话不受自动排除规则影响。
class ChatFolder {
  ChatFolder({
    required this.id,
    required this.title,
    Iterable<FolderChatType> types = const [],
    Iterable<String> included = const [],
    Iterable<String> excluded = const [],
    this.hideMuted = false,
    this.hideRead = false,
  }) : types = Set.unmodifiable(types),
       included = Set.unmodifiable(included),
       excluded = Set.unmodifiable(excluded);

  static const limit = 10;
  static const titleLimit = 12;
  final String id, title;
  final Set<FolderChatType> types;
  final Set<String> included, excluded;
  final bool hideMuted, hideRead;

  bool accepts(Conversation row) {
    final key = row.peer.key;
    if (excluded.contains(key)) return false;
    if (included.contains(key)) return true;
    if (hideRead && row.unread == 0 && !row.mentioned ||
        hideMuted && row.muted && !row.mentioned) {
      return false;
    }
    return types.any((type) => type.peerType == row.peer.type);
  }

  factory ChatFolder.fromJson(Map<String, dynamic> value) => ChatFolder(
    id: value['id'] as String,
    title: value['title'] as String,
    types: (value['types'] as List).cast<String>().map(
      FolderChatType.values.byName,
    ),
    included: (value['included'] as List).cast<String>(),
    excluded: (value['excluded'] as List).cast<String>(),
    hideMuted: value['hideMuted'] as bool,
    hideRead: value['hideRead'] as bool,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'types': types.map((type) => type.name).toList(),
    'included': included.toList(),
    'excluded': excluded.toList(),
    'hideMuted': hideMuted,
    'hideRead': hideRead,
  };
}

/// 文件按账号分开，采用版本化快照供后续导入导出复用。
class ChatFolderStore extends ChangeNotifier {
  ChatFolderStore(
    this.accountId, {
    this.directory = getApplicationSupportDirectory,
  }) {
    ready = load();
  }

  final String accountId;
  late final Future<void> ready;
  final Future<Directory> Function() directory;
  List<ChatFolder> _folders = const [];
  List<ChatFolder> get folders => _folders;
  String? _selected;
  /// 当前选中的聊天文件夹编号；为空表示「所有聊天」。
  String? get selected =>
      _selected != null && _folders.any((f) => f.id == _selected)
      ? _selected
      : null;

  void select(String? id) {
    final next = id != null && _folders.any((f) => f.id == id) ? id : null;
    if (_selected == next) return;
    _selected = next;
    notifyListeners();
  }

  bool _busy = false, _loaded = false, _disposed = false;
  bool get busy => _busy;
  bool get loaded => _loaded;

  Future<File> _file() async {
    final root = await directory();
    final name = base64Url.encode(utf8.encode(accountId));
    return File('${root.path}/chat-folders/$name.json');
  }

  static List<ChatFolder> decode(String snapshot) {
    final v = jsonDecode(snapshot) as Map<String, dynamic>;
    if (v['version'] != 1) throw const FormatException('不支持的文件夹版本');
    final result = (v['folders'] as List)
        .cast<Map<String, dynamic>>()
        .map(ChatFolder.fromJson)
        .toList(growable: false);
    _validate(result);
    return List.unmodifiable(result);
  }

  static void _validate(List<ChatFolder> value) {
    if (value.length > ChatFolder.limit ||
        value.map((folder) => folder.id).toSet().length != value.length ||
        value.any(
          (folder) =>
              folder.id.isEmpty ||
              folder.title.trim().isEmpty ||
              (folder.types.isEmpty && folder.included.isEmpty),
        )) {
      throw const FormatException('无效的聊天文件夹');
    }
  }

  static String encode(List<ChatFolder> folders) => jsonEncode({
    'version': 1,
    'folders': folders.map((folder) => folder.toJson()).toList(),
  });

  Future<void> load() async {
    if (_busy || _loaded || _disposed) return;
    _busy = true;
    notifyListeners();
    try {
      final file = await _file();
      _folders = await file.exists()
          ? decode(await file.readAsString())
          : const [];
      _loaded = true;
    } catch (_) {
      // 保留损坏或暂时读不到的原文件，不以空设置覆盖它。
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> replace(List<ChatFolder> value) async {
    if (_busy || !_loaded || _disposed) throw StateError('文件夹不可写');
    final next = List<ChatFolder>.unmodifiable(value);
    _validate(next);
    _busy = true;
    notifyListeners();
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(encode(next), flush: true);
      await temporary.rename(file.path);
      _folders = next;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 每组规则只在摘要或规则变化时遍历列表，同时准备行重排索引和未读数。
class FolderRows {
  FolderRows(List<Conversation> source, [ChatFolder? folder])
    : rows = folder == null
          ? source
          : List.unmodifiable(source.where(folder.accepts)) {
    var total = 0, unmuted = 0;
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      _positions[row.peer.key] = i;
      if (row.unread != 0 || row.mentioned) {
        total++;
        if (!row.muted || row.mentioned) unmuted++;
      }
    }
    unread = total;
    activeUnread = unmuted;
  }

  final List<Conversation> rows;
  final _positions = <String, int>{};
  late final int unread, activeUnread;

  int? indexOf(Key key) =>
      key is ValueKey<String> ? _positions[key.value] : null;
}
