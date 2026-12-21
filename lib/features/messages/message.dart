import 'dart:convert';

import '../live/live_models.dart';
import 'attachment_kind.dart';
import 'bubbles/chat_html.dart';

/// 收到消息后先提取显示所需的数据，绘制时直接使用。
typedef ChatMessage = ({
  String id,
  int sequence,
  DateTime sentAt,
  int day,
  String time,
  String text,
  String? markdown,
  String? html,
  ChatMedia? media,
  String buttons,
  (String?, String)? a2ui,
  String senderId,
  String senderAvatar,
  String sender,
  String senderTags,
  String quoteId,
  String quoteText,
  Uri? quoteImage,
  bool edited,
  bool outgoing,
  bool recalled,
  bool supported,
  bool pending,
  String? uploadId,
  ChatCallInfo? call,
  ({int itemId, int packId})? sticker,
});

ChatMessage parseChatMessage(
  Map<String, dynamic> data, {
  String? markdownPreview,
  bool local = false,
}) {
  final timestamp = (data['sendTimestampMs'] as num).toInt();
  final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
  String two(int value) => value.toString().padLeft(2, '0');
  final sender = data['sender'] as Map<String, dynamic>?;
  final content = data['content'] as Map<String, dynamic>?;
  final rawText = (content?['text'] as String?) ?? '';
  final postTitle = ((content?['postTitle'] as String?) ?? '').trim();
  final postBody = ((content?['postContent'] as String?) ?? '').trim();
  final postType = ((content?['postContentType'] as String?) ?? '').trim();
  final kind = data['contentType'];
  final isPost = kind == 6;
  final postCombined = postTitle.isNotEmpty && postBody.isNotEmpty
      ? '# $postTitle\n\n$postBody'
      : (postBody.isNotEmpty ? postBody : (postTitle.isNotEmpty ? postTitle : rawText));
  final text = isPost ? postCombined : rawText;
  final postIsMarkdown =
      isPost && (postType == '2' || postTitle.isNotEmpty || looksLikeChatMarkdown(text));
  final markdown = (kind == 3 || postIsMarkdown) ? text : null;
  final html = kind == 8 ? text : null;
  final htmlPreview = html == null
      ? null
      : readChatHtml(html)
          .map((n) => n.textContent.trim())
          .where((s) => s.isNotEmpty)
          .join('\n');
  final mediaKind = switch (kind) {
    2 || 7 => ChatAttachmentKind.image,
    4 => ChatAttachmentKind.file,
    10 => ChatAttachmentKind.video,
    11 => ChatAttachmentKind.audio,
    _ => null,
  };
  final key = switch (mediaKind) {
    ChatAttachmentKind.image => content?['imageUrl'],
    ChatAttachmentKind.file => content?['fileUrl'],
    ChatAttachmentKind.video => content?['videoUrl'] ?? content?['video'],
    ChatAttachmentKind.audio =>
      content?['audioUrl'] ?? content?['audio'] ?? content?['fileUrl'],
    null => null,
  };
  final fallbackImage = content?['image'];
  final pixelWidth = content?['width'];
  final pixelHeight = content?['height'];
  final media = mediaKind == null
      ? null
      : (
          kind: mediaKind,
          seconds: switch (mediaKind) {
            ChatAttachmentKind.audio =>
              ((content?['audioTime'] as num?)?.toInt() ?? 0).clamp(0, 3600),
            ChatAttachmentKind.video =>
              (content?['videoTime'] as num?)?.toInt() ?? 0,
            _ => 0,
          },
          bytes: mediaKind == ChatAttachmentKind.file
              ? (content?['fileSize'] as num?)?.toInt() ?? 0
              : 0,
          uri: local
              ? null
              : mediaKind.resolve(key is String ? key : null) ??
                    (mediaKind == ChatAttachmentKind.image &&
                            fallbackImage is String
                        ? mediaKind.resolve(fallbackImage)
                        : null),
          aspect:
              mediaKind == ChatAttachmentKind.image &&
                  pixelWidth is num &&
                  pixelWidth > 0 &&
                  pixelHeight is num &&
                  pixelHeight > 0
              ? pixelWidth / pixelHeight
              : null,
          name: mediaKind == ChatAttachmentKind.file
              ? (content?['fileName'] as String? ?? '')
              : '',
        );
  final a2ui = !local && kind == 14
      ? (content?['form'] as String?, text)
      : null;
  final call = !local && kind is int
      ? parseChatCallInfo(kind, content, msgId: (data['msgId'] as String?) ?? '')
      : null;
  final stickerItemId = (content?['stickerItemId'] as num?)?.toInt() ?? 0;
  final stickerPackId = (content?['stickerPackId'] as num?)?.toInt() ?? 0;
  final sticker = !local && kind == 7 && (stickerPackId > 0 || stickerItemId > 0)
      ? (itemId: stickerItemId, packId: stickerPackId)
      : null;
  return (
    id: data['msgId'] as String,
    sequence: (data['msgSeq'] as num).toInt(),
    sentAt: date,
    day: date.year * 10000 + date.month * 100 + date.day,
    time: '${two(date.hour)}:${two(date.minute)}',
    text: markdown != null
        ? (markdownPreview ?? '')
        : html != null
        ? (htmlPreview?.isNotEmpty == true ? htmlPreview! : text)
        : text,
    markdown: markdown,
    html: html,
    media: media,
    buttons: local ? '' : (content?['buttons'] as String?) ?? '',
    a2ui: a2ui,
    sender: (sender?['name'] as String?) ?? '',
    senderTags: _tags(sender),
    senderId: (sender?['chatId'] as String?) ?? '',
    senderAvatar: local ? '' : (sender?['avatarUrl'] as String?) ?? '',
    quoteId: (data['quoteMsgId'] as String?) ?? '',
    quoteText: local ? '' : sanitizeQuotePreview((content?['parent'] as String?) ?? ''),
    quoteImage: local ? null : _parseQuoteImage(content),
    edited: ((data['editTimestamp'] as num?) ?? 0) > 0,
    outgoing: data['direction'] == 'right',
    recalled: (data['recallTimestamp'] as num) > 0,
    supported: kind == 1 || isPost || kind == 9 || call != null || markdown != null || html != null || a2ui != null || media != null || text.trim().isNotEmpty,
    pending: false,
    uploadId: null,
    call: call,
    sticker: sticker,
  );
}

