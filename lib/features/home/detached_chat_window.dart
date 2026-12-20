import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import '../messages/page.dart';
import 'models.dart';

/// 横屏下的独立浮动对话窗口管理器，支持多对话同时打开、自动适配视口并支持拖动与边缘/角落缩放。
class DetachedChatManager extends ChangeNotifier {
  final List<DetachedChatEntry> _entries = [];

  List<DetachedChatEntry> get entries => List.unmodifiable(_entries);

  static double minWidthFor(Size bounds) =>
      math.min(300.0, math.max(220.0, bounds.width * 0.36));

  static double minHeightFor(Size bounds) =>
      math.min(240.0, math.max(180.0, bounds.height * 0.40));

  static Rect fitRect(Rect rect, Size bounds) {
    if (bounds.width <= 0 || bounds.height <= 0) return rect;
    final minW = math.min(minWidthFor(bounds), bounds.width);
    final minH = math.min(minHeightFor(bounds), bounds.height);
    final maxW = math.max(minW, bounds.width - 16);
    final maxH = math.max(minH, bounds.height - 16);
    final w = rect.width.clamp(minW, maxW).toDouble();
    final h = rect.height.clamp(minH, maxH).toDouble();
    final left = rect.left.clamp(0.0, math.max(0.0, bounds.width - w)).toDouble();
    final top = rect.top.clamp(0.0, math.max(0.0, bounds.height - h)).toDouble();
    return Rect.fromLTWH(left, top, w, h);
  }

  void open(Peer peer) {
    final existing = _entries.indexWhere((e) => e.peer.key == peer.key);
    if (existing >= 0) {
      final entry = _entries.removeAt(existing);
      _entries.add(entry);
      notifyListeners();
      return;
    }
    final offset = 28.0 + (_entries.length % 5) * 24.0;
    _entries.add(
      DetachedChatEntry(
        peer: peer,
        rect: Rect.fromLTWH(offset, offset, 480, 540),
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
    final current = fitRect(entry.rect, bounds);
    final left = (current.left + delta.dx)
        .clamp(0.0, math.max(0.0, bounds.width - math.min(current.width, 140)))
        .toDouble();
    final top = (current.top + delta.dy)
        .clamp(0.0, math.max(0.0, bounds.height - 64))
        .toDouble();
    entry.rect = Rect.fromLTWH(left, top, current.width, current.height);
    notifyListeners();
  }

  void resize(
    String key,
    Offset delta,
    Size bounds, {
    bool leftEdge = false,
    bool rightEdge = false,
    bool topEdge = false,
    bool bottomEdge = false,
  }) {
    final entry = _find(key);
    if (entry == null) return;
    final current = fitRect(entry.rect, bounds);
    final minW = math.min(minWidthFor(bounds), bounds.width);
    final minH = math.min(minHeightFor(bounds), bounds.height);
    final useRight = rightEdge || (!leftEdge && !topEdge && !bottomEdge);
    final useBottom = bottomEdge || (!leftEdge && !topEdge && !rightEdge);

    var left = current.left;
    var top = current.top;
    var width = current.width;
    var height = current.height;

    if (useRight) {
      width = (width + delta.dx)
          .clamp(minW, math.max(minW, bounds.width - left))
          .toDouble();
    } else if (leftEdge) {
      final right = current.right;
      left = (left + delta.dx).clamp(0.0, math.max(0.0, right - minW)).toDouble();
      width = (right - left).clamp(minW, bounds.width).toDouble();
    }

    if (useBottom) {
      height = (height + delta.dy)
          .clamp(minH, math.max(minH, bounds.height - top))
          .toDouble();
    } else if (topEdge) {
      final bottom = current.bottom;
      top = (top + delta.dy).clamp(0.0, math.max(0.0, bottom - minH)).toDouble();
      height = (bottom - top).clamp(minH, bounds.height).toDouble();
    }

    entry.rect = Rect.fromLTWH(left, top, width, height);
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

/// 在横屏主界面上方叠放独立浮动聊天窗口，共享同一套实时连接与消息状态。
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
        final safe = MediaQuery.paddingOf(context);
        final bounds = Size(
          math.max(0, constraints.maxWidth - safe.horizontal),
          math.max(0, constraints.maxHeight - safe.vertical),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            child,
            Positioned(
              left: safe.left,
              top: safe.top,
              right: safe.right,
              bottom: safe.bottom,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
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
              ),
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
    final rect = DetachedChatManager.fitRect(entry.rect, bounds);
    return Positioned(
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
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
                          height: 36,
                          child: Row(
                            children: [
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  entry.peer.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tgDesktopText(
                                    12.5,
                                    palette.desktopHeader.title,
                                    semibold: true,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 36,
                                height: 36,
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
                      child: MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        removeBottom: true,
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
                    ),
                  ],
                ),
                Positioned(
                  right: 0,
                  top: 36,
                  bottom: 26,
                  width: 10,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onPanUpdate: (d) => manager.resize(
                        entry.peer.key,
                        d.delta,
                        bounds,
                        rightEdge: true,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 26,
                  bottom: 0,
                  height: 10,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeRow,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onPanUpdate: (d) => manager.resize(
                        entry.peer.key,
                        d.delta,
                        bounds,
                        bottomEdge: true,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 36,
                  bottom: 26,
                  width: 10,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onPanUpdate: (d) => manager.resize(
                        entry.peer.key,
                        d.delta,
                        bounds,
                        leftEdge: true,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  width: 26,
                  height: 26,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeDownRight,
                    child: GestureDetector(
                      key: ValueKey('detached_resize_${entry.peer.key}'),
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) => manager.resize(
                        entry.peer.key,
                        d.delta,
                        bounds,
                        rightEdge: true,
                        bottomEdge: true,
                      ),
                      child: CustomPaint(
                        painter: _ResizeGripPainter(
                          palette.secondaryText.withValues(alpha: 0.55),
                        ),
                      ),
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

class _ResizeGripPainter extends CustomPainter {
  const _ResizeGripPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width - 5, size.height - 13),
      Offset(size.width - 13, size.height - 5),
      paint,
    );
    canvas.drawLine(
      Offset(size.width - 5, size.height - 8),
      Offset(size.width - 8, size.height - 5),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ResizeGripPainter old) => old.color != color;
}
