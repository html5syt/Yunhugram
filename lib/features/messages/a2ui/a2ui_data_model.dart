import 'package:intl/intl.dart';

/// 参照 `a2ui-project/a2ui` (`dart/a2ui_core`) 的数据模型与作用域求值器：
/// - 支持 JSON Pointer (RFC 6901) 绝对路径与列表模板相对路径读写；
/// - 兼容 v0.8 (`literalString`/`path`)、v0.9 (`path`/`call`) 与 v1.0 (`@path`/`@call`) 动态绑定；
/// - 仅纳入渲染器必需的标准基础目录函数（格式化、校验与逻辑运算）。
class A2uiDataModel {
  A2uiDataModel([Object? initial]) : _root = _deepCopy(initial);

  static const int maxAutoVivifyIndex = 256;
  Object? _root;

  Object? get root => _root;

  static Object? _deepCopy(Object? value) {
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          entry.key.toString(): _deepCopy(entry.value),
      };
    }
    if (value is List) {
      return [for (final item in value) _deepCopy(item)];
    }
    return value;
  }

  /// 将 JSON Pointer 拆分为转义还原后的路径段；非法路径返回 null。
  static List<String>? parsePointer(String path) {
    if (path.isEmpty || path == '/') return const [];
    if (!path.startsWith('/') || path.length > 320) return null;
    final parts = path.substring(1).split('/');
    if (parts.length > 20) return null;
    return [
      for (final seg in parts)
        seg.replaceAll('~1', '/').replaceAll('~0', '~'),
    ];
  }

  /// 将基准作用域路径与相对/绝对路径合并为规范化绝对 JSON Pointer。
  static String resolvePath(String basePath, String path) {
    if (path.isEmpty) return basePath.isEmpty ? '/' : basePath;
    if (path.startsWith('/')) return path;
    final cleanBase = (basePath.isEmpty || basePath == '/')
        ? ''
        : (basePath.endsWith('/')
              ? basePath.substring(0, basePath.length - 1)
              : basePath);
    return '$cleanBase/$path';
  }

  Object? get(String path) {
    final parts = parsePointer(path);
    if (parts == null) return null;
    Object? current = _root;
    for (final seg in parts) {
      if (current is Map) {
        if (!current.containsKey(seg)) return null;
        current = current[seg];
      } else if (current is List) {
        final idx = int.tryParse(seg);
        if (idx == null || idx < 0 || idx >= current.length) return null;
        current = current[idx];
      } else {
        return null;
      }
    }
    return current;
  }

  bool set(String path, Object? value, {bool remove = false}) {
    final parts = parsePointer(path);
    if (parts == null) return false;
    if (parts.isEmpty) {
      _root = remove ? null : _deepCopy(value);
      return true;
    }
    _root ??= <String, Object?>{};
    Object? current = _root;
    for (var i = 0; i < parts.length - 1; i++) {
      final key = parts[i];
      final nextIsIndex = int.tryParse(parts[i + 1]) != null;
      if (current is Map<String, Object?>) {
        current = current.putIfAbsent(
          key,
          () => nextIsIndex ? <Object?>[] : <String, Object?>{},
        );
      } else if (current is List<Object?>) {
        final idx = int.tryParse(key);
        if (idx == null || idx < 0 || idx > maxAutoVivifyIndex) return false;
        while (current.length <= idx) {
          current.add(null);
        }
        current[idx] ??= nextIsIndex ? <Object?>[] : <String, Object?>{};
        current = current[idx];
      } else {
        return false;
      }
    }
    final last = parts.last;
    if (current is Map<String, Object?>) {
      if (remove) {
        current.remove(last);
      } else {
        current[last] = _deepCopy(value);
      }
      return true;
    }
    if (current is List<Object?>) {
      final idx = int.tryParse(last);
      if (idx == null || idx < 0 || idx > maxAutoVivifyIndex) return false;
      if (remove) {
        if (idx < current.length) current[idx] = null;
        return true;
      }
      while (current.length <= idx) {
        current.add(null);
      }
      current[idx] = _deepCopy(value);
      return true;
    }
    return false;
  }

  /// 提取动态绑定路径（兼容 v0.9 `{"path": "..."}` 与 v1.0 `{"@path": "..."}`）。
  static String? bindingPath(Object? value, {String basePath = '/'}) {
    if (value is! Map) return null;
    if (value.length == 1) {
      final raw = value['@path'] ?? value['path'];
      if (raw is String && raw.isNotEmpty) {
        final resolved = resolvePath(basePath, raw);
        if (parsePointer(resolved) != null) return resolved;
      }
    }
    return null;
  }

  /// 按作用域求值任意动态属性（字面量、路径绑定、v0.8 字面量包装或标准目录函数调用）。
  Object? evaluate(
    Object? value, {
    String basePath = '/',
    Map<String, Object?> overrides = const {},
    String locale = 'zh',
    int depth = 0,
  }) {
    if (depth > 16 || value == null) return value;
    if (value is Map) {
      // v0.8 兼容字面量包装
      if (value.length == 1) {
        if (value.containsKey('literalString')) return value['literalString'];
        if (value.containsKey('literalNumber')) return value['literalNumber'];
        if (value.containsKey('literalBoolean')) return value['literalBoolean'];
      }
      // 路径绑定 (v0.9 path / v1.0 @path)
      final bound = bindingPath(value, basePath: basePath);
      if (bound != null) {
        if (overrides.containsKey(bound)) return overrides[bound];
        return get(bound);
      }
      // 函数调用 (v0.9 call / v1.0 @call)
      final fnName = value['@call'] ?? value['call'];
      if (fnName is String && fnName.isNotEmpty) {
        final rawArgs = value['args'];
        final resolvedArgs = <String, Object?>{};
        if (rawArgs is Map) {
          for (final entry in rawArgs.entries) {
            resolvedArgs[entry.key.toString()] = evaluate(
              entry.value,
              basePath: basePath,
              overrides: overrides,
              locale: locale,
              depth: depth + 1,
            );
          }
        }
        return _evalStandardFunction(
          fnName,
          resolvedArgs,
          basePath: basePath,
          overrides: overrides,
          locale: locale,
          depth: depth + 1,
        );
      }
    }
    return value;
  }

  Object? _evalStandardFunction(
    String name,
    Map<String, Object?> args, {
    required String basePath,
    required Map<String, Object?> overrides,
    required String locale,
    required int depth,
  }) {
    final val = args['value'];
    switch (name) {
      case 'formatString':
        final template = (args['value'] ?? args['template'] ?? '').toString();
        return template.replaceAllMapped(
          RegExp(r'\$\{([^}]+)\}'),
          (m) {
            final expr = (m.group(1) ?? '').trim();
            if (expr.isEmpty) return '';
            final targetPath = resolvePath(basePath, expr);
            final resolved = overrides.containsKey(targetPath)
                ? overrides[targetPath]
                : get(targetPath);
            return resolved == null ? '' : resolved.toString();
          },
        );
      case 'formatNumber':
        final n = val is num ? val : num.tryParse('${val ?? ''}');
        if (n == null) return '${val ?? ''}';
        final decimals = (args['decimals'] as num?)?.toInt();
        final grouping = args['grouping'] != false;
        final fmt = grouping
            ? NumberFormat.decimalPattern(locale)
            : NumberFormat('0.${'0' * (decimals ?? 0)}', locale);
        if (decimals != null && decimals >= 0) {
          fmt.minimumFractionDigits = decimals;
          fmt.maximumFractionDigits = decimals;
        }
        return fmt.format(n);
      case 'formatCurrency':
        final n = val is num ? val : num.tryParse('${val ?? ''}');
        if (n == null) return '${val ?? ''}';
        final currency = (args['currency'] as String?)?.trim() ?? 'CNY';
        final decimals = (args['decimals'] as num?)?.toInt() ?? 2;
        return NumberFormat.simpleCurrency(
          locale: locale,
          name: currency,
          decimalDigits: decimals,
        ).format(n);
      case 'formatDate':
        final dt = val is DateTime
            ? val
            : DateTime.tryParse('${val ?? ''}');
        if (dt == null) return '${val ?? ''}';
        final pattern = (args['format'] as String?)?.trim();
        return DateFormat(
          pattern != null && pattern.isNotEmpty ? pattern : 'yyyy-MM-dd HH:mm',
          locale,
        ).format(dt.toLocal());
      case 'pluralize':
        final n = val is num ? val : num.tryParse('${val ?? ''}') ?? 0;
        if (n == 0 && args['zero'] != null) return args['zero'].toString();
        if (n == 1 && args['one'] != null) return args['one'].toString();
        if (n == 2 && args['two'] != null) return args['two'].toString();
        return (args['other'] ?? '').toString();
      case 'required':
        if (val == null) return false;
        if (val is String) return val.trim().isNotEmpty;
        if (val is List) return val.isNotEmpty;
        if (val is bool) return val;
        return true;
      case 'regex':
        final pat = args['pattern']?.toString();
        if (pat == null || pat.isEmpty) return true;
        try {
          return RegExp(pat).hasMatch('${val ?? ''}');
        } catch (_) {
          return false;
        }
      case 'length':
        final len = val is String
            ? val.length
            : (val is List ? val.length : 0);
        final min = (args['min'] as num?)?.toInt();
        final max = (args['max'] as num?)?.toInt();
        if (min != null && len < min) return false;
        if (max != null && len > max) return false;
        return true;
      case 'numeric':
        final n = val is num ? val : num.tryParse('${val ?? ''}');
        if (n == null) return false;
        final min = args['min'] as num?;
        final max = args['max'] as num?;
        if (min != null && n < min) return false;
        if (max != null && n > max) return false;
        return true;
      case 'email':
        final s = '${val ?? ''}'.trim();
        return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s);
      case 'and':
        final list = args['values'] as List? ?? const [];
        return list.every(_isTruthy);
      case 'or':
        final list = args['values'] as List? ?? const [];
        return list.any(_isTruthy);
      case 'not':
        return !_isTruthy(val);
      default:
        return null;
    }
  }

  static bool _isTruthy(Object? v) {
    if (v == null || v == false) return false;
    if (v is num) return v != 0 && !v.isNaN;
    if (v is String) return v.isNotEmpty;
    if (v is List) return v.isNotEmpty;
    if (v is Map) {
      if (v.containsKey('valid') && v['valid'] is bool) {
        return v['valid'] as bool;
      }
      return v.isNotEmpty;
    }
    return true;
  }
}
