import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/detail_row.dart';
import '../../ui/dialogs.dart';
import '../../ui/progress.dart';
import '../../ui/section_row.dart';
import '../../ui/theme.dart';
import '../contacts/invitations.dart';
import 'activity_page.dart';
import 'birthday.dart';
import 'bot_console.dart';
import 'edit_page.dart';
import 'heading.dart';
import 'phone_page.dart';
import 'photo_icon.dart';
import 'qr_page.dart';
import 'subpage.dart';

/// 仅在资料标签首次打开时读取资料；切换标签保留当前滚动位置。
class ProfileView extends StatefulWidget {
  const ProfileView({
    required this.app,
    required this.strings,
    required this.active,
    required this.bottomPadding,
    required this.onAddContact,
    required this.onContactsChanged,
    this.toolbar,
    super.key,
  });
  final AppController app;
  final Strings strings;
  final bool active;
  final double bottomPadding;
  final VoidCallback onAddContact, onContactsChanged;
  final Widget? toolbar;

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  final _scroll = ScrollController();
  Map<String, dynamic>? _details, _stats;
  String? _error;
  bool _loading = false, _photoBusy = false;
  int _photoPlay = 0;
  AppController get _app => widget.app;
  Strings get s => widget.strings;
  CoreClient get _client => _app.client!;
  Map<String, dynamic> get _user => _app.user!;
  int get _birthday => (_details?['birthday'] as num?)?.toInt() ?? 0;
  String get _intro => _details?['introduction'] as String? ?? '';

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(covariant ProfileView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active && _details == null) _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<bool> _load() async {
    if (_loading) return false;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _client.request('getProfile');
      if (!mounted) return false;
      setState(() {
        _details = result['details'] as Map<String, dynamic>? ?? const {};
        _stats = result['stats'] as Map<String, dynamic>?;
      });
      return true;
    } on ClientError catch (error) {
      if (mounted) setState(() => _error = error.message);
      return false;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save(Map<String, dynamic> patch) async {
    final generation = _app.generation;
    final result = await _client.request('saveProfile', patch);
    if (result['user'] case final Map<String, dynamic> user) {
      _app.applyProfileUser(user, generation);
    }
    if (result['details'] case final Map<String, dynamic> details
        when mounted) {
      setState(() => _details = details);
    }
  }

  Future<void> _edit() async {
    if (_details == null && !await _load()) return;
    if (!mounted || !widget.active) return;
    await openProfilePage<void>(
      context,
      _app,
      (_) => EditProfilePage(
        strings: s,
        name: _user['name'] as String,
        introduction: _intro,
        birthday: _birthday,
        onSave: _save,
      ),
    );
  }

  Future<void> _photo() async {
    final generation = _app.generation;
    setState(() {
      _photoBusy = true;
      _photoPlay++;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'JPG, PNG, WebP',
            extensions: ['jpg', 'jpeg', 'png', 'webp'],
            mimeTypes: ['image/jpeg', 'image/png', 'image/webp'],
            uniformTypeIdentifiers: [
              'public.jpeg',
              'public.png',
              'org.webmproject.webp',
            ],
          ),
        ],
      );
      if (file == null || !mounted) return;
      final result = await _client.request('setProfilePhoto', {
        'path': file.path,
      });
      _app.applyProfileUser(result['user'] as Map<String, dynamic>, generation);
    } on ClientError catch (error) {
      if (mounted) await noticeTg(context, s, error.message);
    } on PlatformException {
      if (mounted) await noticeTg(context, s, s('photoOpenFailed'));
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _phone(String value) async {
    final generation = _app.generation;
    await openProfilePage<void>(
      context,
      _app,
      (_) => ProfilePhonePage(
        client: _client,
        strings: s,
        phone: value,
        onSaved: (user) => _app.applyProfileUser(user, generation),
      ),
    );
  }

  Future<void> _invite() => showTgPanel<void>(
    context,
    (panel) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final target in InviteTarget.values)
          TgTextButton(
            s(target == InviteTarget.wechat ? 'inviteWechat' : 'inviteQQ'),
            onPressed: () {
              Navigator.pop(panel);
              inviteFriend(context, _client, target, s);
            },
          ),
        TgTextButton(
          s('profileQr'),
          onPressed: () {
            Navigator.pop(panel);
            openProfileQr(context, _app, s, _user, widget.onContactsChanged);
          },
        ),
      ],
    ),
    label: s('profileInvite'),
  );

  void _openActivity(ProfileActivity activity) => openProfilePage<void>(
    context,
    _app,
    (_) => ProfileActivityPage(app: _app, strings: s, activity: activity),
  );

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final phone = _user['phone'] as String? ?? '';
    final arrow = TgIcon(
      'msg_arrowright',
      size: 20,
      color: palette.secondaryText,
    );
    final iconColor = palette.bar.icon;
    final format = NumberFormat.decimalPattern(s.locale.languageCode);
    final stats = [
      (s('continuousOnline'), _stats?['continuousOnlineDay']),
      (s('onlineDays'), _stats?['onlineDay']),
      (s('accountCoins'), _user['coin']),
    ];
    final toolbar = widget.toolbar;
    final list = ColoredBox(
      color: palette.groupedSurface,
      child: ListView(
        key: const PageStorageKey('self_profile'),
        controller: _scroll,
        padding: EdgeInsets.only(bottom: widget.bottomPadding),
        children: [
          if (toolbar == null)
            ProfileHeading(user: _user, strings: s)
          else
            const SizedBox(
              height: Tg.barHeight + ProfileHeading.expandedHeight,
            ),
          if (stats.any((item) => item.$2 is num))
            ColoredBox(
              color: palette.surface,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 3, 16, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final (label, value) in stats)
                      if (value is num)
                        Flexible(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${format.format(value)}\n',
                                  style: Tg.text(
                                    18,
                                    color: palette.primaryText,
                                  ),
                                ),
                                TextSpan(
                                  text: label,
                                  style: Tg.text(
                                    13,
                                    color: palette.secondaryText,
                                  ),
                                ),
                              ],
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                  ],
                ),
              ),
            ),
          TgDetailRow(
            title: s('setProfilePhoto'),
            accent: true,
            leading: ProfilePhotoIcon(play: _photoPlay),
            trailing: _photoBusy ? const TgProgress() : null,
            onTap: _photoBusy ? null : _photo,
          ),
          TgSectionRow(title: s('profileInfo')),
          TgDetailRow(
            title: phone.isEmpty ? s('phoneNotBound') : phone,
            subtitle: s(
              phone.isEmpty ? 'bindProfilePhone' : 'changeProfilePhone',
            ),
            divider: true,
            onTap: () => _phone(phone),
          ),
          if (_intro.isNotEmpty)
            TgDetailRow(
              title: _intro,
              subtitle: s('profileBio'),
              divider: true,
              onTap: _edit,
            ),
          if (_details != null)
            TgDetailRow(
              title: _birthday == 0
                  ? s('addBirthday')
                  : profileBirthdayLabel(_birthday, s),
              subtitle: _birthday == 0 ? null : s('birthday'),
              onTap: () async {
                final value = await pickProfileBirthday(context, s, _birthday);
                if (!mounted || value == null || value == _birthday) return;
                try {
                  await _save({'birthday': value});
                } on ClientError catch (error) {
                  if (context.mounted) {
                    await noticeTg(context, s, error.message);
                  }
                }
              },
              accent: _birthday == 0,
            ),
          if (_error case final error?)
            TgDetailRow(title: error, subtitle: s('retry'), onTap: _load),
          TgSectionRow(title: s('profileActivities')),
          TgDetailRow(
            title: s('membership'),
            subtitle: s('membershipHint'),
            leading: TgIcon('msg_premium_prolfilestar', color: iconColor),
            onTap: () => _openActivity(ProfileActivity.membership),
            divider: true,
          ),
          TgDetailRow(
            title: s('coinStore'),
            subtitle: s('coinStoreHint'),
            leading: TgIcon('menu_shop', color: iconColor),
            onTap: () => _openActivity(ProfileActivity.coinStore),
            divider: true,
          ),
          TgDetailRow(
            title: s('profileInvite'),
            subtitle: s('profileInviteHint'),
            leading: TgIcon('msg_contact_add', color: iconColor),
            onTap: _invite,
            divider: true,
          ),
          TgDetailRow(
            title: s('taskCenter'),
            subtitle: s('taskCenterHint'),
            leading: TgIcon('menu_gift', color: iconColor),
            onTap: () => _openActivity(ProfileActivity.taskCenter),
          ),
          const SizedBox(height: 10),
          TgDetailRow(
            key: const ValueKey('edit_self_profile'),
            title: s('profile'),
            leading: TgIcon('group_edit_profile', color: iconColor),
            trailing: _loading ? const TgProgress() : arrow,
            onTap: _loading ? null : _edit,
            divider: true,
          ),
          TgDetailRow(
            title: s('addContact'),
            leading: TgIcon('msg_contact_add', color: iconColor),
            trailing: arrow,
            onTap: widget.onAddContact,
          ),
          const SizedBox(height: 10),
          TgDetailRow(
            title: s('botConsole'),
            leading: TgIcon('msg_addbot', color: iconColor),
            trailing: arrow,
            onTap: () => openProfilePage<void>(
              context,
              _app,
              (_) => OwnedBotsPage(
                app: _app,
                strings: s,
                avatar: _user['avatarUrl'] as String,
                onChanged: widget.onContactsChanged,
              ),
            ),
          ),
        ],
      ),
    );
    if (toolbar == null) return list;
    return Stack(
      children: [
        Positioned.fill(child: list),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: RepaintBoundary(
            child: ProfileHeading(user: _user, strings: s, scroll: _scroll),
          ),
        ),
        Positioned(left: 0, right: 0, top: 0, child: toolbar),
      ],
    );
  }
}
