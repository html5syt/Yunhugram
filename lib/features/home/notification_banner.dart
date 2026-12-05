import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../ui/avatar.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import 'controller.dart';
import 'models.dart';

/// 统一桌面端与移动端的应用内新消息通知横幅：严格遵循免打扰状态，忽略当前已打开会话。
class HomeNotificationOverlay extends StatefulWidget {
  const HomeNotificationOverlay({
    required this.home,
    required this.selectedKey,
    required this.onOpen,
    required this.child,
    super.key,
  });

  final HomeController home;
  final String? selectedKey;
  final ValueChanged<Peer> onOpen;
  final Widget child;

  @override
  State<HomeNotificationOverlay> createState() =>
      _HomeNotificationOverlayState();
}

class _HomeNotificationOverlayState extends State<HomeNotificationOverlay> {
  final _seen = <String, ({int unread, int ts})>{};
  bool _initialized = false;
  Conversation? _active;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    widget.home.conversations.addListener(_onConversationsChanged);
    _snapshot(widget.home.conversations.value);
  }

  @override
  void didUpdateWidget(HomeNotificationOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.home != widget.home) {
      oldWidget.home.conversations.removeListener(_onConversationsChanged);
      widget.home.conversations.addListener(_onConversationsChanged);
      _seen.clear();
      _initialized = false;
      _snapshot(widget.home.conversations.value);
    }
    if (widget.selectedKey != null &&
        _active?.peer.key == widget.selectedKey) {
      _dismiss();
    }
  }

  void _snapshot(List<Conversation> list) {
    if (list.isEmpty) return;
    for (final c in list) {
      _seen[c.peer.key] = (
        unread: c.unread,
        ts: c.sentAt.millisecondsSinceEpoch,
      );
    }
    _initialized = true;
  }

  void _onConversationsChanged() {
    final list = widget.home.conversations.value;
    if (!_initialized) {
      _snapshot(list);
      return;
    }
    Conversation? latest;
    for (final c in list) {
      final key = c.peer.key;
      final ts = c.sentAt.millisecondsSinceEpoch;
      final prev = _seen[key];
      _seen[key] = (unread: c.unread, ts: ts);
      if (c.muted || key == widget.selectedKey || c.unread <= 0) continue;
      final grew =
          prev != null && (c.unread > prev.unread || ts > prev.ts);
      if (grew &&
          (latest == null ||
              ts > latest.sentAt.millisecondsSinceEpoch)) {
        latest = c;
      }
    }
    if (latest != null && mounted) {
      _hideTimer?.cancel();
      setState(() => _active = latest);
      _hideTimer = Timer(const Duration(milliseconds: 3600), _dismiss);
    }
  }

  void _dismiss() {
    _hideTimer?.cancel();
    if (_active != null && mounted) setState(() => _active = null);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    widget.home.conversations.removeListener(_onConversationsChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    final desktop = tgIsDesktopLayout(context);
    final palette = TgTheme.of(context);
    final topPad = MediaQuery.paddingOf(context).top;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (active != null)
          Positioned(
            top: desktop ? null : topPad + 8,
            bottom: desktop ? 18 : null,
            left: desktop ? null : 12,
            right: desktop ? 18 : 12,
            width: desktop ? 310 : null,
            child: GestureDetector(
              onTap: () {
                final peer = active.peer;
                _dismiss();
                widget.onOpen(peer);
              },
              onVerticalDragEnd: (_) => _dismiss(),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.divider, width: 0.5),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x38000000),
                      blurRadius: 14,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      TgAvatar(
                        id: active.peer.key,
                        name: active.peer.title,
                        url: active.peer.avatar,
                        size: 40,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              active.peer.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tg.text(
                                14,
                                color: palette.primaryText,
                                weight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              active.preview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tg.text(13, color: palette.secondaryText),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
