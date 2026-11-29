import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:markdown/markdown.dart' as md;

const _ignored = {
  'script',
  'style',
  'template',
  'noscript',
  'iframe',
  'object',
  'embed',
  'svg',
  'math',
  'audio',
  'video',
  'canvas',
  'form',
  'input',
  'button',
  'select',
  'textarea',
  'meta',
  'link',
  'head',
};
const _inline = {'a', 'em', 'strong', 'del', 'code', 'br', 'span'};
const _blocks = {
  'p',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'blockquote',
  'ul',
  'ol',
  'li',
  'pre',
  'hr',
};

/// 只读取可显示的文本和链接，不执行网页，也不加载外部资源。
List<md.Node> readChatHtml(String source) {
  const limit = 256 * 1024;
  final fragment = html.parseFragment(
    source.length > limit ? source.substring(0, limit) : source,
  );
  final result = <md.Node>[];
  var paragraph = <md.Node>[];
  for (final node in _readNodes(fragment.nodes, 0, false)) {
    if (node is md.Element && _blocks.contains(node.tag)) {
      if (paragraph.isNotEmpty) result.add(md.Element('p', paragraph));
      paragraph = [];
      result.add(node);
    } else {
      paragraph.add(node);
    }
  }
  if (paragraph.isNotEmpty) result.add(md.Element('p', paragraph));
  return result
      .where(
        (node) =>
            node.textContent.trim().isNotEmpty ||
            (node is md.Element && node.tag == 'hr'),
      )
      .toList(growable: false);
}

Iterable<md.Node> _readNodes(List<dom.Node> nodes, int depth, bool pre) sync* {
  if (depth >= 32) return;
  for (final node in nodes) {
    if (node is dom.Text) {
      yield md.Text(
        pre ? node.data : node.data.replaceAll(RegExp(r'\s+'), ' '),
      );
      continue;
    }
    if (node is! dom.Element || node.attributes.containsKey('hidden')) continue;
    final name = node.localName;
    if (_ignored.contains(name)) continue;
    if (name == 'img') {
      if (node.attributes['alt'] case final alt? when alt.isNotEmpty) {
        yield md.Text(alt);
      }
      continue;
    }
    final tag = switch (name) {
      'b' => 'strong',
      'i' => 'em',
      's' || 'strike' => 'del',
      'div' || 'section' || 'article' || 'tr' => 'p',
      _ => name,
    };
    final children = _readNodes(node.nodes, depth + 1, pre || tag == 'pre');
    if (tag == null || (!_inline.contains(tag) && !_blocks.contains(tag))) {
      yield* children;
      continue;
    }
    final element = md.Element(tag, children.toList(growable: false));
    final url = node.attributes['href'];
    if (tag == 'a' && url != null) {
      element.attributes['href'] = url;
    }
    yield element;
  }
}
