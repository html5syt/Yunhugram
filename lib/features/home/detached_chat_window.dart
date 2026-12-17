import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import '../messages/page.dart';
import 'models.dart';

/// 非 Windows 桌面端或测试环境下的独立浮动对话窗口管理器，支持同时打开多对话并拖动与缩放。
class DetachedChatManager extends ChangeNotifier {
  final List<DetachedChatEntry> _entries = [];

  List<DetachedChatEntry> get entries => List.unmodifiable(_entries);

  void open(Peer peer) {
    final existing = _entries.indexWhere((e) => e.peer.key == peer.key);
    if (existing >= 0) {
      final entry = _entries.removeAt(existing);
      _entries.add(entry);
      notifyListeners();
      return;
    }
    final offset = 48.0 + (_entries.length % 5) * 28.0;
    _entries.add(
      DetachedChatEntry(
        peer: peer,
        rect: Rect.fromLTWH(offset, offset, 520, 620),
      ),
    );
    notifyListeners();
  }

  void focus(String key) {
    final idx = _entries.indexWhere((e) => e.peer.key == key);
    if (idx < 0 || idx == _entries.length - 1) return;
    final entry = _entries.removeAt(idx);
    _entries.add(entry);
    notifyListeners();
  }

  void move(String key, Offset delta, Size bounds) {
    final entry = _find(key);
    if (entry == null) return;
    final left = (entry.rect.left + delta.dx).clamp(
      0.0,
      math.max(0.0, bounds.width - 140),
    ).toDouble();
    final top = (entry.rect.top + delta.dy).clamp(
      0.0,
      math.max(0.0, bounds.height - 80),
    ).toDouble();
    entry.rect = Rect.fromLTWH(left, top, entry.rect.width, entry.rect.height);
    notifyListeners();
  }

  void resize(String key, Offset delta, Size bounds) {
    final entry = _find(key);
    if (entry == null) return;
    final width = (entry.rect.width + delta.dx).clamp(
      360.0,
      math.max(360.0, bounds.width - entry.rect.left),
    ).toDouble();
    final height = (entry.rect.height + delta.dy).clamp(
      400.0,
      math.max(400.0, bounds.height - entry.rect.top),
    ).toDouble();
    entry.rect = Rect.fromLTWH(entry.rect.left, entry.rect.top, width, height);
    notifyListeners();
  }

  void close(String key) {
    _entries.removeWhere((e) => e.peer.key == key);
    notifyListeners();
  }

  DetachedChatEntry? _find(String key) {
    for (final e in _entries) {
      if (e.peer.key == key) return e;
    }
    return null;
  }
}

class DetachedChatEntry {
  DetachedChatEntry({required this.peer, required this.rect});
  final Peer peer;
  Rect rect;
}

/// 在桌面主界面上方叠放独立浮动聊天窗口，共享同一套实时连接与消息状态。
class DesktopDetachedChatLayer extends StatelessWidget {
  const DesktopDetachedChatLayer({
    required this.manager,
    required this.client,
    required this.selfId,
    this.selfName = '',
    this.selfAvatar = '',
    this.onOpenPeer,
    required this.generation,
    required this.strings,
    required this.onSent,
    required this.child,
    super.key,
  });

  final DetachedChatManager manager;
  final CoreClient client;
  final String? selfId;
  final String selfName;
  final String selfAvatar;
  final ValueChanged<Peer>? onOpenPeer;
  final int generation;
  final Strings strings;
  final VoidCallback onSent;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        if (manager.entries.isEmpty) return child;
        final bounds = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            child,
            for (final entry in manager.entries)
              _FloatingChatWindow(
                key: ValueKey('detached_${entry.peer.key}'),
                entry: entry,
                bounds: bounds,
                manager: manager,
                client: client,
                selfId: selfId,
                selfName: selfName,
                selfAvatar: selfAvatar,
                onOpenPeer: onOpenPeer,
                generation: generation,
                strings: strings,
                onSent: onSent,
              ),
          ],
        );
      },
    ),
  );
}

class _FloatingChatWindow extends StatelessWidget {
  const _FloatingChatWindow({
    required this.entry,
    required this.bounds,
    required this.manager,
    required this.client,
    required this.selfId,
    required this.selfName,
    required this.selfAvatar,
    required this.onOpenPeer,
    required this.generation,
    required this.strings,
    required this.onSent,
    super.key,
  });

  final DetachedChatEntry entry;
  final Size bounds;
  final DetachedChatManager manager;
  final CoreClient client;
  final String? selfId;
  final String selfName;
  final String selfAvatar;
  final ValueChanged<Peer>? onOpenPeer;
  final int generation;
  final Strings strings;
  final VoidCallback onSent;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final left = entry.rect.left.clamp(0.0, math.max(0.0, bounds.width - 360)).toDouble();
    final top = entry.rect.top.clamp(0.0, math.max(0.0, bounds.height - 320)).toDouble();
    final width = math.min(entry.rect.width, bounds.width - left);
    final height = math.min(entry.rect.height, bounds.height - top);
    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: Listener(
        onPointerDown: (_) => manager.focus(entry.peer.key),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: palette.divider, width: 1),
            boxShadow: const [
              BoxShadow(
                color: Color(0x55000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              children: [
                Column(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) =>
                          manager.move(entry.peer.key, d.delta, bounds),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.desktopHeader.surface,
                          border: Border(
                            bottom: BorderSide(
                              color: palette.desktopHeader.shadow,
                              width: 1,
                            ),
                          ),
                        ),
                        child: SizedBox(
                          height: 34,
                          child: Row(
                            children: [
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  entry.peer.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tgDesktopText(
                                    12,
                                    palette.desktopHeader.title,
                                    semibold: true,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 34,
                                height: 34,
                                child: TgButton(
                                  label: strings('cancel'),
                                  radius: 0,
                                  padding: EdgeInsets.zero,
                                  onPressed: () =>
                                      manager.close(entry.peer.key),
                                  child: Center(
                                    child: TgIcon(
                                      'miniplayer_close',
                                      size: 16,
                                      color: palette.secondaryText,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: MessagePage(
                        key: ValueKey('detached_page_${entry.peer.key}'),
                        client: client,
                        peer: entry.peer,
                        selfId: selfId,
                        selfName: selfName,
                        selfAvatar: selfAvatar,
                        onOpenPeer: onOpenPeer,
                        generation: generation,
                        strings: strings,
                        onSent: onSent,
                      ),
                    ),
                  ],
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  width: 16,
                  height: 16,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeDownRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) =>
                          manager.resize(entry.peer.key, d.delta, bounds),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
