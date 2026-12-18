import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/button.dart';
import '../../../ui/motion.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../../../ui/toast.dart';
import '../../profile/qr_modules.dart';

/// 点击资料卡中的二维码图标后弹出 Telegram 风格居中用户分享二维码弹窗。
Future<void> showSenderQrDialog(
  BuildContext context, {
  required CoreClient client,
  required Strings strings,
  required String userId,
  required String displayName,
  required String avatarUrl,
}) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: strings('showQrCode'),
    barrierColor: const Color(0x66000000),
    transitionDuration: TgMotion.of(context, TgMotion.modal),
    pageBuilder: (_, _, _) => _SenderQrDialog(
      client: client,
      strings: strings,
      userId: userId,
      displayName: displayName,
      avatarUrl: avatarUrl,
    ),
    transitionBuilder: (_, animation, _, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: TgMotion.desktopEaseOut,
        reverseCurve: TgMotion.easeIn,
      );
      return FadeTransition(
        opacity: curve,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curve),
          child: child,
        ),
      );
    },
  );
}

class _SenderQrDialog extends StatefulWidget {
  const _SenderQrDialog({
    required this.client,
    required this.strings,
    required this.userId,
    required this.displayName,
    required this.avatarUrl,
  });

  final CoreClient client;
  final Strings strings;
  final String userId;
  final String displayName;
  final String avatarUrl;

  @override
  State<_SenderQrDialog> createState() => _SenderQrDialogState();
}

class _SenderQrDialogState extends State<_SenderQrDialog> {
  String? _url;
  QrModules? _modules;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.client.request('createShare', {
        'chatId': widget.userId,
        'chatType': 1,
        'chatName': widget.displayName,
      });
      final url = (res['url'] as String?)?.trim() ?? '';
      if (Uri.tryParse(url)?.scheme != 'https' || url.length > 1200) {
        throw ClientError('protocol', widget.strings('qrLoadFailed'));
      }
      if (!mounted) return;
      setState(() {
        _url = url;
        _modules = QrModules(url);
        _loading = false;
      });
    } on ClientError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = widget.strings('qrLoadFailed');
        _loading = false;
      });
    }
  }

  Future<void> _copyLink() async {
    final url = _url;
    if (url == null || url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) showTgToast(context, widget.strings('copied'));
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    final dark = p.brightness == Brightness.dark;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context),
      },
      child: Focus(
        autofocus: true,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: dark
                    ? const Color(0x28ffffff)
                    : const Color(0x14000000),
                width: 0.75,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x55000000),
                  blurRadius: 28,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: SizedBox(
              width: 312,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s('showQrCode'),
                            style: tgDesktopText(
                              16,
                              p.primaryText,
                              semibold: true,
                            ),
                          ),
                        ),
                        SizedBox.square(
                          dimension: 32,
                          child: TgButton(
                            label: s('close'),
                            radius: 16,
                            padding: EdgeInsets.zero,
                            onPressed: () => Navigator.pop(context),
                            child: Center(
                              child: TgIcon(
                                'miniplayer_close',
                                size: 18,
                                color: p.secondaryText,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xffffffff),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: SizedBox.square(
                        dimension: 224,
                        child: Center(
                          child: _loading
                              ? TgProgress(color: p.accentText)
                              : _modules != null
                              ? Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    CustomPaint(
                                      size: const Size.square(216),
                                      painter: _SenderQrPainter(
                                        _modules!,
                                        p.accentText,
                                      ),
                                    ),
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: const Color(0xffffffff),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: const Color(0xffffffff),
                                          width: 3,
                                        ),
                                      ),
                                      child: TgAvatar(
                                        id: widget.userId,
                                        name: widget.displayName,
                                        url: widget.avatarUrl,
                                        size: 38,
                                      ),
                                    ),
                                  ],
                                )
                              : Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _error ?? s('qrLoadFailed'),
                                        textAlign: TextAlign.center,
                                        style: tgDesktopText(
                                          13,
                                          const Color(0xff555555),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      TgButton(
                                        label: s('retry'),
                                        radius: 8,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 6,
                                        ),
                                        onPressed: _load,
                                        child: Text(
                                          s('retry'),
                                          style: tgDesktopText(
                                            13,
                                            p.accentText,
                                            semibold: true,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tgDesktopText(15, p.primaryText, semibold: true),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.userId,
                      style: tgDesktopText(12.5, p.secondaryText),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (_url != null)
                          TgButton(
                            label: s('copyLink'),
                            radius: 8,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            onPressed: _copyLink,
                            child: Text(
                              s('copyLink'),
                              style: tgDesktopText(
                                13.5,
                                p.accentText,
                                semibold: true,
                              ),
                            ),
                          ),
                        const SizedBox(width: 6),
                        TgButton(
                          label: s('close'),
                          radius: 8,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          onPressed: () => Navigator.pop(context),
                          child: Text(
                            s('close'),
                            style: tgDesktopText(
                              13.5,
                              p.secondaryText,
                              semibold: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SenderQrPainter extends CustomPainter {
  const _SenderQrPainter(this.modules, this.color);

  final QrModules modules;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..isAntiAlias = true
      ..color = color;
    modules.paint(canvas, Offset.zero & size, paint, 1.0);
  }

  @override
  bool shouldRepaint(_SenderQrPainter oldDelegate) =>
      oldDelegate.modules != modules || oldDelegate.color != color;
}
