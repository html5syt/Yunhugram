import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:qr/qr.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/bar.dart';
import '../../ui/dialogs.dart';
import '../../ui/load_state.dart';
import '../../ui/theme.dart';
import 'scan_page.dart';
import 'subpage.dart';

/// 二维码编码的是本人云湖分享链接，不包含登录信息。
class ProfileQrPage extends StatefulWidget {
  const ProfileQrPage({
    required this.app,
    required this.onContactAdded,
    required this.strings,
    required this.user,
    super.key,
  });
  final AppController app;
  final VoidCallback onContactAdded;
  final Strings strings;
  final Map<String, dynamic> user;

  @override
  State<ProfileQrPage> createState() => _ProfileQrPageState();
}

class _ProfileQrPageState extends State<ProfileQrPage> {
  late Future<(String, QrImage)> _data = _load();

  Future<(String, QrImage)> _load() async {
    final data = await widget.app.client!.request('createShare');
    final url = data['url'] as String? ?? '';
    if (Uri.tryParse(url)?.scheme != 'https' || url.length > 1200) {
      throw ClientError('protocol', widget.strings('shareFailure'));
    }
    return (
      url,
      QrImage(
        QrCode.fromData(data: url, errorCorrectLevel: QrErrorCorrectLevel.M),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final name = widget.user['name'] as String;
    final palette = TgTheme.of(context);
    return ProfileSubpage(
      title: s('profileQr'),
      strings: s,
      actions: [
        TgBarButton(
          'msg_qr_scan',
          label: s('qr'),
          onTap: () => openProfilePage<void>(
            context,
            widget.app,
            (_) => ProfileScanPage(
              client: widget.app.client!,
              strings: s,
              onAdded: widget.onContactAdded,
            ),
          ),
        ),
      ],
      body: FutureBuilder(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          final error = snapshot.error;
          return LoadState(
            strings: s,
            loading: snapshot.connectionState != ConnectionState.done,
            error: error is ClientError
                ? error.message
                : (error == null ? null : s('shareFailure')),
            emptyLabel: 'shareFailure',
            isEmpty: data == null,
            onRetry: () => setState(() {
              _data = _load();
            }),
            palette: palette,
            child: data == null
                ? const SizedBox.shrink()
                : ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 24,
                    ),
                    children: [
                      Center(
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 296),
                          decoration: BoxDecoration(
                            color: palette.surface,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          padding: const EdgeInsets.fromLTRB(18, 18, 18, 22),
                          child: Column(
                            children: [
                              TgAvatar(
                                id: widget.user['id'] as String,
                                name: name,
                                url: widget.user['avatarUrl'] as String,
                                size: 64,
                              ),
                              const SizedBox(height: 10),
                              Semantics(
                                label: s('profileQr'),
                                image: true,
                                child: AspectRatio(
                                  aspectRatio: 1,
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: _QrPainter(data.$2),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tg.text(
                                  20,
                                  weight: FontWeight.w500,
                                  color: palette.primaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: TgTextButton(
                          s('copyProfileLink'),
                          filled: true,
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: data.$1),
                            );
                            if (context.mounted) {
                              await noticeTg(context, s, s('inviteCopied'));
                            }
                          },
                        ),
                      ),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

/// 保留四格留白与标准黑白对比，按设备像素对齐所有码点。
class _QrPainter extends CustomPainter {
  const _QrPainter(this.image);
  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / (image.moduleCount + 8);
    final ink = Paint()
      ..color = const Color(0xff000000)
      ..isAntiAlias = false;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xffffffff),
    );
    for (var row = 0; row < image.moduleCount; row++) {
      for (var col = 0; col < image.moduleCount; col++) {
        if (image.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTRB(
              (col + 4) * unit,
              (row + 4) * unit,
              (col + 5) * unit,
              (row + 5) * unit,
            ),
            ink,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.image != image;
}
