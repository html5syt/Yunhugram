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

/// 解析服务端二维数组；不执行未知操作。
List<List<InlineAction>> parseInlineActions(String raw) {
  if (raw.isEmpty || raw.length > 65536) return const [];
  try {
    final rows = jsonDecode(raw);
    if (rows is! List) return const [];
    return [
      for (final row in rows.take(24))
        if (row is List) [for (final item in row.take(8)) ?_action(item)],
    ]..removeWhere((row) => row.isEmpty);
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
