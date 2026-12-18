import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/bar.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import '../contacts/add_panel.dart';
import 'qr_image_reader.dart';
import 'scan_camera.dart';
import 'windows_camera.dart';

/// 扫码页对照 Telegram `CameraScanActivity.java`：全屏实景取景框，底部集成相册图片扫描与闪光灯/切镜头。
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
  final _useMobileScanner =
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  final _useWindowsCamera = Platform.isWindows;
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
    final active = !_busy && !_paused;
    final Widget cameraView;
    if (_useMobileScanner) {
      cameraView = ShareScanCamera(
        active: active,
        strings: s,
        onPick: _busy ? null : () => _scan(_choose),
        onDetect: (value) => _scan(() async => value),
      );
    } else if (_useWindowsCamera) {
      cameraView = WindowsScanCamera(
        active: active,
        strings: s,
        onPick: _busy ? null : () => _scan(_choose),
        onDetect: (value) => _scan(() async => value),
      );
    } else {
      cameraView = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              s('scanCameraUnavailable'),
              style: Tg.text(15, color: const Color(0xccffffff)),
            ),
            const SizedBox(height: 20),
            TgScanCircleButton(
              icon: 'qr_gallery',
              label: s('scanFromImage'),
              onTap: _busy ? null : () => _scan(_choose),
            ),
          ],
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        child: AnnotatedRegion(
          value: TgTheme.barsOn(const Color(0xff000000)),
          child: ColoredBox(
            color: const Color(0xff000000),
            child: Stack(
              fit: StackFit.expand,
              children: [
                cameraView,
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: SizedBox(
                      height: Tg.barHeight,
                      child: Row(
                        children: [
                          const SizedBox(width: 8),
                          DecoratedBox(
                            decoration: const BoxDecoration(
                              color: Color(0x44000000),
                              shape: BoxShape.circle,
                            ),
                            child: TgBarButton(
                              'ic_ab_back',
                              label: s('back'),
                              iconColor: const Color(0xffffffff),
                              onTap: () => Navigator.maybePop(context),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              s('scanQrTitle'),
                              textAlign: TextAlign.center,
                              style: Tg.text(
                                18,
                                color: const Color(0xffffffff),
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 56),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_busy || _message != null || _paused)
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: 24,
                    child: SafeArea(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_busy)
                            const Padding(
                              padding: EdgeInsets.only(bottom: 10),
                              child: TgProgress(color: Color(0xffffffff)),
                            ),
                          if (_message case final text?)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: const Color(0xcc18202a),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                  child: Text(
                                    text,
                                    textAlign: TextAlign.center,
                                    style: Tg.text(
                                      14,
                                      color: const Color(0xffffffff),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_paused)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xeeffffff),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: TgButton(
                                label: s('scanAgain'),
                                radius: 20,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 10,
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => setState(() {
                                        _paused = false;
                                        _message = null;
                                      }),
                                child: Text(
                                  s('scanAgain'),
                                  style: Tg.text(
                                    14,
                                    color: const Color(0xff10141a),
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
