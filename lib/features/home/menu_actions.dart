import 'package:flutter/widgets.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/menu.dart';

/// 按当前页面提供聊天、联系人或账号操作。
Future<String?> chooseHomeMenu(
  BuildContext anchor,
  int tab,
  bool sortName,
  Strings s,
) => showTgMenu(
  anchor,
  tab == 4
      ? [TgMenuItem('logout', s('logout'), 'msg_leave', desktopIcon: 'leave')]
      : tab == 1
      ? [
          TgMenuItem(
            'sort',
            s(sortName ? 'sortDefault' : 'sortName'),
            sortName ? 'msg_contacts_time' : 'msg_contacts_name',
          ),
          TgMenuItem(
            'refresh',
            s('refresh'),
            'msg_retry',
            desktopIcon: 'reload',
          ),
        ]
      : [
          TgMenuItem(
            'addContact',
            s('addContact'),
            'msg_contact_add',
            desktopIcon: 'groups_create',
          ),
          TgMenuItem(
            'createGroup',
            s('createGroup'),
            'msg_groups',
            desktopIcon: 'groups_create',
          ),
          TgMenuItem(
            'addGroup',
            s('addGroup'),
            'msg_contact_add',
            desktopIcon: 'groups_create',
          ),
          TgMenuItem(
            'createBot',
            s('createBot'),
            'msg_addbot',
            desktopIcon: 'bot_add',
          ),
          TgMenuItem(
            'refresh',
            s('refresh'),
            'msg_retry',
            desktopIcon: 'reload',
          ),
        ],
  label: s('more'),
  dimColor: tab == 0 ? const Color(0x08000000) : const Color(0x00000000),
);
