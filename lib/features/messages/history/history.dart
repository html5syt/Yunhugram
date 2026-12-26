import 'dart:async';
import 'dart:math' as math;
import '../bubbles/render_bubble.dart' show RenderMessageBubble;
import 'package:flutter/foundation.dart' show ValueListenable, defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import '../../../l10n/calendar.dart';
import '../../../l10n/desktop_calendar.dart';
import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/button.dart';
import '../../../ui/glass/glass_sampling.dart';
import '../../../ui/load_state.dart';
import '../../../ui/service_label.dart';
import '../../../ui/motion.dart';
import '../../../ui/theme/theme.dart';
import '../../live/call_message_bubble.dart';
import '../../live/live_models.dart';
import '../bubbles/bubble.dart';
import '../bubbles/inline_rich_bubble.dart';
import '../bubbles/bubble_tooltip.dart';
import '../edit_history_sheet.dart';
import '../attachment_kind.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kPrimaryMouseButton;
import 'package:flutter/services.dart' show HardwareKeyboard;
import '../a2ui/page.dart';
import '../../../core/deep_link.dart';
import '../bubbles/bubble_markdown.dart';
import '../bubbles/chat_markdown.dart';
import '../media/file_downloads.dart';
import '../media/page.dart';
import '../../../ui/theme/preferences.dart';
import 'recall_particles.dart';
import '../video/viewer.dart';
import '../voice/voice_playback.dart';
import '../../../ui/toast.dart';
import '../controller.dart';
import '../../home/read_position_store.dart';
import '../bubbles/desktop_bubble_tail.dart';
import '../info/group_roles.dart';
import 'history_date_visibility.dart';
import 'history_sliver.dart';
import 'history_top_layer.dart';
import '../emoji/sticker_pack_sheet.dart';
import '../message.dart';
import '../message_actions.dart';
import '../message_menu.dart';
import 'page_down_button.dart';

import 'history_rows.dart';
import '../wallpaper/wallpaper.dart';
import '../wallpaper/wallpaper_gradient.dart';

part 'history_item.dart';

/// 消息和加载提示变化时才更新列表。输入文字和发送进度不会更新列表。
class MessageHistory extends StatefulWidget {
  const MessageHistory({
    required this.model,
    required this.strings,
    required this.group,
    this.input,
    this.topObstruction = 0,
    this.desktop = false,
    this.selfId = '',
    this.selfName = '',
    this.selfAvatar = '',
    this.onTapAvatar,
    this.jumpToMessageIndex,
    this.highlightedMessage,
    this.selectedIds = const {},
    this.onToggleSelect,
    this.onSelectRange,
    this.onMarqueeSelect,
    this.onQuoteJump,
    this.onReply,
    this.onEdit,
    this.onJoinCall,
    this.initialUnreadCount = 0,
    this.onReachedBottom,
    super.key,
  });
  final MessageController model;
  final Strings strings;
  final bool group;
  final Widget? input;
  final double topObstruction;
  final bool desktop;
  final String selfId;
  final String selfName;
  final String selfAvatar;
  final ValueChanged<ChatMessage>? onTapAvatar;
  final ValueListenable<({int index, int pulse})?>? jumpToMessageIndex;
  final ValueListenable<({String id, int pulse})?>? highlightedMessage;
  final Set<String> selectedIds;
  final ValueChanged<ChatMessage>? onToggleSelect;
  final ValueChanged<ChatMessage>? onSelectRange;
  final void Function(Set<String> ids, {bool additive})? onMarqueeSelect;
  final ValueChanged<ChatMessage>? onQuoteJump;
  final ValueChanged<ChatMessage>? onReply;
  final ValueChanged<ChatMessage>? onEdit;
  final ValueChanged<ChatCallInfo>? onJoinCall;
  final int initialUnreadCount;
  final VoidCallback? onReachedBottom;

  @override
  State<MessageHistory> createState() => MessageHistoryState();
}

class _RecallCollapseGap {
  _RecallCollapseGap({
    required TickerProvider vsync,
    required this._initialHeight,
    required VoidCallback onDone,
  }) :        controller = AnimationController(
         vsync: vsync,
         duration: const Duration(milliseconds: 380),
       ) {
    animation = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: controller,
        curve: const Interval(0.15, 1.0, curve: Curves.easeOutCubic),
      ),
    );
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) onDone();
    });
    controller.forward();
  }

  final AnimationController controller;
  late final Animation<double> animation;
  double _initialHeight;

  double get height => (_initialHeight * animation.value).clamp(0.0, 2000.0);

  void absorb(double extraHeight) {
    _initialHeight = height + extraHeight;
    controller.forward(from: 0.0);
  }

  void dispose() => controller.dispose();
}

