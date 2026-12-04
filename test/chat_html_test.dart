import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:yunhugram/features/messages/bubbles/chat_html.dart';

void main() {
  test('reads board text and links without active or remote content', () {
    final nodes = readChatHtml('''
      <h2>Board</h2><p><b>Update</b> <a href="https://example.org">link</a>
      <script>ignored()</script><iframe src="https://example.org"></iframe>
      <img src="https://example.org/image" onerror="ignored()"></p>
    ''').cast<md.Element>();
    expect(nodes.map((node) => node.tag), ['h2', 'p']);
    expect(nodes.last.textContent.trim(), 'Update link');
    final formatted = nodes.last.children!.whereType<md.Element>();
    expect(formatted.map((node) => node.tag), ['strong', 'a']);
    expect(formatted.last.attributes, {'href': 'https://example.org'});
  });
}
