import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/theme/theme.dart';
import '../../../ui/toast.dart';
import '../../home/models.dart';
import '../attachment_kind.dart';
import '../media/page.dart';
import '../media/photo.dart';
import '../message.dart';
import '../video/viewer.dart';

/// 复刻 Telegram 聊天资料页下方的共享媒体分类面板（图片、视频、文件、语音、链接），
/// 优先结合本地记录并分页拉取服务端 `v1/search/chat-search` 分类搜索结果。
class SharedMediaSection extends StatefulWidget {
  const SharedMediaSection({
    required this.messages,
    required this.strings,
    this.client,
    this.peer,
    super.key,
  });

  final List<ChatMessage> messages;
  final Strings strings;
  final CoreClient? client;
  final Peer? peer;

  @override
  State<SharedMediaSection> createState() => _SharedMediaSectionState();
}

class _RemoteTabState {
  final List<ChatMessage> items = [];
  bool initialized = false;
  bool loading = false;
  bool hasMore = false;
  int nextTime = 0;
}

class _SharedMediaSectionState extends State<SharedMediaSection> {
  static final _linkPattern = RegExp(r'https?://[^\s<>()]+');
  static const _tabQueries = <({String word, String type})>[
    (word: '', type: '2'),
    (word: '', type: '10'),
    (word: '', type: '4'),
    (word: '', type: '11'),
    (word: 'http', type: 'all'),
  ];

  int _tab = 0;
  final _tabs = List<_RemoteTabState>.generate(5, (_) => _RemoteTabState());

  @override
  void initState() {
    super.initState();
    unawaited(_ensureLoaded(0));
  }

