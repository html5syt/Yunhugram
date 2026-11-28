import 'package:flutter/widgets.dart';
import '../../l10n/strings.dart';
import '../../ui/menu.dart';

/// 按当前页面提供聊天、联系人或账号操作。
Future<String?> chooseHomeMenu(
  BuildContext anchor,
  int tab,
  bool sortName,
  Strings s,
) => showTgMenu(
  anchor,
  tab == 4
      ? [TgMenuItem('logout', s('logout'), 'msg_leave')]
      : tab == 1
      ? [
          TgMenuItem(
            'sort',
            s(sortName ? 'sortDefault' : 'sortName'),
            sortName ? 'msg_contacts_time' : 'msg_contacts_name',
          ),
          TgMenuItem('refresh', s('refresh'), 'msg_retry'),
        ]
      : [
          TgMenuItem('newChat', s('newChat'), 'msg_contacts'),
          TgMenuItem('createBot', s('createBot'), 'msg_addbot'),
          TgMenuItem('refresh', s('refresh'), 'msg_retry'),
        ],
  label: s('more'),
);
