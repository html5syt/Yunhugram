import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/detail_row.dart';
import '../../ui/dialogs.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import '../contacts/add_panel.dart';
import 'qr_image_reader.dart';
import 'scan_camera.dart';
import 'subpage.dart';

/// 扫码只读取分享对象；联系人申请须在共用的添加页面里确认。
class ProfileScanPage extends StatefulWidget {
  const ProfileScanPage({
    required this.client,
    required this.strings,
    required this.onAdded,
    super.key,
  });

  final CoreClient client;
  final Strings strings;
  final VoidCallback onAdded;

  @override
  State<ProfileScanPage> createState() => _ProfileScanPageState();
}

class _ProfileScanPageState extends State<ProfileScanPage> {
  final _hasCamera = Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  bool _busy = false, _paused = false;
  String? _message;
  Strings get s => widget.strings;

  Future<void> _scan(Future<String?> Function() read) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final code = await read();
      if (code == null || !mounted) return;
      setState(() => _paused = true);
      final result = await widget.client.request('resolveShare', {'url': code});
      if (!mounted) return;
      final added = await showTgPanel<bool>(
        context,
        (_) => AddContactPanel(
          client: widget.client,
          strings: s,
          target: (
            id: result['id'] as String,
            type: result['type'] as int,
            name: result['name'] as String,
          ),
        ),
        label: s('addContact'),
      );
      if (mounted && added == true) {
        widget.onAdded();
        setState(() => _message = s('added'));
      }
    } on ClientError catch (error) {
      if (mounted) {
        setState(
          () => _message = switch (error.kind) {
            'invalidShare' => s('scanInvalidShare'),
            'ownShare' => s('scanOwnShare'),
            _ => error.message,
          },
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _choose() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'PNG, JPG, WebP',
            extensions: ['png', 'jpg', 'jpeg', 'webp'],
            mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
            uniformTypeIdentifiers: [
              'public.png',
              'public.jpeg',
              'org.webmproject.webp',
            ],
          ),
        ],
      );
      if (file == null || !mounted) return null;
      final code = await readShareQr(file);
      if (code == null && mounted) setState(() => _message = s('scanNoQr'));
      return code;
    } catch (_) {
      if (mounted) setState(() => _message = s('scanReadFailed'));
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final controls = [
      if (_busy)
        const Padding(
          padding: EdgeInsets.all(12),
          child: Center(child: TgProgress()),
        ),
      if (_message case final text?)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: Tg.text(15, color: palette.primaryText),
          ),
        ),
      if (!_hasCamera)
        TgDetailRow(
          title: s('scanFromImage'),
          leading: TgIcon('qr_gallery', color: palette.bar.icon),
          onTap: _busy ? null : () => _scan(_choose),
        ),
      if (_hasCamera && _paused)
        TgTextButton(
          s('scanAgain'),
          onPressed: _busy
              ? null
              : () => setState(() {
                  _paused = false;
                  _message = null;
                }),
        ),
    ];
    return ProfileSubpage(
      title: s('qr'),
      strings: s,
      body: _hasCamera
          ? Column(
              children: [
                Expanded(
                  child: ColoredBox(
                    color: const Color(0xff000000),
                    child: ShareScanCamera(
                      active: !_busy && !_paused,
                      strings: s,
                      onPick: _busy ? null : () => _scan(_choose),
                      onDetect: (value) => _scan(() async => value),
                    ),
                  ),
                ),
                ...controls,
              ],
            )
          : ListView(children: controls),
    );
  }
}