  @override
  void didUpdateWidget(covariant SharedMediaSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.peer?.key != widget.peer?.key ||
        oldWidget.client != widget.client) {
      for (final state in _tabs) {
        state.items.clear();
        state.initialized = false;
        state.loading = false;
        state.hasMore = false;
        state.nextTime = 0;
      }
      unawaited(_ensureLoaded(_tab));
    }
  }

  Future<void> _ensureLoaded(int tab, {bool loadMore = false}) async {
    final client = widget.client;
    final peer = widget.peer;
    if (client == null || peer == null) return;
    final state = _tabs[tab];
    if (state.loading) return;
    if (!loadMore && state.initialized) return;
    if (loadMore && !state.hasMore) return;

    setState(() => state.loading = true);
    try {
      final query = _tabQueries[tab];
      final res = await client.request('searchChatMessages', {
        'chatId': peer.id,
        'chatType': peer.type,
        'word': query.word,
        'type': query.type,
        'size': 30,
        if (loadMore && state.nextTime > 0) 'time': state.nextTime,
      });
      if (!mounted) return;
      final rawList = (res['list'] as List?) ?? const [];
      final seen = <String>{for (final m in state.items) m.id};
      for (final entry in rawList) {
        if (entry is! Map) continue;
        final parsed = _parseSearchItem(Map<String, dynamic>.from(entry), tab);
        if (parsed != null && seen.add(parsed.id)) {
          state.items.add(parsed);
        }
      }
      state.initialized = true;
      state.hasMore = res['hasMore'] == true;
      state.nextTime = (res['nextTime'] as num?)?.toInt() ?? 0;
    } on ClientError {
      state.initialized = true;
      state.hasMore = false;
    } finally {
      if (mounted) setState(() => state.loading = false);
    }
  }

  ChatMessage? _parseSearchItem(Map<String, dynamic> item, int tab) {
    final msgId = (item['msgId'] as String?)?.trim() ?? '';
    if (msgId.isEmpty) return null;
    final ts = (item['time'] as num?)?.toInt() ?? 0;
    final date = DateTime.fromMillisecondsSinceEpoch(ts > 0 ? ts : 0);
    String two(int value) => value.toString().padLeft(2, '0');
    final sender =
        (item['senderNickname'] as String?) ??
        (item['nickname'] as String?) ??
        '';
    final senderId = (item['senderId'] as String?) ?? '';
    final rawContent = item['content'];
    Map<String, dynamic> contentMap = const {};
    var plainText = '';
    if (rawContent is Map) {
      contentMap = Map<String, dynamic>.from(rawContent);
      plainText = (contentMap['text'] as String?) ?? '';
    } else if (rawContent is String) {
      final trimmed = rawContent.trim();
      if (trimmed.startsWith('{')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Map) {
            contentMap = Map<String, dynamic>.from(decoded);
            plainText = (contentMap['text'] as String?) ?? '';
          } else {
            plainText = trimmed;
          }
        } on FormatException {
          plainText = trimmed;
        }
      } else {
        plainText = trimmed;
      }
    }

    ChatMedia? media;
    if (tab == 0) {
      final rawUrl =
          (contentMap['imageUrl'] as String?) ??
          (contentMap['imageName'] as String?) ??
          '';
      final uri = ChatAttachmentKind.image.resolve(rawUrl);
      if (uri == null) return null;
      media = (
        kind: ChatAttachmentKind.image,
        seconds: 0,
        bytes: 0,
        uri: uri,
        aspect: null,
        name: (contentMap['imageName'] as String?) ?? '',
      );
    } else if (tab == 1) {
      final rawUrl =
          (contentMap['videoUrl'] as String?) ??
          (contentMap['video'] as String?) ??
          '';
      final uri = ChatAttachmentKind.video.resolve(rawUrl);
      if (uri == null) return null;
      media = (
        kind: ChatAttachmentKind.video,
        seconds:
            ((contentMap['videoDuration'] ?? contentMap['videoTime']) as num?)
                ?.toInt() ??
            0,
        bytes: 0,
        uri: uri,
        aspect: null,
        name: (contentMap['videoName'] as String?) ?? '',
      );
    } else if (tab == 2) {
      final rawUrl = (contentMap['fileUrl'] as String?) ?? '';
      final uri = ChatAttachmentKind.file.resolve(rawUrl);
      if (uri == null) return null;
      media = (
        kind: ChatAttachmentKind.file,
        seconds: 0,
        bytes: (contentMap['fileSize'] as num?)?.toInt() ?? 0,
        uri: uri,
        aspect: null,
        name: (contentMap['fileName'] as String?) ?? '',
      );
    } else if (tab == 3) {
      final rawUrl =
          (contentMap['audioUrl'] as String?) ??
          (contentMap['audio'] as String?) ??
          (contentMap['fileUrl'] as String?) ??
          '';
      final uri = ChatAttachmentKind.audio.resolve(rawUrl);
      if (uri == null) return null;
      media = (
        kind: ChatAttachmentKind.audio,
        seconds:
            ((contentMap['audioDuration'] ?? contentMap['audioTime']) as num?)
                ?.toInt() ??
            0,
        bytes: 0,
        uri: uri,
        aspect: null,
        name: (contentMap['audioName'] as String?) ?? '',
      );
    }

    return (
      id: msgId,
      sequence: 0,
      sentAt: date,
      day: date.year * 10000 + date.month * 100 + date.day,
      time: '${two(date.hour)}:${two(date.minute)}',
      text: plainText,
      markdown: null,
      html: null,
      media: media,
      buttons: '',
      a2ui: null,
      senderId: senderId,
      senderAvatar: '',
      sender: sender,
      senderTags: '',
      quoteId: '',
      quoteText: '',
      quoteImage: null,
      edited: false,
      outgoing: false,
      recalled: false,
      supported: true,
      pending: false,
      uploadId: null,
      call: null,
      sticker: null,
    );
  }

  List<ChatMessage> _mergedForTab(int tab) {
    final map = <String, ChatMessage>{};
    for (final m in widget.messages) {
      if (!m.recalled) map[m.id] = m;
    }
    for (final m in _tabs[tab].items) {
      map.putIfAbsent(m.id, () => m);
    }
    final list = map.values.toList()
      ..sort((a, b) => b.sentAt.compareTo(a.sentAt));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final tabs = [
      s('sharedPhotos'),
      s('sharedVideos'),
      s('sharedFiles'),
      s('sharedAudio'),
      s('sharedLinks'),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(color: palette.surface),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 44,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              itemCount: tabs.length,
              itemBuilder: (context, i) {
                final active = _tab == i;
                return TgButton(
                  radius: 8,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  onPressed: () {
                    setState(() => _tab = i);
                    unawaited(_ensureLoaded(i));
                  },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        tabs[i],
                        style: Tg.text(
                          14,
                          color: active
                              ? palette.accentText
                              : palette.secondaryText,
                          weight: active ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 6),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        height: 2.5,
                        width: active ? 24 : 0,
                        decoration: BoxDecoration(
                          color: palette.accentText,
                          borderRadius: BorderRadius.circular(1.5),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          ColoredBox(
            color: palette.divider,
            child: const SizedBox(height: 0.5),
          ),
          _content(context, palette, s),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, TgPalette palette, Strings s) {
    final state = _tabs[_tab];
    final active = _mergedForTab(_tab);
    Widget body;
    if (_tab == 0) {
      final photos = [
        for (final m in active)
          if (m.media?.kind == ChatAttachmentKind.image &&
              m.media?.uri != null)
            m,
      ];
      if (photos.isEmpty) {
        return state.loading ? _loadingView(palette, s) : _empty(palette, s);
      }
      body = GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(2),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
        ),
        itemCount: photos.length,
        itemBuilder: (context, i) {
          final m = photos[i];
          return GestureDetector(
            onTap: () => openChatMedia(
              context,
              s,
              m.media!,
              details: (sender: m.sender, sentAt: m.sentAt),
              gallery: [
                for (final item in photos)
                  (
                    media: item.media!,
                    sender: item.sender,
                    sentAt: item.sentAt,
                  ),
              ],
              initialIndex: i,
            ),
            child: Image(
              image: ResizeImage(
                ChatPhoto(m.media!.uri!),
                width: 240,
                height: 240,
                policy: ResizeImagePolicy.fit,
              ),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  ColoredBox(color: palette.groupedSurface),
            ),
          );
        },
      );
    } else if (_tab == 1) {
      final videos = [
        for (final m in active)
          if (m.media?.kind == ChatAttachmentKind.video &&
              m.media?.uri != null)
            m,
      ];
      if (videos.isEmpty) {
        return state.loading ? _loadingView(palette, s) : _empty(palette, s);
      }
      body = Column(
        children: [
          for (final m in videos)
            TgDetailRow(
              title: m.media!.name.isEmpty
                  ? s('attachmentVideo')
                  : m.media!.name,
              subtitle: '${m.sender}  ${m.time}',
              divider: true,
              onTap: () => openChatVideo(context, s, m.media!),
            ),
        ],
      );
    } else if (_tab == 2 || _tab == 3) {
      final kind = _tab == 2
          ? ChatAttachmentKind.file
          : ChatAttachmentKind.audio;
      final docs = [
        for (final m in active)
          if (m.media?.kind == kind && m.media?.uri != null) m,
      ];
      if (docs.isEmpty) {
        return state.loading ? _loadingView(palette, s) : _empty(palette, s);
      }
      body = Column(
        children: [
          for (final m in docs)
            TgDetailRow(
              title: m.media!.name.isNotEmpty
                  ? m.media!.name
                  : s(kind.label),
              subtitle: kind == ChatAttachmentKind.file && m.media!.bytes > 0
                  ? chatMediaSize(m.media!.bytes)
                  : '${m.sender}  ${m.time}',
              divider: true,
              onTap: () => openChatMedia(
                context,
                s,
                m.media!,
                details: (sender: m.sender, sentAt: m.sentAt),
              ),
            ),
        ],
      );
    } else {
      final links = <(String, ChatMessage)>[];
      final seenLinks = <String>{};
      for (final m in active) {
        final raw = m.markdown ?? m.text;
        for (final match in _linkPattern.allMatches(raw)) {
          final url = match.group(0)!;
          if (seenLinks.add('${m.id}|$url')) {
            links.add((url, m));
          }
        }
      }
      if (links.isEmpty) {
        return state.loading ? _loadingView(palette, s) : _empty(palette, s);
      }
      body = Column(
        children: [
          for (final (url, m) in links)
            TgDetailRow(
              title: url,
              subtitle: '${m.sender}  ${m.time}',
              divider: true,
              onTap: () async {
                final uri = Uri.tryParse(url);
                if (uri == null) return;
                if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
                    context.mounted) {
                  showTgToast(context, s('openChatLinkFailed'), error: true);
                }
              },
            ),
        ],
      );
    }
    if (!state.hasMore && !state.loading) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        body,
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: state.loading
                ? Text(
                    s('loading'),
                    style: Tg.text(13, color: palette.secondaryText),
                  )
                : TgTextButton(
                    s('older'),
                    onPressed: () => unawaited(
                      _ensureLoaded(_tab, loadMore: true),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _loadingView(TgPalette palette, Strings s) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Center(
      child: Text(
        s('loading'),
        style: Tg.text(14, color: palette.secondaryText),
      ),
    ),
  );

  Widget _empty(TgPalette palette, Strings s) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Center(
      child: Text(
        s('sharedEmpty'),
        style: Tg.text(14, color: palette.secondaryText),
      ),
    ),
  );
}
