import 'dart:async';

import 'package:flutter/widgets.dart';
import '../../l10n/calendar.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/load_state.dart';
import '../../ui/service_label.dart';
import 'bubble.dart';
import 'controller.dart';
import 'history_sliver.dart';
import 'history_top_layer.dart';
import 'message.dart';
import 'wallpaper.dart';

/// 消息和加载提示变化时才更新列表。输入文字和发送进度不会更新列表。
class MessageHistory extends StatefulWidget {
  const MessageHistory({
    required this.model,
    required this.strings,
    required this.group,
    this.input,
    this.topObstruction = 0,
    super.key,
  });
  final MessageController model;
  final Strings strings;
  final bool group;
  final Widget? input;
  final double topObstruction;

  @override
  State<MessageHistory> createState() => _MessageHistoryState();
}

class _MessageHistoryState extends State<MessageHistory>
    with SingleTickerProviderStateMixin {
  static const _fadeDuration = Duration(milliseconds: 150);
  static const _hideDelay = Duration(milliseconds: 500);
  late final AnimationController _dateFade;
  final _floatingDate = HistoryFloatingDate();
  Timer? _hideDate;
  late bool _disableAnimations;

  @override
  void initState() {
    super.initState();
    _dateFade = AnimationController(vsync: this, duration: _fadeDuration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
  }

  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0) return false;
    if (event is ScrollEndNotification &&
        (_dateFade.value > 0 || _dateFade.isAnimating)) {
      _hideDate?.cancel();
      _hideDate = Timer(_hideDelay, () {
        _hideDate = null;
        _setDateVisible(false);
      });
    }
    final delta = event is ScrollUpdateNotification
        ? event.scrollDelta ?? 0.0
        : 0.0;
    if (delta == 0) return false;
    _hideDate?.cancel();
    _hideDate = null;
    _setDateVisible(true);

    final model = widget.model;
    if (delta > 0 &&
        event.metrics.extentAfter < 180 &&
        model.hasMore &&
        !model.loading &&
        model.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            identical(widget.model, model) &&
            model.hasMore &&
            model.error == null) {
          model.load(older: true);
        }
      });
    }
    return false;
  }

  void _setDateVisible(bool visible) {
    final target = visible ? 1.0 : 0.0;
    if (_disableAnimations) {
      _dateFade.value = target;
    } else if (visible) {
      if (_dateFade.value < 1 && _dateFade.status != AnimationStatus.forward) {
        _dateFade.animateTo(target, curve: Curves.easeInOutSine);
      }
    } else {
      _dateFade.animateBack(target, curve: Curves.easeInOutSine);
    }
  }

  @override
  void dispose() {
    _hideDate?.cancel();
    _dateFade.dispose();
    _floatingDate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      final strings = widget.strings;
      final group = widget.group;
      final messages = model.messages;
      final rows = model.historyRows;
      final now = DateTime.now();
      final surface = ChatWallpaper.gradientOf(context);
      return LoadState(
        strings: strings,
        loading: model.loading,
        error: messages.isEmpty ? null : model.error,
        emptyLabel: 'emptyMessages',
        isEmpty: false,
        onRetry: model.retry,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: HistoryTopLayer(
            date: messages.isEmpty ? null : _floatingDate,
            opacity: _dateFade,
            surface: surface,
            topObstruction: widget.topObstruction,
            child: CustomScrollView(
              reverse: true,
              semanticChildCount: rows.length + (model.hasMore ? 1 : 0),
              slivers: [
                // 倒序列表把首段固定在底边，历史消息可以从它后方滚过。
                if (widget.input case final input?)
                  PinnedHeaderSliver(child: input),
                if (messages.isEmpty)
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
                  )
                else
                  HistorySliver(
                    rows: rows,
                    strings: strings,
                    now: now,
                    floatingDate: _floatingDate,
                    surface: surface,
                    topObstruction: widget.topObstruction,
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        if (index == rows.length) {
                          return TgTextButton(
                            strings('older'),
                            onPressed: () => model.load(older: true),
                          );
                        }
                        final row = rows[index];
                        final i = row.messageIndex;
                        final message = messages[i];
                        if (row.isDate) {
                          return TgServiceLabel(
                            chatDateLabel(strings, row.date, now),
                            heading: true,
                            surface: surface,
                            key: row.key,
                          );
                        }
                        return MessageBubble(
                          key: row.key,
                          data: message,
                          strings: strings,
                          group: group,
                          joinAbove: joinsMessage(
                            message,
                            i + 1 < messages.length ? messages[i + 1] : null,
                            group: group,
                          ),
                          joinBelow: joinsMessage(
                            message,
                            i > 0 ? messages[i - 1] : null,
                            group: group,
                          ),
                        );
                      },
                      // 日期和渐变气泡按位置取色，只缓存固定配色的气泡。
                      addRepaintBoundaries: false,
                      findChildIndexCallback: rows.indexOf,
                      childCount: rows.length + (model.hasMore ? 1 : 0),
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
      );
    },
  );
}
