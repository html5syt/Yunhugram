import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import '../../../ui/desktop/desktop_chat_metrics.dart';
import '../../../ui/painting/avatar_image.dart';
import '../../../ui/painting/avatar_layout.dart';
import '../../../ui/painting/cell_image.dart';
import '../../../ui/painting/text_layout.dart';
import 'history_rows.dart';
import '../message.dart';

typedef _AvatarSlot = ({ChatMessage message, double top});
typedef HistoryAvatarSender = ({String id, String name, String url});

/// 只保留可见发送者的头像。头像载入只触发重绘，不改变消息布局。
class DesktopHistoryAvatars {
  DesktopHistoryAvatars(this._repaint);

  final VoidCallback _repaint;
  final _senders = <HistoryAvatarSender, _HistoryAvatar>{};
  final _visible = <(_HistoryAvatar, Rect, ChatMessage)>[];
  final _paint = Paint();
  ImageConfiguration? _config;

  bool get isEmpty => _visible.isEmpty;

  /// 根据列表可视区内的局部坐标查找命中的圆形头像及其对应消息。
  ChatMessage? messageAt(Offset localPosition) {
    for (final (_, rect, message) in _visible) {
      if (rect.inflate(2).contains(localPosition)) {
        return message;
      }
    }
    return null;
  }

  void layout(
    RenderSliverList sliver,
    HistoryRows rows,
    bool group,
    ImageConfiguration configuration,
    CellEnvironment environment, {
    bool alignLeftWide = false,
    HistoryAvatarSender? selfSender,
  }) {
    if (_config != configuration) {
      clear();
      _config = configuration;
    }
    _visible.clear();
    for (final slot in _slots(sliver, rows, group, alignLeftWide: alignLeftWide)) {
      final m = slot.message;
      // 左对齐展示本人头像时，若消息中未携带发送者头像或昵称，使用当前登录账号信息补齐。
      final useSelf = m.outgoing && selfSender != null;
      final key = (
        id: m.senderId.isNotEmpty
            ? m.senderId
            : (useSelf ? selfSender.id : m.senderId),
        name: m.sender.isNotEmpty
            ? m.sender
            : (useSelf ? selfSender.name : m.sender),
        url: m.senderAvatar.isNotEmpty
            ? m.senderAvatar
            : (useSelf ? selfSender.url : m.senderAvatar),
      );
      final avatar = _senders.putIfAbsent(
        key,
        () => _HistoryAvatar(_repaint, key, configuration),
      );
      avatar.used = true;
      avatar.fallback.layout(
        key.id,
        key.name,
        TgDesktopChatMetrics.avatarSize,
        environment,
        desktop: true,
      );
      _visible.add((
        avatar,
        Rect.fromLTWH(
          TgDesktopChatMetrics.avatarLeft,
          slot.top,
          TgDesktopChatMetrics.avatarSize,
          TgDesktopChatMetrics.avatarSize,
        ),
        m,
      ));
    }
    _senders.removeWhere((_, avatar) {
      if (avatar.used) {
        avatar.used = false;
        return false;
      }
      avatar.dispose();
      return true;
    });
  }

  /// 倒序扫描可见行。组尾离开视口时，由贴住底边的那条消息接替。
  Iterable<_AvatarSlot> _slots(
    RenderSliverList sliver,
    HistoryRows rows,
    bool group, {
    bool alignLeftWide = false,
  }) sync* {
    final extent = sliver.geometry!.paintExtent;
    final width = sliver.constraints.crossAxisExtent;
    if (extent <= 0 || (!group && !(alignLeftWide && width >= TgDesktopChatMetrics.wideThreshold))) {
      return;
    }
    const size = TgDesktopChatMetrics.avatarSize;
    const margin = TgDesktopChatMetrics.messageBottom;
    for (
      var child = sliver.firstChild;
      child != null;
      child = sliver.childAfter(child)
    ) {
      final bottom = extent - sliver.childMainAxisPosition(child);
      if (bottom <= 0) break;
      final top = bottom - child.size.height;
      if (top >= extent) continue;
      final index = sliver.indexOf(child);
      if (index >= rows.length || rows[index].isDate) continue;
      final row = rows[index];
      final message = rows.messageAt(row);
      if (!TgDesktopChatMetrics.usesAvatar(
        width,
        group: group,
        outgoing: message.outgoing,
        alignLeftWide: alignLeftWide,
      )) {
        continue;
      }
      if (bottom < extent &&
          rows.joinsNeighbor(row, -1, group: group, desktop: true)) {
        continue;
      }
      final ideal = math.min(bottom, extent) - margin - size;
      final groupTop = _groupTop(sliver, rows, group, child, row, top, ideal);
      yield (message: message, top: math.max(ideal, groupTop));
    }
  }

  /// 只向上查到足以容纳头像的位置，不遍历整组。
  double _groupTop(
    RenderSliverList sliver,
    HistoryRows rows,
    bool group,
    RenderBox child,
    HistoryRow row,
    double top,
    double ideal,
  ) {
    var joins = rows.joinsNeighbor(row, 1, group: group, desktop: true);
    while (joins && top > ideal) {
      final previous = sliver.childAfter(child);
      if (previous == null) break;
      child = previous;
      top -= child.size.height;
      joins = rows.joinsNeighbor(
        rows[sliver.indexOf(child)],
        1,
        group: group,
        desktop: true,
      );
    }
    return top + TgDesktopChatMetrics.messageTop(joins);
  }

  void paint(Canvas canvas, Offset offset) {
    for (final (avatar, rect, _) in _visible) {
      final actual = rect.shift(offset);
      if (!avatar.image.paint(canvas, actual, oval: true)) {
        avatar.fallback.paint(canvas, actual, _paint);
      }
    }
  }

  void clear() {
    for (final avatar in _senders.values) {
      avatar.dispose();
    }
    _senders.clear();
    _visible.clear();
  }
}

class _HistoryAvatar {
  _HistoryAvatar(
    VoidCallback repaint,
    HistoryAvatarSender sender,
    ImageConfiguration configuration,
  ) : image = TgCellImage(repaint) {
    image.bind(
      peerAvatarImage(
        sender.url,
        TgDesktopChatMetrics.avatarSize,
        configuration.devicePixelRatio ?? 1,
      ),
      configuration,
    );
  }

  final TgCellImage image;
  final fallback = AvatarLayout();
  bool used = false;

  void dispose() {
    image.unbind();
    fallback.dispose();
  }
}
