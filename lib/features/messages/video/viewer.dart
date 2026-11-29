import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme.dart';
import 'controls.dart';

/// 在应用内全屏播放；没有可用播放器的平台交给系统打开。
Future<void> openChatVideo(BuildContext context, Strings s, Uri uri) async {
  if (!(Platform.isAndroid ||
      Platform.isIOS ||
      Platform.isWindows ||
      Platform.isMacOS)) {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        context.mounted) {
      await noticeTg(context, s, s('attachmentOpenFailed'));
    }
    return;
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  final theme = InheritedTheme.capture(from: context, to: navigator.context);
  await navigator.push<void>(
    PageRouteBuilder(
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      reverseTransitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) => theme.wrap(_VideoPage(uri, s)),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class _VideoPage extends StatefulWidget {
  const _VideoPage(this.uri, this.s);
  final Uri uri;
  final Strings s;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  late final _player = VideoPlayerController.networkUrl(widget.uri);
  bool _ready = false, _failed = false, _controls = true;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await _player.initialize();
      if (!mounted) return;
      setState(() => _ready = true);
      await _player.play();
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _toggleControls() => setState(() => _controls = !_controls);

  @override
  void dispose() {
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const white = Color(0xffffffff);
    final s = widget.s;
    return ColoredBox(
      color: const Color(0xff000000),
      child: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: switch ((_ready, _failed)) {
                (_, true) => Text(
                  s('attachmentOpenFailed'),
                  style: Tg.text(16, color: white),
                ),
                (false, _) => const TgProgress(color: white),
                _ => AspectRatio(
                  aspectRatio: _player.value.aspectRatio,
                  child: VideoPlayer(_player),
                ),
              },
            ),
            if (_ready && !_failed)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: _toggleControls,
              ),
            if (_ready && !_failed)
              Align(
                alignment: Alignment.bottomCenter,
                child: IgnorePointer(
                  ignoring: !_controls,
                  child: ExcludeSemantics(
                    excluding: !_controls,
                    child: AnimatedOpacity(
                      opacity: _controls ? 1 : 0,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : Tg.duration,
                      child: VideoControls(player: _player, strings: s),
                    ),
                  ),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.topStart,
              child: TgBarButton(
                'ic_ab_back',
                label: s('back'),
                iconColor: white,
                onTap: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
