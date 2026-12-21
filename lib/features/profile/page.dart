import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, PlatformException;
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:vector_graphics/vector_graphics.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/detail_row.dart';
import '../../ui/avatar.dart';
import '../../ui/theme/theme.dart';
import '../messages/attachment_kind.dart';
import '../messages/media/page.dart';
import 'birthday.dart';
import 'bot_console.dart';
import 'edit_page.dart';
import 'heading.dart';
import 'scroll_heading.dart';
import 'phone_page.dart';
import 'photo_icon.dart';
import 'subpage.dart';
import '../../ui/toast.dart';

part 'profile_actions.dart';

/// 仅在资料标签首次打开时读取资料；切换标签保留当前滚动位置。
class ProfileView extends StatefulWidget {
  const ProfileView({
    required this.app,
    required this.strings,
    required this.active,
    required this.bottomPadding,
    required this.onAddContact,
    required this.onSettings,
    required this.onContactsChanged,
    this.toolbar,
    this.toolbarBuilder,
    this.onOpenQr,
    super.key,
  });
  final AppController app;
  final Strings strings;
  final bool active;
  final double bottomPadding;
  final VoidCallback onAddContact, onContactsChanged, onSettings;
  final Widget? toolbar;
  final Widget Function(BuildContext context, Color iconColor)? toolbarBuilder;
  final VoidCallback? onOpenQr;

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  final _scroll = ScrollController();
  Map<String, dynamic>? _details, _stats;
  String? _error;
  bool _loading = false, _photoBusy = false, _photoUploading = false;
  int _photoPlay = 0;
  AppController get _app => widget.app;
  Strings get s => widget.strings;
  late final CoreClient _client = _app.client!;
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
        name: (_user['name'] as String?) ?? '',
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
      setState(() => _photoUploading = true);
      final result = await _client.request('setProfilePhoto', {
        'path': file.path,
      });
      _app.applyProfileUser(result['user'] as Map<String, dynamic>, generation);
    } on ClientError catch (error) {
      if (mounted) showTgToast(context, error.message, error: true);
    } on PlatformException {
      if (mounted) showTgToast(context, s('photoOpenFailed'), error: true);
    } finally {
      if (mounted) {
        setState(() {
          _photoBusy = false;
          _photoUploading = false;
        });
      }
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
    final hasToolbar = widget.toolbar != null || widget.toolbarBuilder != null;
    final rows = <Widget>[
      if (!hasToolbar)
        ProfileHeading(user: _user, strings: s)
      else
        const ProfileHeadingSpace(),
      _ProfileActions(
        photo: s('setProfilePhoto'),
        edit: s('profile'),
        settings: s('settings'),
        photoIcon: ProfilePhotoIcon(
          play: _photoPlay,
          uploading: _photoUploading,
        ),
        onPhoto: _photoBusy ? null : _photo,
        onEdit: _loading ? null : _edit,
        onSettings: widget.onSettings,
      ),
      _ProfileCard(
        children: [
          TgDetailRow(
            title: phone.isEmpty ? s('phoneNotBound') : phone,
            subtitle: s(phone.isEmpty ? 'bindProfilePhone' : 'phone'),
            divider: true,
            onTap: () => _phone(phone),
          ),
          if (widget.onOpenQr != null)
            TgDetailRow(
              title: (_user['id'] as String?) ?? '',
              subtitle: s('cloudId'),
              divider: true,
              trailing: SizedBox.square(
                dimension: 36,
                child: TgButton(
                  key: const ValueKey('profile_qr'),
                  label: s('profileQr'),
                  radius: 18,
                  padding: EdgeInsets.zero,
                  onPressed: widget.onOpenQr,
                  child: Center(
                    child: TgIcon(
                      'msg_qrcode',
                      size: 20,
                      color: palette.accentText,
                    ),
                  ),
                ),
              ),
              onTap: () async {
                final id = (_user['id'] as String?) ?? '';
                if (id.isEmpty) return;
                await Clipboard.setData(ClipboardData(text: id));
                if (context.mounted) showTgToast(context, s('copied'));
              },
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
                    showTgToast(context, error.message, error: true);
                  }
                }
              },
              accent: _birthday == 0,
            ),
        ],
      ),
      if (stats.any((item) => item.$2 is num))
        _ProfileCard(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  for (final (label, value) in stats)
                    if (value is num)
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${format.format(value)}\n',
                                style: Tg.text(18, color: palette.primaryText),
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
          ],
        ),
      if (_error case final error?)
        TgDetailRow(title: error, subtitle: s('retry'), onTap: _load),
      _ProfileCard(
        children: [
          TgDetailRow(
            title: s('addContact'),
            leading: TgIcon('msg_contact_add', color: iconColor),
            trailing: arrow,
            divider: true,
            onTap: widget.onAddContact,
          ),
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
                avatar: (_user['avatarUrl'] as String?) ?? '',
                onChanged: widget.onContactsChanged,
              ),
            ),
          ),
        ],
      ),
    ];
    final list = ColoredBox(
      color: palette.groupedSurface,
      child: CustomScrollView(
        key: const PageStorageKey('self_profile'),
        controller: _scroll,
        slivers: [
          SliverList.list(children: rows),
          if (!hasToolbar)
            SliverToBoxAdapter(child: SizedBox(height: widget.bottomPadding))
          else
            ProfileHeadingFooter(minimum: widget.bottomPadding),
        ],
      ),
    );
    if (!hasToolbar) return list;
    final avatarUrl = (_user['avatarUrl'] as String?) ?? '';
    final avatarUri = avatarUrl.isEmpty
        ? null
        : Uri.tryParse(TgAvatar.resolveUrl(avatarUrl));
    return ProfileScrollHeading(
      user: _user,
      enableHero: false,
      strings: s,
      scroll: _scroll,
      toolbar: widget.toolbar,
      toolbarBuilder: widget.toolbarBuilder == null
          ? null
          : (ctx, color, _) => widget.toolbarBuilder!(ctx, color),
      onExpandedAvatarTap: avatarUri == null
          ? null
          : () => openChatMedia(
              context,
              s,
              (
                kind: ChatAttachmentKind.image,
                uri: avatarUri,
                name: (_user['name'] as String?) ?? '',
                seconds: 0,
                bytes: 0,
                aspect: 1.0,
              ),
            ),
      child: list,
    );
  }
}
