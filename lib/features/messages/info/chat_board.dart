import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/platform.dart';
import '../../../ui/controls/row_interaction.dart';
import '../../../ui/theme/theme.dart';
import '../../home/models.dart';
import '../bubbles/chat_markdown.dart';

/// 看板独立更新，不会刷新消息历史。
class ChatBoard extends ValueNotifier<Map<String, dynamic>?> {
  ChatBoard(this.client, this.peer, int generation) : super(null) {
    _subscription = client.updates.listen((event) {
      if (event['generation'] == generation &&
          (event['@type'] == 'updateChatBoard' ||
              event['reason'] == 'connectionClosed')) {
        _timer?.cancel();
        _timer = Timer(const Duration(milliseconds: 250), refresh);
      }
    });
  }

  final CoreClient client;
  final Peer peer;
  late final StreamSubscription<Map<String, dynamic>> _subscription;
  Timer? _timer;
  bool _closed = false;
  int _revision = 0;

  Future<void> refresh() async {
    if (_closed) return;
    final revision = ++_revision;
    try {
      final result = await client.request('getChatBoard', {
        'chatId': peer.id,
        'chatType': peer.type,
      });
      if (!_closed && revision == _revision) {
        final next = result['board'] as Map<String, dynamic>?;
        if (next?['content'] != value?['content'] ||
            next?['botName'] != value?['botName'] ||
            next?['contentType'] != value?['contentType']) {
          value = next;
        }
      }
    } on ClientError {
      // 刷新失败时保留先前的看板。
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

/// 聊天顶栏和群资料共用同一个阅读入口。
Future<void> openChatBoard(
  BuildContext context,
  Strings strings,
  Map<String, dynamic> board,
) {
  final title = strings('chatBoard');
  final kind = board['contentType'];
  return openChatDocument(
    context,
    strings,
    title,
    kind == 1 || kind == 2 || kind == 3
        ? board['content'] as String
        : strings('chatBoardRichUnsupported'),
    author: board['botName'] as String? ?? '',
    format: switch (kind) {
      2 => ChatDocumentFormat.markdown,
      3 => ChatDocumentFormat.html,
      _ => ChatDocumentFormat.text,
    },
  );
}

/// 按 Telegram 置顶消息条绘制线条和双行文字，不在顶栏排版长文。
class ChatBoardBar extends StatefulWidget {
  const ChatBoardBar({required this.strings, required this.board, super.key});
  static const height = 48.0;
  final Strings strings;
  final Map<String, dynamic> board;

  @override
  State<ChatBoardBar> createState() => _ChatBoardBarState();
}

class _ChatBoardBarState extends State<ChatBoardBar> {
  final _highlight = ValueNotifier(false);
  final _title = TgTextLayout(), _summary = TgTextLayout();

  @override
  void dispose() {
    _highlight.dispose();
    _title.dispose();
    _summary.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    final content = widget.board['content'] as String;
    final kind = widget.board['contentType'];
    final title = s('chatBoard');
    final end = content.indexOf('\n');
    final line = end < 0 ? content : content.substring(0, end);
    final preview = kind == 1 || kind == 2
        ? String.fromCharCodes(line.trim().runes.take(256))
        : s(kind == 3 ? 'chatBoardWebPreview' : 'chatBoardRichUnsupported');
    final env = (
      direction: Directionality.of(context),
      scale: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    return TgRowInteraction(
      label: title,
      value: preview,
      highlight: _highlight,
      onTap: () => openChatBoard(context, s, widget.board),
      child: Stack(
        alignment: AlignmentDirectional.centerEnd,
        children: [
          CustomPaint(
            size: const Size(double.infinity, ChatBoardBar.height),
            painter: _BoardPainter(
              title,
              preview,
              p,
              env,
              _title,
              _summary,
              _highlight,
              tgIsDesktopLayout(context),
            ),
          ),
          PositionedDirectional(
            end: 7,
            child: SizedBox(
              width: 36,
              child: Center(
                child: TgIcon('msg_pinnedlist', color: p.secondaryText),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(
    this.title,
    this.preview,
    this.p,
    this.env,
    this.heading,
    this.summary,
    this.highlight,
    this._desktop,
  ) : super(repaint: highlight);
  final String title, preview;
  final TgPalette p;
  final CellEnvironment env;
  final TgTextLayout heading, summary;
  final ValueNotifier<bool> highlight;
  final bool _desktop;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      _paint..color = _desktop ? p.desktopHeader.surface : p.surface,
    );
    if (highlight.value) {
      canvas.drawRect(rect, _paint..color = p.rowHighlight);
    }
    canvas.save();
    canvas.clipRect(rect);
    final rtl = env.direction == TextDirection.rtl;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rtl ? size.width - 16 : 13, 8, 3, 32),
        const Radius.circular(1.5),
      ),
      _paint..color = p.accentText,
    );
    final textWidth = math.max(0.0, size.width - 67);
    heading.layout(
      title,
      Tg.text(14, color: p.accentText, weight: FontWeight.w700),
      env,
      textWidth,
    );
    summary.layout(
      preview,
      Tg.text(14, color: p.secondaryText),
      env,
      textWidth,
    );
    heading.paint(
      canvas,
      Offset(
        rtl ? size.width - 23 - heading.width : 23,
        16 - heading.height / 2,
      ),
    );
    summary.paint(
      canvas,
      Offset(
        rtl ? size.width - 23 - summary.width : 23,
        34 - summary.height / 2,
      ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BoardPainter old) => _desktop != old._desktop ||
      title != old.title ||
      preview != old.preview ||
      p != old.p ||
      env != old.env;
}
