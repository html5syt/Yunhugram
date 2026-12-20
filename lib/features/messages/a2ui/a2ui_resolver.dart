import 'dart:convert';

import 'a2ui_data_model.dart';

/// 参照 `a2ui-project/a2ui` (`dart/a2ui_core` 的 `MessageProcessor` + `NodeResolver`)：
/// 将代理下发的 A2UI 协议消息流（支持 v0.9 / v0.9.1 / v1.0 及 v0.8 常见信封）
/// 解析并求值为带数据绑定与模板展开结果的标准化 JSON 组件树 [A2uiResolvedNode]。
class A2uiResolvedAction {
  const A2uiResolvedAction({
    this.eventName,
    this.context = const {},
    this.openUrl,
  });

  final String? eventName;
  final Map<String, Object?> context;
  final String? openUrl;

  Map<String, Object?> toJson() => {
    if (eventName != null) 'event': {'name': eventName, 'context': context},
    if (openUrl != null) 'openUrl': openUrl,
  };
}

class A2uiResolvedTab {
  const A2uiResolvedTab({required this.title, required this.child});
  final String title;
  final A2uiResolvedNode child;

  Map<String, Object?> toJson() => {'title': title, 'child': child.toJson()};
}

class A2uiResolvedCheck {
  const A2uiResolvedCheck({required this.passed, required this.message});
  final bool passed;
  final String message;

  Map<String, Object?> toJson() => {'passed': passed, 'message': message};
}

/// 渲染器解析完成后的单个 JSON 组件节点，可直接序列化为 JSON 或交由 Telegram 自绘组件树渲染。
class A2uiResolvedNode {
  const A2uiResolvedNode({
    required this.id,
    required this.componentId,
    required this.type,
    required this.dataPath,
    this.props = const {},
    this.bindings = const {},
    this.child,
    this.children = const [],
    this.tabs = const [],
    this.modalTrigger,
    this.modalContent,
    this.action,
    this.checks = const [],
  });

  final String id;
  final String componentId;
  final String type;
  final String dataPath;
  final Map<String, Object?> props;
  final Map<String, String> bindings;
  final A2uiResolvedNode? child;
  final List<A2uiResolvedNode> children;
  final List<A2uiResolvedTab> tabs;
  final A2uiResolvedNode? modalTrigger;
  final A2uiResolvedNode? modalContent;
  final A2uiResolvedAction? action;
  final List<A2uiResolvedCheck> checks;

  Map<String, Object?> toJson() => {
    'id': id,
    'componentId': componentId,
    'type': type,
    'dataPath': dataPath,
    'props': props,
    if (bindings.isNotEmpty) 'bindings': bindings,
    if (child != null) 'child': child!.toJson(),
    if (children.isNotEmpty)
      'children': [for (final c in children) c.toJson()],
    if (tabs.isNotEmpty) 'tabs': [for (final t in tabs) t.toJson()],
    if (modalTrigger != null) 'modalTrigger': modalTrigger!.toJson(),
    if (modalContent != null) 'modalContent': modalContent!.toJson(),
    if (action != null) 'action': action!.toJson(),
    if (checks.isNotEmpty) 'checks': [for (final c in checks) c.toJson()],
  };
}

/// 单个 A2UI Surface 状态模型（对应 `a2ui_core` 的 `SurfaceModel`）。
class A2uiSurfaceModel {
  A2uiSurfaceModel({
    required this.id,
    required this.version,
    this.rootId = 'root',
    this.catalogId = '',
    A2uiDataModel? dataModel,
  }) : dataModel = dataModel ?? A2uiDataModel();

  final String id;
  final String version;
  String rootId;
  final String catalogId;
  final A2uiDataModel dataModel;
  final components = <String, Map<String, dynamic>>{};

  /// 按 `NodeResolver` 规则把当前组件表与数据模型解析为完整的 JSON 组件树。
  A2uiResolvedNode? resolveTree({
    Map<String, Object?> overrides = const {},
    String locale = 'zh',
  }) {
    if (!components.containsKey(rootId)) return null;
    final visited = <String>{};
    return _resolveNode(
      componentId: rootId,
      instanceId: rootId,
      basePath: '/',
      overrides: overrides,
      locale: locale,
      visited: visited,
      depth: 0,
    );
  }

