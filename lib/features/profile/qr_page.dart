import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/glass/glass_action.dart';
import '../../ui/glass/glass_sampling.dart';
import '../../ui/progress.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import 'qr_art.dart';
import 'qr_export.dart';
import 'scan_page.dart';
import 'subpage.dart';

part 'qr_scene.dart';
part 'qr_motion.dart';

/// 从资料抬头或邀请面板打开同一个自绘二维码场景。
Future<void> openProfileQr(
  BuildContext context,
  AppController app,
  Strings strings,
  Map<String, dynamic> user,
  VoidCallback onContactAdded,
) => openProfilePage<void>(
  context,
  app,
  (_) => _ProfileQrPage(
    app: app,
    strings: strings,
    name: user['name'] as String,
    onContactAdded: onContactAdded,
  ),
  // 平板和桌面沿用普通页面转场，不把整个窗口当作手机屏幕上推。
  motion: _qrUsesPhoneReveal(context)
      ? const (
          enter: qrIntroDuration,
          exit: Duration(milliseconds: 200),
          build: _qrReveal,
        )
      : null,
);

class _ProfileQrPage extends StatefulWidget {
  const _ProfileQrPage({
    required this.app,
    required this.onContactAdded,
    required this.strings,
    required this.name,
  });
  final AppController app;
  final VoidCallback onContactAdded;
  final Strings strings;
  final String name;

  @override
  State<_ProfileQrPage> createState() => _ProfileQrPageState();
}

class _ProfileQrPageState extends State<_ProfileQrPage>
    with TickerProviderStateMixin {
  late final _introMotion =
      AnimationController(vsync: this, duration: qrIntroDuration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _art?.finishIntro();
        });
  late final _planeMotion = AnimationController(vsync: this);
  late Future<(String, LottieComposition)> _data = _load();
  QrArtwork? _art;
  String? _renderedLink;
  bool _exporting = false;
  final _shareKey = GlobalKey(), _saveKey = GlobalKey();

  Future<(String, LottieComposition)> _load() async {
    final data = await widget.app.client!.request('createShare');
    final url = data['url'] as String? ?? '';
    if (Uri.tryParse(url)?.scheme != 'https' || url.length > 1200) {
      throw ClientError('protocol', widget.strings('qrLoadFailed'));
    }
    return (url, await loadQrPlane());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) _introMotion.value = 1;
    if (!TickerMode.valuesOf(context).enabled || reduced) {
      _planeMotion.stop();
    } else if (_planeMotion.duration != null && !_planeMotion.isAnimating) {
      _planeMotion.repeat();
    }
  }

  @override
  void dispose() {
    _introMotion.dispose();
    _planeMotion.dispose();
    _art?.dispose();
    super.dispose();
  }

  QrArtwork? _artwork(
    (String, LottieComposition)? data,
    Brightness brightness,
  ) {
    if (data == null) return null;
    if (_renderedLink != data.$1 ||
        _art?.brightness != brightness ||
        _art?.name != widget.name) {
      final isNew = _renderedLink != data.$1;
      _renderedLink = data.$1;
      _art?.dispose();
      _art = QrArtwork(
        link: data.$1,
        name: widget.name,
        brightness: brightness,
        plane: data.$2,
      );
      if (isNew) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _planeMotion.duration = data.$2.duration;
          if (MediaQuery.disableAnimationsOf(context)) {
            _introMotion.value = 1;
          } else {
            final route = ModalRoute.of(context)?.animation;
            _introMotion.forward(
              from:
                  _qrUsesPhoneReveal(context) &&
                      route?.status == AnimationStatus.forward
                  ? route!.value
                  : 0,
            );
            if (TickerMode.valuesOf(context).enabled) _planeMotion.repeat();
          }
        });
      }
    }
    return _art;
  }

  Future<void> _export(
    QrArtwork art,
    Size size,
    Rect card, {
    required bool save,
  }) async {
    if (_exporting) return;
    final box =
        (save ? _saveKey : _shareKey).currentContext!.findRenderObject()!
            as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    final direction = Directionality.of(context);
    setState(() => _exporting = true);
    try {
      final png = await renderQrPng(art, size, direction, card: card);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (save) {
        final saved = await saveProfileQr(png, origin);
        if (mounted && saved) {
          await noticeTg(context, widget.strings, widget.strings('qrSaved'));
        }
      } else {
        await shareProfileQr(png, origin);
      }
    } catch (_) {
      if (mounted) {
        await noticeTg(
          context,
          widget.strings,
          widget.strings(save ? 'qrSaveFailed' : 'shareFailure'),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = TgTheme.of(context).brightness;
    return FutureBuilder(
      future: _data,
      builder: (context, snapshot) => _QrScene(
        s: widget.strings,
        name: widget.name,
        brightness: brightness,
        art: _artwork(snapshot.data, brightness),
        hasError: snapshot.hasError,
        introMotion: _introMotion,
        planeMotion: _planeMotion,
        exporting: _exporting,
        shareKey: _shareKey,
        saveKey: _saveKey,
        onRetry: () => setState(() => _data = _load()),
        onScan: () => openProfilePage<void>(
          context,
          widget.app,
          (_) => ProfileScanPage(
            client: widget.app.client!,
            strings: widget.strings,
            onAdded: widget.onContactAdded,
          ),
        ),
        onExport: _export,
      ),
    );
  }
}
