import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/glass_action.dart';
import '../../ui/glass_sampling.dart';
import '../../ui/progress.dart';
import '../../ui/theme.dart';
import 'qr_art.dart';
import 'qr_export.dart';
import 'scan_page.dart';
import 'subpage.dart';

part 'qr_scene.dart';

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
  motion: const (
    enter: Duration(milliseconds: 600),
    exit: Duration(milliseconds: 200),
    build: _qrReveal,
  ),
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
    with SingleTickerProviderStateMixin {
  late final _introMotion =
      AnimationController(vsync: this, duration: qrIntroDuration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _art?.finishIntro();
        });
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
  void dispose() {
    _introMotion.dispose();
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
          if (MediaQuery.disableAnimationsOf(context)) {
            _introMotion.value = 1;
          } else {
            _introMotion.forward(from: 0);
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

/// 原版二维码页的 64dp 揭幕与退场；普通资料页保留默认推入动画。
Widget _qrReveal(
  BuildContext context,
  Animation<double> animation,
  Animation<double> _,
  Widget child,
) => AnimatedBuilder(
  animation: animation,
  child: child,
  builder: (context, child) {
    final v = animation.value;
    if (v == 1) return child!;
    final close = animation.status == AnimationStatus.reverse;
    final u = 1 - v;
    final t = v * .86, z = .9, w = 2 * math.pi / .62, k = math.sqrt(1 - z * z);
    final spring =
        1 -
        math.exp(-z * w * t) *
            (math.cos(w * k * t) + z / k * math.sin(w * k * t));
    final tail = ((v - .85) / .15).clamp(0.0, 1.0);
    final x = close
        ? 1 - u * u
        : spring + (1 - spring) * tail * tail * (3 - 2 * tail);
    return Transform.translate(
      offset: Offset(0, 64 * (1 - x)),
      child: Opacity(opacity: (x / .35).clamp(0.0, 1.0), child: child),
    );
  },
);