  A2uiResolvedNode? _resolveNode({
    required String componentId,
    required String instanceId,
    required String basePath,
    required Map<String, Object?> overrides,
    required String locale,
    required Set<String> visited,
    required int depth,
  }) {
    if (depth > 32) return null;
    final raw = components[componentId];
    if (raw == null) return null;
    final cycleKey = '$componentId@$basePath';
    if (!visited.add(cycleKey)) return null;

    try {
      final type = (raw['component'] as String?) ?? '';
      if (type.isEmpty) return null;

      final props = <String, Object?>{};
      final bindings = <String, String>{};
      for (final entry in raw.entries) {
        final k = entry.key;
        if (k == 'id' ||
            k == 'component' ||
            k == 'child' ||
            k == 'children' ||
            k == 'tabItems' ||
            k == 'trigger' ||
            k == 'content' ||
            k == 'action' ||
            k == 'checks') {
          continue;
        }
        final bPath = A2uiDataModel.bindingPath(entry.value, basePath: basePath);
        if (bPath != null) {
          bindings[k] = bPath;
        }
        if (k == 'options' && entry.value is List) {
          props[k] = [
            for (final opt in entry.value as List)
              if (opt is Map)
                {
                  'label': dataModel.evaluate(
                    opt['label'],
                    basePath: basePath,
                    overrides: overrides,
                    locale: locale,
                  ),
                  'value': dataModel.evaluate(
                    opt['value'] ?? opt['label'],
                    basePath: basePath,
                    overrides: overrides,
                    locale: locale,
                  ),
                }
              else
                opt,
          ];
        } else {
          props[k] = dataModel.evaluate(
            entry.value,
            basePath: basePath,
            overrides: overrides,
            locale: locale,
          );
        }
      }

      // 单个子节点（Card / Button 等）
      A2uiResolvedNode? child;
      if (raw['child'] is String) {
        final cid = raw['child'] as String;
        child = _resolveNode(
          componentId: cid,
          instanceId: '$instanceId/$cid',
          basePath: basePath,
          overrides: overrides,
          locale: locale,
          visited: visited,
          depth: depth + 1,
        );
      }

      // 静态子节点数组或模板列表展开（Column / Row / List）
      final children = <A2uiResolvedNode>[];
      final rawChildren = raw['children'];
      if (rawChildren is List) {
        for (var i = 0; i < rawChildren.length && i < 96; i++) {
          final item = rawChildren[i];
          if (item is String) {
            final node = _resolveNode(
              componentId: item,
              instanceId: '$instanceId/$item#$i',
              basePath: basePath,
              overrides: overrides,
              locale: locale,
              visited: visited,
              depth: depth + 1,
            );
            if (node != null) children.add(node);
          }
        }
      } else if (rawChildren is Map) {
        final tplPath = rawChildren['path'];
        final tplId = rawChildren['componentId'];
        if (tplPath is String && tplId is String) {
          final listPath = A2uiDataModel.resolvePath(basePath, tplPath);
          final listVal = dataModel.get(listPath);
          if (listVal is List) {
            final count = listVal.length.clamp(0, 64);
            for (var i = 0; i < count; i++) {
              final itemBase = '$listPath/$i';
              final node = _resolveNode(
                componentId: tplId,
                instanceId: '$instanceId/$tplId#$i',
                basePath: itemBase,
                overrides: overrides,
                locale: locale,
                visited: visited,
                depth: depth + 1,
              );
              if (node != null) children.add(node);
            }
          } else if (listVal is Map) {
            var count = 0;
            for (final key in listVal.keys) {
              if (++count > 64) break;
              final itemBase = '$listPath/$key';
              final node = _resolveNode(
                componentId: tplId,
                instanceId: '$instanceId/$tplId#$key',
                basePath: itemBase,
                overrides: overrides,
                locale: locale,
                visited: visited,
                depth: depth + 1,
              );
              if (node != null) children.add(node);
            }
          }
        }
      }

      // Tabs 组件
      final tabs = <A2uiResolvedTab>[];
      if (raw['tabItems'] is List) {
        final rawTabs = raw['tabItems'] as List;
        for (var i = 0; i < rawTabs.length && i < 16; i++) {
          final entry = rawTabs[i];
          if (entry is Map && entry['child'] is String) {
            final titleVal = dataModel.evaluate(
              entry['title'],
              basePath: basePath,
              overrides: overrides,
              locale: locale,
            );
            final tabNode = _resolveNode(
              componentId: entry['child'] as String,
              instanceId: '$instanceId/tab$i',
              basePath: basePath,
              overrides: overrides,
              locale: locale,
              visited: visited,
              depth: depth + 1,
            );
            if (tabNode != null) {
              tabs.add(
                A2uiResolvedTab(
                  title: (titleVal ?? '').toString(),
                  child: tabNode,
                ),
              );
            }
          }
        }
      }

      // Modal 组件
      A2uiResolvedNode? modalTrigger;
      A2uiResolvedNode? modalContent;
      if (type == 'Modal' &&
          raw['trigger'] is String &&
          raw['content'] is String) {
        modalTrigger = _resolveNode(
          componentId: raw['trigger'] as String,
          instanceId: '$instanceId/trigger',
          basePath: basePath,
          overrides: overrides,
          locale: locale,
          visited: visited,
          depth: depth + 1,
        );
        modalContent = _resolveNode(
          componentId: raw['content'] as String,
          instanceId: '$instanceId/content',
          basePath: basePath,
          overrides: overrides,
          locale: locale,
          visited: visited,
          depth: depth + 1,
        );
      }

      // Action（event 或 functionCall.openUrl）
      A2uiResolvedAction? action;
      final rawAction = raw['action'];
      if (rawAction is Map) {
        final event = rawAction['event'];
        if (event is Map && event['name'] is String) {
          final name = (event['name'] as String).trim();
          if (name.isNotEmpty && name.length <= 128) {
            final resolvedCtx = <String, Object?>{};
            final rawCtx = event['context'];
            if (rawCtx is Map) {
              for (final e in rawCtx.entries) {
                resolvedCtx[e.key.toString()] = dataModel.evaluate(
                  e.value,
                  basePath: basePath,
                  overrides: overrides,
                  locale: locale,
                );
              }
            }
            action = A2uiResolvedAction(eventName: name, context: resolvedCtx);
          }
        }
        final fnCall = rawAction['functionCall'] ?? rawAction['@call'];
        if (action == null && fnCall is Map) {
          final fnName = fnCall['@call'] ?? fnCall['call'];
          if (fnName == 'openUrl') {
            final args = fnCall['args'];
            final urlVal = args is Map
                ? dataModel.evaluate(
                    args['url'],
                    basePath: basePath,
                    overrides: overrides,
                    locale: locale,
                  )
                : null;
            final urlStr = urlVal?.toString().trim() ?? '';
            if (urlStr.isNotEmpty) {
              action = A2uiResolvedAction(openUrl: urlStr);
            }
          }
        }
      }

      // 校验规则 checks
      final checks = <A2uiResolvedCheck>[];
      if (raw['checks'] is List) {
        for (final item in raw['checks'] as List) {
          if (item is Map) {
            final cond = dataModel.evaluate(
              item['condition'],
              basePath: basePath,
              overrides: overrides,
              locale: locale,
            );
            final passed = switch (cond) {
              bool b => b,
              {'valid': bool b} => b,
              null => true,
              _ => true,
            };
            final msg = (item['message'] ?? '').toString();
            checks.add(A2uiResolvedCheck(passed: passed, message: msg));
          }
        }
      }

      return A2uiResolvedNode(
        id: instanceId,
        componentId: componentId,
        type: type,
        dataPath: basePath,
        props: props,
        bindings: bindings,
        child: child,
        children: children,
        tabs: tabs,
        modalTrigger: modalTrigger,
        modalContent: modalContent,
        action: action,
        checks: checks,
      );
    } finally {
      visited.remove(cycleKey);
    }
  }
}