class MessageHistoryState extends State<MessageHistory>
    with TickerProviderStateMixin {
  final _knownMessageIds = <String>{};
  final _freshMessageIds = <String>{};
  bool _historyPrimed = false;
  DesktopShortCalendar? _calendar;
  DesktopBubbleTail? _tail;
  final _scroll = ScrollController();
  final _hoverTooltip = BubbleHoverTooltipController();
  final _showPageDown = ValueNotifier(false);
  final _pendingUnread = ValueNotifier(0);
  int? _lastTopSeq;

  bool _warmedOlder = false;
  bool _restoredInitialPosition = false;
  bool _restoringScroll = false;
  bool _notifiedReachedBottom = false;
  int _unreadAutoLoadPages = 0;
  String? _unreadBannerMsgId;
  ChatReadPosition? _savedReadPosition;
  final _stackKey = GlobalKey();
  final _itemKeys = <String, GlobalKey>{};
  final _itemBounds = <String, Rect>{};
  final _particles = RecallParticleController();
  List<String> _lastRenderedIds = const [];
  final _topCollapseGaps = <String, _RecallCollapseGap>{};
  _RecallCollapseGap? _bottomCollapseGap;
  String? _rangeLineTargetId;
  Offset? _marqueeOrigin;
  Offset? _marqueeCurrent;
  bool _marqueeActive = false;
  bool _marqueeAdditive = false;
  bool _marqueeDeselecting = false;
  bool _marqueeSuppressTap = false;
  Set<String> _marqueeBase = const {};
  int? _marqueePointer;

  GlobalKey _keyForMessage(String id) =>
      _itemKeys.putIfAbsent(id, () => GlobalKey());

  void _captureItemBounds() {
    final stackBox =
        _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.attached) return;
    final activeIds = <String>{};
    for (final entry in _itemKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro is RenderBox && ro.attached && ro.hasSize) {
        final topLeft = ro.localToGlobal(Offset.zero, ancestor: stackBox);
        _itemBounds[entry.key] = topLeft & ro.size;
        activeIds.add(entry.key);
      }
    }
    if (_itemKeys.length > 160) {
      _itemKeys.removeWhere((k, _) => !activeIds.contains(k));
    }
  }

  RenderMessageBubble? _findRenderBubble(RenderObject? root) {
    if (root is RenderMessageBubble) return root;
    RenderMessageBubble? found;
    root?.visitChildren((child) {
      found ??= _findRenderBubble(child);
    });
    return found;
  }

  void _clearCollapseGaps() {
    for (final gap in _topCollapseGaps.values) {
      gap.dispose();
    }
    _topCollapseGaps.clear();
    _bottomCollapseGap?.dispose();
    _bottomCollapseGap = null;
  }

  void _scheduleCollapseGaps(List<String> recalledIds, Map<String, double> heights) {
    if (_lastRenderedIds.isEmpty || heights.isEmpty) return;
    final recalledSet = recalledIds.toSet();
    final byAnchor = <String?, double>{};
    for (var i = 0; i < _lastRenderedIds.length; i++) {
      final id = _lastRenderedIds[i];
      if (!recalledSet.contains(id)) continue;
      final h = heights[id] ?? 0.0;
      if (h <= 0.5) continue;
      // 反向列表下标 0 在底部；向下寻找最近未撤回的下方消息作为锚点，在其上方收缩空隙。
      String? belowId;
      for (var j = i - 1; j >= 0; j--) {
        final candidate = _lastRenderedIds[j];
        if (!recalledSet.contains(candidate)) {
          belowId = candidate;
          break;
        }
      }
      byAnchor[belowId] = (byAnchor[belowId] ?? 0.0) + h;
    }
    if (byAnchor.isEmpty) return;
    for (final entry in byAnchor.entries) {
      final anchor = entry.key;
      final height = entry.value.clamp(0.0, 1200.0);
      if (height <= 0.5) continue;
      if (anchor == null) {
        final existing = _bottomCollapseGap;
        if (existing != null) {
          existing.absorb(height);
        } else {
          late final _RecallCollapseGap created;
          created = _RecallCollapseGap(
            vsync: this,
            initialHeight: height,
            onDone: () {
              if (!mounted || !identical(_bottomCollapseGap, created)) return;
              setState(() {
                _bottomCollapseGap = null;
              });
              created.dispose();
            },
          );
          _bottomCollapseGap = created;
        }
      } else {
        final existing = _topCollapseGaps[anchor];
        if (existing != null) {
          existing.absorb(height);
        } else {
          late final _RecallCollapseGap created;
          created = _RecallCollapseGap(
            vsync: this,
            initialHeight: height,
            onDone: () {
              if (!mounted || !identical(_topCollapseGaps[anchor], created)) {
                return;
              }
              setState(() {
                _topCollapseGaps.remove(anchor);
              });
              created.dispose();
            },
          );
          _topCollapseGaps[anchor] = created;
        }
      }
    }
  }

  void _onLiveRecalled() {
    if (!mounted) return;
    final ids = widget.model.liveRecalledIds.value;
    if (ids.isEmpty) return;
    final palette = TgTheme.readOf(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) return;
    final stackBox =
        _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    final collapsedHeights = <String, double>{};
    for (final id in ids) {
      final cachedRect = _itemBounds.remove(id);
      final rowRo = _itemKeys[id]?.currentContext?.findRenderObject();
      if (rowRo is RenderBox && rowRo.attached && rowRo.hasSize && rowRo.size.height > 0) {
        collapsedHeights[id] = rowRo.size.height;
      } else if (cachedRect != null && cachedRect.height > 0) {
        collapsedHeights[id] = cachedRect.height;
      }
      final bubble = _findRenderBubble(rowRo);
      if (!isTest &&
          stackBox != null &&
          stackBox.attached &&
          bubble != null &&
          bubble.attached &&
          bubble.hasSize &&
          !bubble.size.isEmpty) {
        final topLeft = bubble.localToGlobal(Offset.zero, ancestor: stackBox);
        final rect = topLeft & bubble.size;
        unawaited(
          bubble.captureSnapshot().then(
            (img) {
              if (img != null) {
                _particles.spawnFromImage(
                  rect,
                  img,
                  fallbackPrimary: palette.accentText,
                  fallbackSecondary: palette.secondaryText,
                  reduceMotion: reduced,
                );
                return;
              }
              _particles.spawn(
                rect.deflate(6),
                primary: palette.accentText,
                secondary: palette.secondaryText,
                reduceMotion: reduced,
              );
            },
            onError: (_, _) {
              _particles.spawn(
                rect.deflate(6),
                primary: palette.accentText,
                secondary: palette.secondaryText,
                reduceMotion: reduced,
              );
            },
          ),
        );
        continue;
      }
      if (cachedRect != null && !cachedRect.isEmpty) {
        _particles.spawn(
          cachedRect.deflate(6),
          primary: palette.accentText,
          secondary: palette.secondaryText,
          reduceMotion: reduced,
        );
      }
    }
    _scheduleCollapseGaps(ids, collapsedHeights);
  }

  /// 计算当前应展示行内横线「选择到这里」的目标消息编号：
  /// 1) 若长按指定了目标消息则优先展示在该消息下方；
  /// 2) 否则若已选中两条及以上且首尾之间存在未选消息，则在区间边缘自动展示横线。
  String? _resolveRangeLineTargetId(List<ChatMessage> messages) {
    if (widget.selectedIds.isEmpty || widget.onSelectRange == null) {
      _rangeLineTargetId = null;
      return null;
    }
    if (_rangeLineTargetId != null) {
      final exists = messages.any(
        (m) => m.id == _rangeLineTargetId && !m.recalled,
      );
      if (exists && !widget.selectedIds.contains(_rangeLineTargetId)) {
        return _rangeLineTargetId;
      }
      _rangeLineTargetId = null;
    }
    var lo = -1;
    var hi = -1;
    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      if (!m.recalled && widget.selectedIds.contains(m.id)) {
        if (lo < 0) lo = i;
        hi = i;
      }
    }
    if (lo < 0 || hi - lo <= 1) return null;
    for (var i = lo + 1; i < hi; i++) {
      final m = messages[i];
      if (!m.recalled && !widget.selectedIds.contains(m.id)) {
        return messages[lo].id;
      }
    }
    return null;
  }

  void _setRangeLineTarget(String? id) {
    if (_rangeLineTargetId == id) return;
    setState(() => _rangeLineTargetId = id);
  }

  Rect? get _marqueeRect {
    if (!_marqueeActive || _marqueeOrigin == null || _marqueeCurrent == null) {
      return null;
    }
    return Rect.fromPoints(_marqueeOrigin!, _marqueeCurrent!);
  }

  void _onMarqueeDown(PointerDownEvent event) {
    if (!widget.desktop ||
        widget.onMarqueeSelect == null ||
        event.kind != PointerDeviceKind.mouse ||
        (event.buttons & kPrimaryMouseButton) == 0) {
      return;
    }
    final stackBox =
        _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.attached) return;
    final local = stackBox.globalToLocal(event.position);
    // 忽略底部输入区范围内的按下事件。
    if (local.dy > stackBox.size.height - (widget.input != null ? 68 : 12)) {
      return;
    }
    _captureItemBounds();
    final kb = HardwareKeyboard.instance;
    _marqueePointer = event.pointer;
    _marqueeOrigin = local;
    _marqueeCurrent = local;
    _marqueeActive = false;
    _marqueeAdditive = kb.isControlPressed || kb.isShiftPressed;
    final preserveExisting = widget.selectedIds.isNotEmpty || _marqueeAdditive;
    _marqueeBase = preserveExisting ? Set<String>.from(widget.selectedIds) : {};
    _marqueeDeselecting = false;
    if (widget.selectedIds.isNotEmpty && !_marqueeAdditive) {
      for (final entry in _itemBounds.entries) {
        if (entry.value.contains(local) &&
            widget.selectedIds.contains(entry.key)) {
          _marqueeDeselecting = true;
          break;
        }
      }
    }
  }

  void _onMarqueeMove(PointerMoveEvent event) {
    if (_marqueePointer != event.pointer || _marqueeOrigin == null) return;
    final stackBox =
        _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.attached) return;
    final local = stackBox.globalToLocal(event.position);
    final dist = (local - _marqueeOrigin!).distance;
    if (!_marqueeActive) {
      if (dist < 18) return;
      // 未进入多选时，若起点在气泡内部，留给文字选择和原有拖动；贴边起点可直接框选。
      final inSelection = widget.selectedIds.isNotEmpty || _marqueeAdditive;
      if (!inSelection) {
        final nearEdge =
            _marqueeOrigin!.dx < 48 ||
            _marqueeOrigin!.dx > stackBox.size.width - 48;
        final hitBubble = _itemBounds.values.any(
          (r) => r.deflate(24).contains(_marqueeOrigin!),
        );
        if (!nearEdge && hitBubble) {
          _marqueePointer = null;
          _marqueeOrigin = null;
          return;
        }
      }
      _marqueeActive = true;
    }
    setState(() => _marqueeCurrent = local);
    _captureItemBounds();
    final box = _marqueeRect!;
    final hit = <String>{..._marqueeBase};
    for (final m in widget.model.messages) {
      if (m.recalled) continue;
      final r = _itemBounds[m.id];
      if (r != null && r.overlaps(box)) {
        if (_marqueeDeselecting) {
          hit.remove(m.id);
        } else {
          hit.add(m.id);
        }
      }
    }
    widget.onMarqueeSelect?.call(hit, additive: false);
  }

  void _endMarquee(int pointer) {
    if (_marqueePointer != pointer) return;
    _marqueePointer = null;
    _marqueeOrigin = null;
    _marqueeCurrent = null;
    if (_marqueeActive) {
      _marqueeSuppressTap = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _marqueeSuppressTap = false;
      });
      setState(() => _marqueeActive = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_hoverTooltip.hide);
    widget.jumpToMessageIndex?.addListener(_onJumpRequest);
    widget.model.addListener(_onModelChanged);
    widget.model.liveRecalledIds.addListener(_onLiveRecalled);
    unawaited(_initReadPosition());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeWarmOlder();
      _captureItemBounds();
      _maybeRestoreInitialPosition();
    });
  }

  Future<void> _initReadPosition() async {
    await ChatReadPositionStore.instance.ensureLoaded(widget.selfId);
    if (!mounted) return;
    _savedReadPosition = ChatReadPositionStore.instance.get(
      widget.selfId,
      widget.model.peer.key,
    );
    _maybeRestoreInitialPosition();
  }

  void _notifyReachedBottomOnce() {
    if (_notifiedReachedBottom) return;
    _notifiedReachedBottom = true;
    widget.onReachedBottom?.call();
  }

  /// 对照 Telegram 打开聊天默认定位到上次阅读处或首条未读消息，而不是直接跳到最底端。
  void _maybeRestoreInitialPosition() {
    if (!mounted || _restoredInitialPosition || !_scroll.hasClients) return;
    final messages = widget.model.messages;
    if (messages.isEmpty) return;

    final unread = widget.initialUnreadCount;
    final saved = _savedReadPosition;

    if (unread > 0) {
      // 若仅完成本地缓存预热（primeLocal），最新未读消息尚未拉取到位，等待首屏远端结果返回后再精确定位。
      if (!widget.model.loadedLatest && widget.model.error == null) {
        return;
      }
      // messages 按从新到旧排序：0..unread-1 为未读消息，index == unread 为上次读到的最后一条消息。
      final lastReadIndex = unread;
      if (lastReadIndex >= messages.length &&
          widget.model.hasMore &&
          _unreadAutoLoadPages < 8) {
        if (!widget.model.loading) {
          _unreadAutoLoadPages++;
          unawaited(widget.model.load(older: true));
        }
        return;
      }
      _restoredInitialPosition = true;
      final firstUnreadIndex = (unread - 1).clamp(0, messages.length - 1);
      final bannerId = messages[firstUnreadIndex].id;
      if (_unreadBannerMsgId != bannerId && mounted) {
        setState(() => _unreadBannerMsgId = bannerId);
      }
      _pendingUnread.value = unread;
      if (lastReadIndex < messages.length) {
        // 将上次读到的最后一条消息固定在视口最底部（reverse: true 下 alignment 0.0 为底边），
        // 确保未读消息条数不多时未读角标也不会提前消失。
        _showPageDown.value = true;
        _jumpToMessageIndexImmediate(lastReadIndex, alignment: 0.0);
      } else if (messages.length > 1) {
        _showPageDown.value = true;
        _jumpToMessageIndexImmediate(messages.length - 1, alignment: 1.0);
      }
      return;
    }

    if (saved != null && !saved.atBottom) {
      var idx = -1;
      if (saved.msgId.isNotEmpty) {
        idx = messages.indexWhere((m) => m.id == saved.msgId);
      }
      if (idx < 0 && saved.sequence > 0) {
        idx = messages.indexWhere((m) => m.sequence <= saved.sequence);
      }
      if (idx < 0 &&
          saved.sequence > 0 &&
          messages.last.sequence > saved.sequence &&
          widget.model.hasMore &&
          _unreadAutoLoadPages < 4) {
        if (!widget.model.loading) {
          _unreadAutoLoadPages++;
          unawaited(widget.model.load(older: true));
        }
        return;
      }
      _restoredInitialPosition = true;
      if (idx > 0) {
        _jumpToMessageIndexImmediate(idx);
      } else if (saved.scrollOffset > 48 && _scroll.hasClients) {
        final target = saved.scrollOffset.clamp(
          0.0,
          _scroll.position.maxScrollExtent,
        );
        _scroll.jumpTo(target);
        if (target > 160) _showPageDown.value = true;
      } else {
        _notifyReachedBottomOnce();
      }
      return;
    }

    _restoredInitialPosition = true;
    _notifyReachedBottomOnce();
  }

  void _jumpToMessageIndexImmediate(int index, {double alignment = 0.0}) {
    if (!_scroll.hasClients) return;
    final messages = widget.model.messages;
    if (index < 0 || index >= messages.length) return;
    final targetId = messages[index].id;
    final estRowHeight = widget.desktop ? 44.0 : 68.0;
    final maxExtent = _scroll.position.maxScrollExtent;
    final approx = index <= 16
        ? math.min(maxExtent, index * estRowHeight)
        : (maxExtent * (index / math.max(1, messages.length - 1))).clamp(
            0.0,
            maxExtent,
          );
    _restoringScroll = true;
    if (approx > 0) {
      _scroll.jumpTo(approx);
    }
    if (approx > 160 || (_pendingUnread.value > 0 && approx > 4)) {
      _showPageDown.value = true;
    }

    void alignTarget(int remainingTries) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) {
          _restoringScroll = false;
          return;
        }
        final ctx = _itemKeys[targetId]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: alignment,
            duration: Duration.zero,
          );
          // 待“未读消息”横幅与懒加载行高稳定后再做一次零动画二次校准，避免横屏单行气泡高度变化导致偏移。
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_scroll.hasClients) {
              _restoringScroll = false;
              return;
            }
            final ctx2 = _itemKeys[targetId]?.currentContext;
            if (ctx2 != null) {
              Scrollable.ensureVisible(
                ctx2,
                alignment: alignment,
                duration: Duration.zero,
              );
            }
            _restoringScroll = false;
            final px = _scroll.position.pixels;
            _showPageDown.value =
                px > 160 || (_pendingUnread.value > 0 && px > 4);
          });
          return;
        }
        if (remainingTries > 0) {
          final pos = _scroll.position;
          final curMax = pos.maxScrollExtent;
          final curMessages = widget.model.messages;
          final curIndex = curMessages.indexWhere((m) => m.id == targetId);
          final targetIdx = curIndex >= 0 ? curIndex : index;

          int? minMounted;
          int? maxMounted;
          for (var i = 0; i < curMessages.length; i++) {
            if (_itemKeys[curMessages[i].id]?.currentContext != null) {
              minMounted ??= i;
              maxMounted = i;
            }
          }

          double nextOffset;
          if (minMounted != null && maxMounted != null) {
            final step = math.max(160.0, pos.viewportDimension * 0.75);
            if (targetIdx > maxMounted) {
              final delta = math.max(
                step,
                (targetIdx - maxMounted) * estRowHeight,
              );
              nextOffset = (pos.pixels + delta).clamp(0.0, curMax);
            } else if (targetIdx < minMounted) {
              final delta = math.max(
                step,
                (minMounted - targetIdx) * estRowHeight,
              );
              nextOffset = (pos.pixels - delta).clamp(0.0, curMax);
            } else {
              final frac =
                  (targetIdx - minMounted) /
                  math.max(1, maxMounted - minMounted);
              nextOffset = (pos.pixels + (frac - 0.5) * pos.viewportDimension)
                  .clamp(0.0, curMax);
            }
          } else {
            final nextRatio =
                (targetIdx / math.max(1, curMessages.length - 1)).clamp(
                  0.0,
                  1.0,
                );
            nextOffset = (curMax * nextRatio).clamp(0.0, curMax);
          }

          if ((nextOffset - pos.pixels).abs() < 1.0) {
            _restoringScroll = false;
            final px = _scroll.position.pixels;
            _showPageDown.value =
                px > 160 || (_pendingUnread.value > 0 && px > 4);
            return;
          }
          _scroll.jumpTo(nextOffset);
          alignTarget(remainingTries - 1);
          return;
        }
        _restoringScroll = false;
        final px = _scroll.position.pixels;
        _showPageDown.value = px > 160 || (_pendingUnread.value > 0 && px > 4);
      });
    }

    alignTarget(10);
  }

  void _recordCurrentReadPosition() {
    final messages = widget.model.messages;
    if (messages.isEmpty || !_scroll.hasClients) return;
    final pixels = _scroll.position.pixels;
    if (pixels <= 48) {
      final latest = messages.first;
      ChatReadPositionStore.instance.save(
        widget.selfId,
        widget.model.peer.key,
        ChatReadPosition(
          msgId: latest.id,
          sequence: latest.sequence,
          atBottom: true,
          scrollOffset: 0,
        ),
      );
      return;
    }
    ChatMessage anchor = messages.first;
    if (_itemBounds.isNotEmpty) {
      double bestBottom = -1;
      String? bestId;
      for (final entry in _itemBounds.entries) {
        if (entry.value.bottom > bestBottom) {
          bestBottom = entry.value.bottom;
          bestId = entry.key;
        }
      }
      if (bestId != null) {
        final idx = messages.indexWhere((m) => m.id == bestId);
        if (idx >= 0) anchor = messages[idx];
      }
    } else if (_scroll.position.maxScrollExtent > 0) {
      final frac = (pixels / _scroll.position.maxScrollExtent).clamp(0.0, 1.0);
      final idx = (frac * (messages.length - 1)).round().clamp(0, messages.length - 1);
      anchor = messages[idx];
    }
    ChatReadPositionStore.instance.save(
      widget.selfId,
      widget.model.peer.key,
      ChatReadPosition(
        msgId: anchor.id,
        sequence: anchor.sequence,
        atBottom: false,
        scrollOffset: pixels,
      ),
    );
  }

  void _onModelChanged() {
    _trackIncomingUnread();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeWarmOlder();
      _captureItemBounds();
      _maybeRestoreInitialPosition();
    });
  }

  /// 首屏加载满一页后静默预取一页历史消息，避免用户刚开始上滑就撞到边界。
  void _maybeWarmOlder() {
    if (!mounted || _warmedOlder || !_scroll.hasClients) return;
    final model = widget.model;
    if (model.messages.length < 20 ||
        !model.hasMore ||
        model.loading ||
        model.error != null) {
      return;
    }
    final pos = _scroll.position;
    final threshold = math.max(1800.0, pos.viewportDimension * 2.5);
    if (pos.extentAfter < threshold) {
      _warmedOlder = true;
      model.load(older: true);
    }
  }

  void _trackIncomingUnread() {
    final top = widget.model.messages.firstOrNull?.sequence;
    final prev = _lastTopSeq;
    _lastTopSeq = top;
    if (top == null || prev == null || top <= prev) return;
    if (!_showPageDown.value) return;
    var added = 0;
    for (final m in widget.model.messages) {
      if (m.sequence <= prev) break;
      if (!m.outgoing) added++;
    }
    if (added > 0) _pendingUnread.value += added;
  }

  void _onJumpRequest() {
    final req = widget.jumpToMessageIndex?.value;
    if (req == null || !_scroll.hasClients) return;
    final messages = widget.model.messages;
    final total = messages.length;
    if (total == 0 || req.index < 0 || req.index >= total) return;
    final targetId = messages[req.index].id;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final existingCtx = _itemKeys[targetId]?.currentContext;
    if (existingCtx != null) {
      Scrollable.ensureVisible(
        existingCtx,
        alignment: 0.45,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    final ratio = (req.index / math.max(1, total - 1)).clamp(0.0, 1.0);
    final target = _scroll.position.maxScrollExtent * ratio;
    if (reduced) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _itemKeys[targetId]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.45,
          duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }
  final _floatingDate = HistoryFloatingDate();
  late final _dateVisibility = HistoryDateVisibility(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dateVisibility.disableAnimations = MediaQuery.disableAnimationsOf(context);
    _resolveTail();
  }

  @override
  void didUpdateWidget(MessageHistory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.desktop != oldWidget.desktop) _resolveTail();
    if (widget.jumpToMessageIndex != oldWidget.jumpToMessageIndex) {
      oldWidget.jumpToMessageIndex?.removeListener(_onJumpRequest);
      widget.jumpToMessageIndex?.addListener(_onJumpRequest);
    }
    if (widget.model != oldWidget.model) {
      oldWidget.model.removeListener(_onModelChanged);
      oldWidget.model.liveRecalledIds.removeListener(_onLiveRecalled);
      widget.model.addListener(_onModelChanged);
      widget.model.liveRecalledIds.addListener(_onLiveRecalled);
      _itemKeys.clear();
      _itemBounds.clear();
      _lastRenderedIds = const [];
      _clearCollapseGaps();
      _warmedOlder = false;
      _restoredInitialPosition = false;
      _restoringScroll = false;
      _notifiedReachedBottom = false;
      _unreadAutoLoadPages = 0;
      _unreadBannerMsgId = null;
      _lastTopSeq = widget.model.messages.firstOrNull?.sequence;
      _pendingUnread.value = 0;
      unawaited(_initReadPosition());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybeWarmOlder();
        _maybeRestoreInitialPosition();
      });
    }
  }

  void _resolveTail() {
    if (widget.desktop) {
      (_tail ??= DesktopBubbleTail()).resolve(
        createLocalImageConfiguration(context),
      );
    }
  }

  /// 向下滚动浏览未读消息时，根据视口底部最新已进入视野的消息位置实时递减未读角标计数。
  void _updateUnreadWhileScrollingDown() {
    final current = _pendingUnread.value;
    if (current <= 0) return;
    final stackBox =
        _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.attached) return;
    final messages = widget.model.messages;
    if (messages.isEmpty) return;
    final viewportBottom = stackBox.size.height;
    final scanLimit = math.min(messages.length, current + 40);
    for (var i = 0; i < scanLimit; i++) {
      final ctx = _itemKeys[messages[i].id]?.currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      final topLeft = ro.localToGlobal(Offset.zero, ancestor: stackBox);
      final readLine = topLeft.dy + math.min(ro.size.height * 0.65, 36.0);
      if (readLine <= viewportBottom) {
        if (i < current) {
          _pendingUnread.value = i;
        }
        return;
      }
    }
  }

  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0) return false;
    final scrollDelta = event is ScrollUpdateNotification
        ? event.scrollDelta ?? 0.0
        : 0.0;
    if (!_restoringScroll) {
      if (event.metrics.pixels <= 4 && _restoredInitialPosition) {
        if (_pendingUnread.value != 0) _pendingUnread.value = 0;
        _notifyReachedBottomOnce();
      } else if (_pendingUnread.value > 0 &&
          _restoredInitialPosition &&
          (scrollDelta < 0 || event is ScrollEndNotification)) {
        _updateUnreadWhileScrollingDown();
      }
    }
    final away =
        event.metrics.pixels > 160 ||
        (event.metrics.pixels > 4 && _pendingUnread.value > 0);
    if (_showPageDown.value != away) {
      _showPageDown.value = away;
    }
    if (event is ScrollEndNotification && _restoredInitialPosition) {
      _captureItemBounds();
      _recordCurrentReadPosition();
    }
    final delta = event is ScrollUpdateNotification
        ? event.scrollDelta ?? 0.0
        : 0.0;
    if (widget.desktop) {
      if (delta != 0) _dateVisibility.scrollDesktop(delta, _floatingDate);
    } else if (delta != 0) {
      _dateVisibility.scrollAndroid();
    } else if (event is ScrollEndNotification) {
      _dateVisibility.stopAndroid();
    }
    if (delta == 0) return false;

    final model = widget.model;
    final prefetchDistance = math.max(
      2000.0,
      event.metrics.viewportDimension * 3.0,
    );
    if (delta > 0 &&
        event.metrics.extentAfter < prefetchDistance &&
        model.hasMore &&
        !model.loading &&
        model.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            identical(widget.model, model) &&
            model.hasMore &&
            !model.loading &&
            model.error == null) {
          model.load(older: true);
        }
      });
    }
    return false;
  }

  void _scrollToOffset(double target) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final clamped = target.clamp(0.0, pos.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(clamped);
    } else {
      _scroll.animateTo(
        clamped,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// 向上翻页（朝更早的历史消息滚动）。
  void pageUp() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final step = math.max(120.0, pos.viewportDimension * 0.85);
    _scrollToOffset(pos.pixels + step);
  }

  /// 向下翻页（朝最新消息滚动）。
  void pageDown() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final step = math.max(120.0, pos.viewportDimension * 0.85);
    _scrollToOffset(pos.pixels - step);
  }

  /// 滚动到已加载聊天记录的最早位置。
  void scrollToOldest() {
    if (!_scroll.hasClients) return;
    _scrollToOffset(_scroll.position.maxScrollExtent);
  }

  /// 滚动到最新消息（聊天记录末尾）。
  void scrollToLatest() {
    if (!_scroll.hasClients) return;
    if (_pendingUnread.value != 0) _pendingUnread.value = 0;
    _notifyReachedBottomOnce();
    _scrollToOffset(0);
  }

  void _scrollToBottom() => scrollToLatest();

  @override
  void dispose() {
    if (_restoredInitialPosition) _recordCurrentReadPosition();
    widget.jumpToMessageIndex?.removeListener(_onJumpRequest);
    widget.model.removeListener(_onModelChanged);
    widget.model.liveRecalledIds.removeListener(_onLiveRecalled);
    _clearCollapseGaps();
    _particles.dispose();
    _scroll.removeListener(_hoverTooltip.hide);
    _hoverTooltip.dispose();
    _scroll.dispose();
    _showPageDown.dispose();
    _pendingUnread.dispose();
    _tail?.dispose();
    _dateVisibility.dispose();
    _floatingDate.dispose();
    super.dispose();
  }

  Widget _sampleContent(Widget sliver) =>
      widget.desktop ? sliver : TgGlassSliverSource(sliver: sliver);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.highlightedMessage == null
        ? widget.model
        : Listenable.merge([widget.model, widget.highlightedMessage!]),
    builder: (context, _) {
      final model = widget.model;
      final strings = widget.strings;
      final group = widget.group;
      final messages = model.messages;
      if (!_historyPrimed) {
        if (messages.isNotEmpty) {
          _historyPrimed = true;
          for (final m in messages) {
            _knownMessageIds.add(m.id);
          }
        }
      } else {
        for (final m in messages.take(6)) {
          if (_knownMessageIds.add(m.id)) {
            _freshMessageIds.add(m.id);
          }
        }
      }
      _lastRenderedIds = [for (final m in messages) m.id];
      final rows = model.historyRows;
      final now = DateTime.now();
      final desktop = widget.desktop;
      final calendar = desktop
          ? _calendar ??= DesktopShortCalendar(
              defaultTargetPlatform,
              WidgetsBinding.instance.platformDispatcher.locale,
            )
          : null;
      final surface = desktop ? null : ChatWallpaper.gradientOf(context);
      final desktopDateBackground = desktop
          ? TgTheme.of(context).desktopDateBackground
          : null;
      final dateLabel = desktop ? desktopChatDateLabel : chatDateLabel;
      return LoadState(
        strings: strings,
        loading: model.loading,
        error: null,
        emptyLabel: 'emptyMessages',
        isEmpty: false,
        onRetry: model.retry,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onMarqueeDown,
          onPointerMove: _onMarqueeMove,
          onPointerUp: (e) => _endMarquee(e.pointer),
          onPointerCancel: (e) => _endMarquee(e.pointer),
          child: Stack(
          key: _stackKey,
          fit: StackFit.expand,
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: HistoryTopLayer(
                date: messages.isEmpty ? null : _floatingDate,
                opacity: _dateVisibility.opacity,
                desktopDateBackground: desktopDateBackground,
                surface: surface,
                topObstruction: widget.topObstruction,
                child: CustomScrollView(
                  controller: _scroll,
                  reverse: true,
              semanticChildCount: rows.length + (model.hasMore ? 1 : 0),
              slivers: [
                // 倒序列表把首段固定在底边，历史消息可以从它后方滚过。
                if (widget.input case final input?)
                  PinnedHeaderSliver(child: input),
                if (_bottomCollapseGap case final bottomGap?)
                  SliverToBoxAdapter(
                    child: AnimatedBuilder(
                      animation: bottomGap.animation,
                      builder: (_, _) => SizedBox(height: bottomGap.height),
                    ),
                  ),
                if (messages.isEmpty)
                  _sampleContent(
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: LoadState(
                        strings: strings,
                        loading: model.loading,
                        error: model.error,
                        emptyLabel: 'emptyMessages',
                        isEmpty: true,
                        onRetry: model.retry,
                        child: const SizedBox.shrink(),
                      ),
                    ),
                  )
                else
                  _sampleContent(
                    HistorySliver(
                      rows: rows,
                      group: group,
                      strings: strings,
                      now: now,
                      desktop: desktop,
                      selfSender: widget.selfId.isEmpty
                          ? null
                          : (
                              id: widget.selfId,
                              name: widget.selfName,
                              url: widget.selfAvatar,
                            ),
                      onTapAvatar: widget.onTapAvatar,
                      floatingDate: _floatingDate,
                      surface: surface,
                      topObstruction: widget.topObstruction,
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _buildHistoryRow(
                          context,
                          index,
                          model: model,
                          strings: strings,
                          group: group,
                          desktop: desktop,
                          rows: rows,
                          now: now,
                          calendar: calendar,
                          surface: surface,
                          desktopDateBackground: desktopDateBackground,
                          dateLabel: dateLabel,
                        ),
                        // 日期和渐变气泡按位置取色，只缓存固定配色的气泡。
                        addRepaintBoundaries: false,
                        findChildIndexCallback: rows.indexOf,
                        childCount: rows.length + (model.hasMore ? 1 : 0),
                      ),
                    ),
                  ),
                // 留白跟随历史滚动，不裁掉顶栏背后的消息。
                if (widget.topObstruction > 0 && messages.isNotEmpty)
                  SliverToBoxAdapter(
                    child: SizedBox(height: widget.topObstruction + 4),
                  ),
              ],
            ),
          ),
        ),
            PositionedDirectional(
              end: 12,
              bottom: widget.input != null ? 72 : 14,
              child: ListenableBuilder(
                listenable: Listenable.merge([_showPageDown, _pendingUnread]),
                builder: (_, _) => ChatPageDownButton(
                  visible: _showPageDown.value && messages.isNotEmpty,
                  unreadCount: _pendingUnread.value,
                  label: strings('scrollToBottom'),
                  desktop: desktop,
                  onPressed: _scrollToBottom,
                ),
              ),
            ),
            if (_marqueeRect case final rect?)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _MarqueeBoxPainter(
                      rect,
                      TgTheme.of(context).accentText,
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: RecallParticlePainter(_particles),
                ),
              ),
            ),
          ],
        ),
        ),
      );
    },
  );
}

class _MarqueeBoxPainter extends CustomPainter {
  const _MarqueeBoxPainter(this.rect, this.accent);

  final Rect rect;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(4));
    canvas.drawRRect(rr, Paint()..color = accent.withValues(alpha: 0.14));
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = accent.withValues(alpha: 0.68),
    );
  }

  @override
  bool shouldRepaint(_MarqueeBoxPainter old) =>
      old.rect != rect || old.accent != accent;
}
