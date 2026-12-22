import 'dart:convert';

/// 元信息只描述云湖指令；显示用斜杠不参与编号解析。
class ChatBotCommand {
  ChatBotCommand.fromJson(Map<String, dynamic> json)
    : id = (json['id'] as num?)?.toInt() ?? 0,
      kind = (json['kind'] as num?)?.toInt() ?? 1,
      name = (json['name'] as String?) ?? '',
      description = (json['description'] as String?) ?? '',
      botName = (json['botName'] as String?) ?? '',
      hint = (json['hint'] as String?) ?? '',
      defaultText = (json['defaultText'] as String?) ?? '',
      form = (json['form'] as String?) ?? '';

  final int id, kind;
  final String name, description, botName, hint, defaultText, form;
  String get label => name.startsWith('/') ? name : '/$name';
  String get subtitle =>
      [description, botName].where((s) => s.isNotEmpty).join('  ');
}

/// 云湖旧式表单为各字段提交结构化值，不执行服务端提供的代码。
class BotFormField {
  BotFormField._(this.id, this.type, this.label, this.options, this.initial);

  final String id, type, label;
  final List<String> options;
  final Object initial;
  bool get isText => type == 'input' || type == 'textarea';

  static List<BotFormField> parse(String source) {
    if (source.length > 65536) throw const FormatException();
    final raw = jsonDecode(source);
    if (raw is! List || raw.isEmpty || raw.length > 32) {
      throw const FormatException();
    }
    final ids = <String>{};
    return raw
        .map((item) {
          if (item is! Map ||
              item['id'] is! String ||
              item['type'] is! String ||
              item['propsValue'] is! Map) {
            throw const FormatException();
          }
          final id = item['id'] as String;
          if (id.isEmpty || !ids.add(id)) throw const FormatException();
          final type = item['type'] as String;
          final props = item['propsValue'] as Map;
          String prop(String key) => props[key]?.toString() ?? '';
          final options = switch (type) {
            'radio' || 'select' => prop('options').split('#'),
            _ => const <String>[],
          };
          final initial = switch (type) {
            'switch' => ['1', 'true'].contains(prop('defaultValue')),
            'radio' || 'select' when options.any((o) => o.isNotEmpty) => 0,
            'input' || 'textarea' => prop('defaultValue'),
            _ => throw const FormatException(),
          };
          final label = prop('label');
          return BotFormField._(id, type, label, options, initial);
        })
        .toList(growable: false);
  }

  Map<String, Object> payload(Object value) => {
    'id': id,
    'type': type,
    'label': label,
    if (value is int) ...{
      'selectIndex': value,
      'selectValue': options[value],
    } else
      'value': value,
  };
}
