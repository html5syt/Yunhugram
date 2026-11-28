import 'package:flutter/widgets.dart';
import '../../l10n/calendar.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/load_state.dart';
import '../../ui/service_label.dart';
import 'bubble.dart';
import 'controller.dart';
import 'message.dart';
import 'wallpaper.dart';

/// 消息和加载提示变化时才更新列表。输入文字和发送进度不会更新列表。
class MessageHistory extends StatelessWidget {
  const MessageHistory({
    required this.model,
    required this.strings,
    required this.group,
    super.key,
  });
  final MessageController model;
  final Strings strings;
  final bool group;

  bool _onScroll(ScrollNotification event) {
    if (event.depth == 0 &&
        event is ScrollUpdateNotification &&
        (event.scrollDelta ?? 0) > 0 &&
        event.metrics.extentAfter < 180 &&
        model.hasMore &&
        !model.loading &&
        model.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (model.hasMore && model.error == null) model.load(older: true);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ChatWallpaper(updates: model.wallpaperUpdates),
      ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final messages = model.messages;
          final rows = model.historyRows;
          final now = DateTime.now();
          return LoadState(
            strings: strings,
            loading: model.loading,
            error: model.error,
            emptyLabel: 'emptyMessages',
            isEmpty: messages.isEmpty,
            onRetry: model.retry,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: ListView.builder(
                reverse: true,
                findChildIndexCallback: rows.indexOf,
                itemCount: rows.length + (model.hasMore ? 1 : 0),
                itemBuilder: (context, index) {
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
                      chatDateLabel(strings, message.sentAt, now),
                      heading: true,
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
              ),
            ),
          );
        },
      ),
    ],
  );
}