String _tags(Map<String, dynamic>? sender) {
  final modern = sender?['tag'] as List? ?? const [];
  final legacy = sender?['tagOld'] as List? ?? const [];
  if (modern.isEmpty && legacy.isEmpty) return '';
  final seen = <String>{};
  final items = <Object>[];
  for (final tag in modern) {
    if (tag case {'text': String text} when text.trim().isNotEmpty) {
      final clean = text.trim();
      if (!seen.add(clean)) continue;
      final rawColor = (tag['color'] as String?)?.trim() ?? '';
      if (rawColor.isNotEmpty) {
        items.add({'text': clean, 'color': rawColor});
      } else {
        items.add(clean);
      }
    }
  }
  if (items.isEmpty) {
    for (final tag in legacy) {
      if (tag is String && tag.trim().isNotEmpty) {
        final clean = tag.trim();
        if (seen.add(clean)) items.add(clean);
      }
    }
  }
  // 只有需要展示或悬浮查看标签时才解析 JSON；相同消息重复刷新时仍可直接比较。
  return items.isEmpty ? '' : jsonEncode(items);
}

List<({String text, String? color})> chatMessageTagItems(ChatMessage message) {
  if (message.senderTags.isEmpty) return const [];
  final raw = jsonDecode(message.senderTags) as List;
  final out = <({String text, String? color})>[];
  for (final entry in raw) {
    if (entry is String && entry.trim().isNotEmpty) {
      out.add((text: entry.trim(), color: null));
    } else if (entry is Map && entry['text'] is String) {
      final text = (entry['text'] as String).trim();
      if (text.isEmpty) continue;
      final color = (entry['color'] as String?)?.trim();
      out.add((text: text, color: color?.isEmpty == true ? null : color));
    }
  }
  return out;
}

List<String> chatMessageTags(ChatMessage message) => [
  for (final item in chatMessageTagItems(message)) item.text,
];

