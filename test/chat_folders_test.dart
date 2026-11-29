import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/features/home/folders/store.dart';
import 'package:yunhugram/features/home/models.dart';

void main() {
  Conversation row(int type, {int unread = 1, bool muted = false}) =>
      Conversation(
        peer: Peer(id: 'same-id', name: '会话', type: type),
        preview: '',
        sentAt: DateTime(2026),
        unread: unread,
        muted: muted,
      );

  test('显式规则优先，且同一编号的其他聊天类型不受影响', () {
    final folder = ChatFolder(
      id: '1',
      title: '群',
      types: [FolderChatType.groups],
      included: ['1:same-id'],
      excluded: ['3:same-id'],
      hideRead: true,
      hideMuted: true,
    );
    final private = row(1, unread: 0, muted: true), group = row(2);
    final rows = FolderRows([
      private,
      group,
      row(3),
      row(2, muted: true),
      row(2, unread: 0),
    ], folder);
    expect(rows.rows, [private, group]);
    expect(rows.unread, 1);
  });

  test('覆盖更新后重新打开正确账号的文件夹', () async {
    final root = await Directory.systemTemp.createTemp('yh-folders-test');
    addTearDown(() => root.delete(recursive: true));
    Future<ChatFolderStore> open(String id) async {
      final store = ChatFolderStore(id, directory: () async => root);
      addTearDown(store.dispose);
      await store.ready;
      return store;
    }

    final store = await open('a/b');
    ChatFolder folder(String title) =>
        ChatFolder(id: '1', title: title, types: [FolderChatType.groups]);
    await store.replace([folder('一')]);
    await store.replace([folder('二')]);
    expect((await open('a/b')).folders.single.title, '二');
    expect((await open('another')).folders, isEmpty);
  });
}
