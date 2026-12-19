import 'dart:convert';

/// 云湖开放 SDK：跳转 1、复制 2、点击上报 3。
enum InlineActionKind { link, copy, report, markdown, html, card, media }

typedef InlineAction = ({String label, InlineActionKind kind, String value});

Uri? chatLink(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri
      : null;
}

/// 解析服务端按钮列表，兼容单层对象 `[{...}]`、二维数组 `[[{...}]]` 及两者混合结构；自动跳过无效项。
List<List<InlineAction>> parseInlineActions(String raw) {
  if (raw.isEmpty || raw.length > 65536) return const [];
  try {
    final rows = jsonDecode(raw);
    if (rows is! List) return const [];
    final result = <List<InlineAction>>[];
    for (final row in rows.take(24)) {
      if (row is List) {
        final items = [for (final item in row.take(8)) ?_action(item)];
        if (items.isNotEmpty) result.add(items);
      } else if (row is Map) {
        final single = _action(row);
        if (single != null) result.add([single]);
      }
    }
    return result;
  } on FormatException {
    return const [];
  }
}

InlineAction? _action(Object? item) => switch (item) {
  {'text': String label, 'actionType': 1, 'url': String url}
      when label.trim().isNotEmpty && chatLink(url) != null =>
    (label: label, kind: InlineActionKind.link, value: url),
  {'text': String label, 'actionType': int type, 'value': String value}
      when label.trim().isNotEmpty && (type == 2 || type == 3) =>
    (
      label: label,
      kind: type == 2 ? InlineActionKind.copy : InlineActionKind.report,
      value: value,
    ),
  _ => null,
};
