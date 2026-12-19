import 'a2ui_data_model.dart';
import 'a2ui_resolver.dart';

/// 机器人卡片文档入口，由精简版 A2UI 协议解析器与数据绑定求值器提供支持。
/// 仅使用本地组件目录与内置求值规则，不下载远端目录或执行外部代码。
class A2uiDocument {
  A2uiDocument._(this.surface);

  final A2uiSurfaceModel surface;

  String get id => surface.id;
  Map<String, Map<String, dynamic>> get components => surface.components;

  static const catalog = A2uiProtocolProcessor.basicCatalogV09;

  /// 解析 JSON 数组、带 messages 字段的对象或逐行 JSON 格式的 A2UI 消息流。
  static List<A2uiDocument> read(String source) => A2uiProtocolProcessor.process(
    source,
  ).map(A2uiDocument._).toList(growable: false);

  /// 读取属性中的路径绑定，忽略指向根路径的无效绑定。
  static String? binding(Object? value) {
    final path = A2uiDataModel.bindingPath(value);
    if (path == null || path == '/') return null;
    return path;
  }

  /// 求值单个动态属性，可传入临时覆盖值用于表单提交前预览。
  Object? resolve(Object? value, [Map<String, Object?> edits = const {}]) =>
      surface.dataModel.evaluate(value, overrides: edits);

  /// 生成完整的 JSON 组件树，供 Telegram 自绘视图层直接绘制。
  A2uiResolvedNode? resolveTree({
    Map<String, Object?> overrides = const {},
    String locale = 'zh',
  }) => surface.resolveTree(overrides: overrides, locale: locale);

  /// 读取组件上的事件提交定义，兼容旧版表单测试与上下文校验。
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
