import 'dart:convert';

/// 只读取本地支持的 v0.9 组件，不下载目录或运行远端代码。
class A2uiDocument {
  A2uiDocument._(this.id);

  final String id;
  final components = <String, Map<String, dynamic>>{};
  Object? _data;

  static const catalog =
      'https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json';
  static const _types = {
    'Text',
    'Column',
    'Row',
    'List',
    'Card',
    'Image',
    'Badge',
    'Icon',
    'Divider',
    'TextField',
    'CheckBox',
    'Slider',
    'ChoicePicker',
    'Button',
  };

  /// 消息可以是一个数组、带 messages 的对象，或者逐行发送的对象。
  static List<A2uiDocument> read(String source) {
    if (source.isEmpty || source.length > 65536) return const [];
    try {
      Object? decoded;
      try {
        decoded = jsonDecode(source);
      } on FormatException {
        final lines = const LineSplitter()
            .convert(source)
            .where((line) => line.trim().isNotEmpty)
            .take(65);
        decoded = lines.map(jsonDecode).toList();
      }
      final messages = switch (decoded) {
        List<dynamic> rows => rows,
        {'messages': List<dynamic> rows} => rows,
        Map<String, dynamic> row => [row],
        _ => const [],
      };
      if (messages.length > 64) return const [];
      final documents = <String, A2uiDocument>{};
      for (final row in messages) {
        if (row is! Map<String, dynamic> ||
            row['version'] != 'v0.9' ||
            row.length != 2) {
          return const [];
        }
        final kind = row.keys.firstWhere((key) => key != 'version');
        final body = row[kind];
        if (body is! Map<String, dynamic> || body['surfaceId'] is! String) {
          return const [];
        }
        final id = body['surfaceId'] as String;
        if (id.isEmpty || id.length > 128) return const [];
        if (kind == 'createSurface') {
          if (body['catalogId'] != catalog ||
              body['sendDataModel'] == true ||
              documents.length >= 4 ||
              documents.containsKey(id)) {
            return const [];
          }
          documents[id] = A2uiDocument._(id);
          continue;
        }
        final doc = documents[id];
        if (doc == null) return const [];
        switch (kind) {
          case 'updateComponents':
            final rows = body['components'];
            if (rows is! List || rows.length > 96) return const [];
            for (final component in rows) {
              if (component is! Map<String, dynamic> ||
                  component['id'] is! String) {
                return const [];
              }
              final key = component['id'] as String;
              if (key.isEmpty || key.length > 128) return const [];
              doc.components[key] = component;
              if (doc.components.length > 96) return const [];
            }
          case 'updateDataModel':
            final path = body['path'] ?? '/';
            if (path is! String || !doc._update(path, body)) return const [];
          case 'deleteSurface':
            documents.remove(id);
          default:
            return const [];
        }
      }
      return documents.values
          .where((doc) => doc._valid())
          .toList(growable: false);
    } on FormatException {
      return const [];
    }
  }

  static List<String>? _pointer(String path) {
    if (path == '/' || path.isEmpty) return const [];
    if (!path.startsWith('/') || path.length > 320) return null;
    final parts = path.substring(1).split('/');
    if (parts.length > 16) return null;
    return parts
        .map((s) => s.replaceAll('~1', '/').replaceAll('~0', '~'))
        .toList();
  }

  bool _update(String path, Map<String, dynamic> body) {
    final parts = _pointer(path);
    if (parts == null) return false;
    if (parts.isEmpty) {
      _data = body['value'];
      return true;
    }
    _data ??= <String, dynamic>{};
    Object? parent = _data;
    for (final key in parts.take(parts.length - 1)) {
      if (parent is Map<String, dynamic>) {
        parent = parent.putIfAbsent(key, () => <String, dynamic>{});
      } else {
        return false;
      }
    }
    if (parent is! Map<String, dynamic>) return false;
    if (body.containsKey('value')) {
      parent[parts.last] = body['value'];
    } else {
      parent.remove(parts.last);
    }
    return true;
  }

  static String? binding(Object? value) => switch (value) {
    {'path': String path}
        when (value as Map).length == 1 &&
            (_pointer(path)?.isNotEmpty ?? false) =>
      path,
    _ => null,
  };

  Object? resolve(Object? value, [Map<String, Object?> edits = const {}]) {
    final path = binding(value);
    if (path == null) return value;
    if (edits.containsKey(path)) return edits[path];
    Object? result = _data;
    for (final key in _pointer(path)!) {
      final index = int.tryParse(key);
      result = switch (result) {
        Map<String, dynamic> map => map[key],
        List list when index != null && index >= 0 && index < list.length =>
          list[index],
        _ => null,
      };
    }
    return result;
  }

  static List<String>? _children(Map<String, dynamic> node) {
    final kind = node['component'];
    if (kind == 'Row' || kind == 'Column' || kind == 'List') {
      final ids = node['children'];
      if (ids is! List || ids.length > 32 || ids.any((id) => id is! String)) {
        return null;
      }
      return ids.cast<String>();
    }
    if (kind == 'Card' || kind == 'Button') {
      final id = node['child'];
      return id is String ? [id] : null;
    }
    return const [];
  }

  bool _valid() {
    final visited = <String>{};
    final inputs = <String>{};
    bool valid(String id, int depth) {
      final node = components[id];
      if (node == null ||
          depth > 12 ||
          !visited.add(id) ||
          !_types.contains(node['component']) ||
          node.containsKey('checks')) {
        return false;
      }
      final kind = node['component'];
      if (kind == 'TextField' || kind == 'CheckBox' || kind == 'Slider' || kind == 'ChoicePicker') {
        final path = binding(node['value']);
        if (path == null ||
            !inputs.add(path) ||
            node.containsKey('validationRegexp') ||
            node['variant'] == 'obscured') {
          return false;
        }
      }
      if (kind == 'Button' &&
          (components[node['child']]?['component'] != 'Text' ||
              action(node) == null)) {
        return false;
      }
      final children = _children(node);
      return children != null &&
          children.every((child) => valid(child, depth + 1));
    }

    return valid('root', 0);
  }

  static ({String name, Map<String, dynamic> context})? action(
    Map<String, dynamic> node,
  ) {
    final raw = node['action'];
    if (raw case {
      'event': {'name': String name},
    } when raw.length == 1 && name.isNotEmpty && name.length <= 128) {
      final event = raw['event'] as Map;
      final context = event['context'] ?? <String, dynamic>{};
      if (context is Map<String, dynamic> &&
          context.length <= 32 &&
          context.values.every(
            (v) =>
                v == null ||
                v is String ||
                v is bool ||
                v is num ||
                binding(v) != null,
          )) {
        return (name: name, context: context);
      }
    }
    return null;
  }
}