/// 同日、同一发送者的相邻消息可连在一起。Android 最多五分钟，桌面少于十五分钟。
/// 清洗引用消息预览：过滤 HTML 标签、实体与 A2UI 原文 JSON，避免底层源码暴露在引用条中。
String sanitizeQuotePreview(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  var prefix = '';
  var body = trimmed;
  for (final sep in const [': ', '：']) {
    final idx = trimmed.indexOf(sep);
    if (idx > 0 && idx < 40) {
      final candidate = trimmed.substring(idx + sep.length).trim();
      if (candidate.isNotEmpty) {
        prefix = trimmed.substring(0, idx).trim();
        body = candidate;
        break;
      }
    }
  }
  var cleanBody = body;
  if (_looksLikeRawA2uiPayload(cleanBody)) {
    cleanBody = _extractA2uiQuoteSummary(cleanBody) ?? '[卡片消息]';
  } else if (cleanBody.contains('<') && cleanBody.contains('>')) {
    final parsed = readChatHtml(cleanBody)
        .map((n) => n.textContent.trim())
        .where((s) => s.isNotEmpty)
        .join(' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (parsed.isNotEmpty) {
      cleanBody = parsed;
    } else {
      cleanBody = cleanBody
          .replaceAll(RegExp(r'<[^>]+>'), ' ')
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"')
          .replaceAll('&#39;', "'")
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }
  }
  if (cleanBody.isEmpty) cleanBody = '[富文本消息]';
  return prefix.isEmpty ? cleanBody : '$prefix: $cleanBody';
}

bool _looksLikeRawA2uiPayload(String text) {
  final s = text.trimLeft();
  if (!(s.startsWith('{') || s.startsWith('['))) return false;
  return s.contains('"surfaceUpdate"') ||
      s.contains('"beginRendering"') ||
      s.contains('"dataModelUpdate"') ||
      s.contains('"components"') ||
      s.contains('"formJson"') ||
      s.contains('"surfaceId"');
}

String? _extractA2uiQuoteSummary(String raw) {
  final lines = raw.split('\n');
  for (final line in lines) {
    final t = line.trim();
    if (t.isEmpty) continue;
    try {
      final decoded = jsonDecode(t);
      final found = _findReadableTextInJson(decoded);
      if (found != null && found.isNotEmpty) {
        return found.length > 80 ? '${found.substring(0, 80)}…' : found;
      }
    } catch (_) {}
  }
  return null;
}

String? _findReadableTextInJson(Object? node) {
  if (node is Map) {
    for (final key in const ['literalString', 'title', 'label', 'text', 'caption']) {
      final v = node[key];
      if (v is String && v.trim().isNotEmpty && !_looksLikeRawA2uiPayload(v)) {
        return v.trim().replaceAll(RegExp(r'\s+'), ' ');
      }
    }
    for (final v in node.values) {
      final hit = _findReadableTextInJson(v);
      if (hit != null) return hit;
    }
  } else if (node is List) {
    for (final item in node) {
      final hit = _findReadableTextInJson(item);
      if (hit != null) return hit;
    }
  }
  return null;
}

bool joinsMessage(
  ChatMessage a,
  ChatMessage? b, {
  required bool group,
  bool desktop = false,
}) {
  if (b == null ||
      a.outgoing != b.outgoing ||
      !a.supported ||
      !b.supported ||
      a.call != null ||
      b.call != null ||
      a.buttons.isNotEmpty ||
      b.buttons.isNotEmpty ||
      a.recalled ||
      b.recalled) {
    return false;
  }
  if (group &&
      !a.outgoing &&
      (a.senderId.isEmpty || a.senderId != b.senderId)) {
    return false;
  }
  if (a.day != b.day) return false;
  final gap = a.sentAt.difference(b.sentAt).abs();
  return desktop
      ? gap < const Duration(minutes: 15)
      : gap <= const Duration(minutes: 5);
}


bool looksLikeChatMarkdown(String text) {
  if (text.isEmpty) return false;
  return text.contains('**') ||
      text.contains('```') ||
      text.contains('](') ||
      RegExp(r'(^|\n)#{1,6}\s+').hasMatch(text);
}

Uri? _parseQuoteImage(Map<String, dynamic>? content) {
  if (content == null) return null;
  final rawUrl = (content['parentImgUrl'] as String?)?.trim();
  if (rawUrl != null && rawUrl.isNotEmpty) {
    final resolved = ChatAttachmentKind.image.resolve(rawUrl);
    if (resolved != null) return resolved;
  }
  final rawName = (content['parentImgName'] as String?)?.trim();
  if (rawName != null && rawName.isNotEmpty) {
    return ChatAttachmentKind.image.resolve(rawName);
  }
  return null;
}
