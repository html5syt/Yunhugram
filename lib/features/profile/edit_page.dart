import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/bar.dart';
import '../../ui/controls/detail_row.dart';
import '../../ui/controls/field.dart';
import '../../ui/progress.dart';
import '../../ui/controls/section_row.dart';
import '../../ui/theme/theme.dart';
import 'birthday.dart';
import 'subpage.dart';

typedef ProfileSave = Future<void> Function(Map<String, dynamic> patch);

/// 昵称、简介和生日依次保存；部分操作失败时只重试尚未成功的字段。
class EditProfilePage extends StatefulWidget {
  const EditProfilePage({
    required this.strings,
    required this.name,
    required this.introduction,
    required this.birthday,
    required this.onSave,
    super.key,
  });
  final Strings strings;
  final String name, introduction;
  final int birthday;
  final ProfileSave onSave;

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late final _name = TextEditingController(text: widget.name);
  late final _intro = TextEditingController(text: widget.introduction);
  late String _savedName = widget.name, _savedIntro = widget.introduction;
  late int _birthday = widget.birthday, _savedBirthday = widget.birthday;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _intro.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim(), intro = _intro.text.trim();
    if (name.isEmpty) {
      setState(() => _error = widget.strings('nicknameRequired'));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      if (name != _savedName) {
        await widget.onSave({'name': name});
        _savedName = name;
      }
      if (!mounted) return;
      if (intro != _savedIntro || _birthday != _savedBirthday) {
        await widget.onSave({
          if (intro != _savedIntro) 'introduction': intro,
          if (_birthday != _savedBirthday) 'birthday': _birthday,
        });
        _savedIntro = intro;
        _savedBirthday = _birthday;
      }
      if (mounted) Navigator.pop(context);
    } on ClientError catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    return PopScope(
      canPop: !_saving,
      child: ProfileSubpage(
        title: s('profile'),
        strings: s,
        actions: [
          if (_saving)
            const SizedBox(width: 48, child: Center(child: TgProgress()))
          else
            TgBarButton('ic_ab_done', label: s('saveProfile'), onTap: _save),
        ],
        body: ListView(
          children: [
            ColoredBox(
              color: palette.surface,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(23, 20, 23, 0),
                child: Column(
                  children: [
                    TgField(
                      controller: _name,
                      label: s('nickname'),
                      enabled: !_saving,
                    ),
                    TgField(
                      controller: _intro,
                      label: s('profileBio'),
                      enabled: !_saving,
                      maxLines: 4,
                    ),
                  ],
                ),
              ),
            ),
            TgSectionRow(title: s('profileInfo')),
            TgDetailRow(
              title: _birthday == 0
                  ? s('addBirthday')
                  : profileBirthdayLabel(_birthday, s),
              subtitle: _birthday == 0 ? null : s('birthday'),
              accent: true,
              onTap: _saving
                  ? null
                  : () async {
                      final value = await pickProfileBirthday(
                        context,
                        s,
                        _birthday,
                      );
                      if (mounted && value != null) {
                        setState(() => _birthday = value);
                      }
                    },
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.all(23),
                child: Text(
                  error,
                  style: Tg.text(15, color: palette.errorText),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