/// 精简版 A2UI 协议消息处理器（参照 `a2ui-project/a2ui` 的 `MessageProcessor`）。
class A2uiProtocolProcessor {
  static const basicCatalogV09 =
      'https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json';
  static const basicCatalogV10 =
      'https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json';

  static const supportedCatalogs = {
    '',
    basicCatalogV09,
    basicCatalogV10,
    'https://a2ui.org/specification/v0_9/standard_catalog_definition.json',
    'https://a2ui.org/specification/v1_0/standard_catalog_definition.json',
  };

  static const supportedComponents = {
    'Text',
    'Column',
    'Row',
    'List',
    'Card',
    'Tabs',
    'Modal',
    'Image',
    'Badge',
    'Icon',
    'Divider',
    'Video',
    'AudioPlayer',
    'TextField',
    'CheckBox',
    'Slider',
    'ChoicePicker',
    'DateTimeInput',
    'Button',
  };

  static final _fencedJsonRe = RegExp(
    r'```(?:json|a2ui|jsonl)?\s*\n([\s\S]*?)\n?```',
    caseSensitive: false,
  );

  /// 提取正文中的纯 JSON 内容：自动剥离 Markdown 代码围栏（如 ```json ... ```），支持单块或多块合并。
  static String _unwrapSource(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) return trimmed;
    final matches = _fencedJsonRe.allMatches(trimmed).toList();
    if (matches.length == 1) {
      return (matches.first.group(1) ?? '').trim();
    }
    if (matches.length > 1) {
      return matches
          .map((m) => (m.group(1) ?? '').trim())
          .where((s) => s.isNotEmpty)
          .join('\n');
    }
    final firstBrace = trimmed.indexOf('{');
    final firstBracket = trimmed.indexOf('[');
    final start = switch ((firstBrace >= 0, firstBracket >= 0)) {
      (true, true) => firstBrace < firstBracket ? firstBrace : firstBracket,
      (true, false) => firstBrace,
      (false, true) => firstBracket,
      (false, false) => -1,
    };
    if (start >= 0) {
      final last = trimmed[start] == '{'
          ? trimmed.lastIndexOf('}')
          : trimmed.lastIndexOf(']');
      if (last > start) return trimmed.substring(start, last + 1).trim();
    }
    return trimmed;
  }

  /// 解析 JSON / JSON 数组 / `{messages: [...]}` / JSONL / Markdown JSON 代码块格式的 A2UI 消息流，返回已校验的 Surface 列表。
  static List<A2uiSurfaceModel> process(String source) {
    if (source.isEmpty || source.length > 131072) return const [];
    final normalizedSource = _unwrapSource(source);
    if (normalizedSource.isEmpty) return const [];
    try {
      Object? decoded;
      try {
        decoded = jsonDecode(normalizedSource);
      } on FormatException {
        final lines = const LineSplitter()
            .convert(normalizedSource)
            .where((line) => line.trim().isNotEmpty)
            .take(128);
        decoded = lines.map(jsonDecode).toList();
      }
      final messages = switch (decoded) {
        List<dynamic> rows => rows,
        {'messages': List<dynamic> rows} => rows,
        Map<String, dynamic> row => [row],
        _ => const [],
      };
      if (messages.isEmpty || messages.length > 128) return const [];

      final surfaces = <String, A2uiSurfaceModel>{};
      for (final row in messages) {
        if (row is! Map<String, dynamic>) return const [];
        final rawVersion = row['version'];
        final version = switch (rawVersion) {
          String s when s.trim().isNotEmpty =>
            s.trim().startsWith('v') ? s.trim() : 'v${s.trim()}',
          null => 'v0.8',
          _ => '',
        };
        if (rawVersion != null &&
            version != 'v0.9' &&
            version != 'v0.9.1' &&
            version != 'v1.0' &&
            version != 'v0.8') {
          return const [];
        }
        final keys = row.keys.where((k) => k != 'version').toList();
        if (keys.length != 1) return const [];
        final kind = keys.single;
        final body = row[kind];
        if (body is! Map<String, dynamic>) return const [];
        final surfaceId = body['surfaceId'];
        if (surfaceId is! String ||
            surfaceId.isEmpty ||
            surfaceId.length > 128) {
          return const [];
        }

        switch (kind) {
          case 'createSurface':
          case 'beginRendering':
            final catalogId = (body['catalogId'] as String?) ?? '';
            if (catalogId.isNotEmpty &&
                !supportedCatalogs.contains(catalogId) &&
                !catalogId.contains('a2ui.org/specification/')) {
              return const [];
            }
            if (body['sendDataModel'] == true && version == 'v0.9') {
              return const [];
            }
            if (surfaces.length >= 6 && !surfaces.containsKey(surfaceId)) {
              return const [];
            }
            final rootId = (body['root'] as String?)?.trim().isNotEmpty == true
                ? (body['root'] as String).trim()
                : 'root';
            final surface = surfaces.putIfAbsent(
              surfaceId,
              () => A2uiSurfaceModel(
                id: surfaceId,
                version: version,
                rootId: rootId,
                catalogId: catalogId,
              ),
            );
            surface.rootId = rootId;
            // v1.0 createSurface 允许携带初始 dataModel 与 components（先应用 dataModel 再应用 components）
            if (body.containsKey('dataModel')) {
              surface.dataModel.set('/', body['dataModel']);
            }
            if (body['components'] is List) {
              if (!_applyComponents(surface, body['components'] as List)) {
                return const [];
              }
            }
          case 'updateComponents':
          case 'surfaceUpdate':
            final surface =
                surfaces[surfaceId] ??
                (kind == 'surfaceUpdate'
                    ? surfaces.putIfAbsent(
                        surfaceId,
                        () => A2uiSurfaceModel(id: surfaceId, version: version),
                      )
                    : null);
            if (surface == null) return const [];
            final comps = body['components'];
            if (comps is! List || !_applyComponents(surface, comps)) {
              return const [];
            }
          case 'updateDataModel':
          case 'dataModelUpdate':
            final surface = surfaces[surfaceId];
            if (surface == null) return const [];
            final path = (body['path'] as String?) ?? '/';
            if (kind == 'dataModelUpdate' && body['contents'] is List) {
              for (final entry in body['contents'] as List) {
                if (entry is Map && entry['key'] is String) {
                  final val = entry['valueString'] ??
                      entry['valueNumber'] ??
                      entry['valueBoolean'] ??
                      entry['value'];
                  surface.dataModel.set(
                    A2uiDataModel.resolvePath(path, entry['key'] as String),
                    val,
                  );
                }
              }
            } else {
              final hasValue = body.containsKey('value');
              final ok = surface.dataModel.set(
                path,
                hasValue ? body['value'] : null,
                remove: !hasValue || (version == 'v1.0' && body['value'] == null),
              );
              if (!ok) return const [];
            }
          case 'deleteSurface':
            surfaces.remove(surfaceId);
          default:
            return const [];
        }
      }

      return [
        for (final surface in surfaces.values)
          if (_validateSurface(surface)) surface,
      ];
    } on FormatException {
      return const [];
    }
  }

  static bool _applyComponents(A2uiSurfaceModel surface, List<dynamic> rows) {
    if (rows.length > 128) return false;
    for (final raw in rows) {
      if (raw is! Map<String, dynamic>) return false;
      final id = raw['id'];
      if (id is! String || id.isEmpty || id.length > 128) return false;
      // 兼容 v0.8 嵌套写法: {"id": "t1", "component": {"Text": {"text": ...}}}
      if (raw['component'] is Map) {
        final compMap = raw['component'] as Map;
        if (compMap.length == 1) {
          final typeName = compMap.keys.first.toString();
          final inner = compMap.values.first;
          if (inner is Map) {
            final flat = <String, dynamic>{
              'id': id,
              'component': typeName,
              for (final e in inner.entries) e.key.toString(): e.value,
            };
            surface.components[id] = flat;
            if (surface.components.length > 128) return false;
            continue;
          }
        }
      }
      surface.components[id] = raw;
      if (surface.components.length > 128) return false;
    }
    return true;
  }

  /// 校验根节点存在、无循环引用且不包含未知或危险配置（保留安全边界）。
  static bool _validateSurface(A2uiSurfaceModel surface) {
    if (!surface.components.containsKey(surface.rootId)) return false;
    final visiting = <String>{};
    final visited = <String>{};
    bool check(String id, int depth) {
      if (depth > 32) return false;
      if (visiting.contains(id)) return false;
      if (visited.contains(id)) return true;
      final node = surface.components[id];
      if (node == null) return false;
      final type = node['component'];
      if (type is! String || !supportedComponents.contains(type)) return false;
      if (type == 'TextField' && node['variant'] == 'obscured') return false;
      visiting.add(id);
      try {
        if (node['child'] is String && !check(node['child'] as String, depth + 1)) {
          return false;
        }
        final children = node['children'];
        if (children is List) {
          for (final item in children) {
            if (item is! String || !check(item, depth + 1)) return false;
          }
        } else if (children is Map) {
          final tplId = children['componentId'];
          if (tplId is! String || !check(tplId, depth + 1)) return false;
        }
        if (node['tabItems'] is List) {
          for (final tab in node['tabItems'] as List) {
            if (tab is Map &&
                tab['child'] is String &&
                !check(tab['child'] as String, depth + 1)) {
              return false;
            }
          }
        }
        if (type == 'Modal') {
          final t = node['trigger'];
          final c = node['content'];
          if (t is! String || c is! String) return false;
          if (!check(t, depth + 1) || !check(c, depth + 1)) return false;
        }
      } finally {
        visiting.remove(id);
      }
      visited.add(id);
      return true;
    }

    return check(surface.rootId, 0);
  }
}
