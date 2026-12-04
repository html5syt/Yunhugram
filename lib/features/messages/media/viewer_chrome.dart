import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/platform.dart';
import '../../../ui/theme/theme.dart';
import 'viewer_transition.dart';

/// 照片和视频共用全屏画布。控制层覆盖预览，不参与图像的尺寸计算。
class ChatMediaViewer extends StatelessWidget {
  const ChatMediaViewer({
    required this.strings,
    required this.child,
    this.title,
    this.subtitle,
    this.photoMenu = false,
    this.controlsVisible = true,
    this.onDownload,
    this.footer,
    super.key,
  });

  final Strings strings;
  final Widget child;
  final String? title, subtitle;
  final bool photoMenu;
  final bool controlsVisible;
  final VoidCallback? onDownload;
  final Widget? footer;

  static const white = Color(0xffffffff);

  @override
  Widget build(BuildContext context) {
    final desktop = tgIsDesktopLayout(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced
        ? Duration.zero
        : Duration(milliseconds: desktop && !controlsVisible ? 600 : 200);
    void close() => Navigator.pop(context);
    final flight = MediaViewerFlight.maybeOf(context);
    Widget fading(Widget child, Animation<double>? opacity) => FadeTransition(
      opacity: opacity ?? kAlwaysCompleteAnimation,
      child: child,
    );
    Widget chrome(Widget child) => fading(
      IgnorePointer(
        ignoring: !controlsVisible,
        child: ExcludeSemantics(
          excluding: !controlsVisible,
          child: AnimatedOpacity(
            opacity: controlsVisible ? 1 : 0,
            duration: duration,
            child: child,
          ),
        ),
      ),
      flight?.progress,
    );

    final height = MediaQuery.orientationOf(context) == Orientation.landscape
        ? 48.0
        : 56.0;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
      child: Focus(
        autofocus: true,
        child: AnnotatedRegion(
          value: TgTheme.barsOn(const Color(0xff000000)),
          child: ColoredBox(
            color: flight != null
                ? const Color(0x00000000)
                : desktop
                ? const Color(0xff222222)
                : const Color(0xff000000),
            child: Stack(
              fit: StackFit.expand,
              children: [
                SafeArea(child: fading(child, flight?.reveal)),
                if (desktop) ...[
                  // 窗口内预览没有独立系统标题栏，关闭键保持可用。
                  Align(
                    alignment: Alignment.topRight,
                    child: _desktopAction(
                      'title_viewer_button_close',
                      strings('attachmentClose'),
                      close,
                      width: 44,
                      height: 32,
                    ),
                  ),
                  if (onDownload != null)
                    Align(
                      alignment: Alignment.bottomRight,
                      child: chrome(
                        _desktopAction(
                          'download',
                          strings('attachmentDownload'),
                          onDownload!,
                          width: 46,
                          height: 54,
                        ),
                      ),
                    ),
                ] else
                  Align(
                    alignment: Alignment.topCenter,
                    child: chrome(
                      AnimatedSlide(
                        offset: controlsVisible
                            ? Offset.zero
                            : Offset(0, -24 / height),
                        duration: duration,
                        child: ColoredBox(
                          color: const Color(0x7f000000),
                          child: SafeArea(
                            bottom: false,
                            child: TgBar.transparent(
                              height: height,
                              title: _MediaTitle(title ?? '', subtitle),
                              leading: TgBarButton(
                                'ic_ab_back',
                                label: strings('back'),
                                width: 56,
                                height: height,
                                iconColor: white,
                                onTap: close,
                              ),
                              actions: [
                                if (onDownload != null && photoMenu)
                                  _PhotoMenu(strings, height, onDownload!)
                                else if (onDownload != null)
                                  TgBarButton(
                                    'msg_download',
                                    label: strings('attachmentDownload'),
                                    height: height,
                                    iconColor: white,
                                    onTap: onDownload!,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (footer != null)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: SafeArea(
                      top: false,
                      child: fading(footer!, flight?.progress),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _desktopAction(
    String icon,
    String label,
    VoidCallback onTap, {
    required double width,
    required double height,
  }) => SizedBox(
    width: width,
    height: height,
    child: TgButton(
      label: label,
      padding: EdgeInsets.zero,
      highlightColor: const Color(0x3c000000),
      onPressed: onTap,
      child: Center(
        child: Image.asset(
          'assets/telegram/desktop_media_$icon.png',
          color: white,
          excludeFromSemantics: true,
        ),
      ),
    ),
  );
}

class _MediaTitle extends StatelessWidget {
  const _MediaTitle(this.title, this.subtitle);

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final header = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Tg.text(
        20,
        color: ChatMediaViewer.white,
        weight: subtitle == null ? FontWeight.w500 : FontWeight.w700,
      ),
    );
    final detail = subtitle;
    if (detail == null) return header;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(flex: 3, child: header),
          Flexible(
            flex: 2,
            child: Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tg.text(14, color: ChatMediaViewer.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// 查看器的菜单在日间和夜间均使用原版深色配色。
class _PhotoMenu extends StatelessWidget {
  const _PhotoMenu(this.strings, this.height, this.onSave);

  final Strings strings;
  final double height;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => TgBarButton(
    'media_more',
    label: strings('more'),
    height: height,
    iconColor: ChatMediaViewer.white,
    onTap: () async {
      final result = await showTgMenu(
        context,
        [TgMenuItem('save', strings('attachmentSaveToGallery'), 'msg_gallery')],
        label: strings('more'),
        colors: const (
          fill: Color(0xf9222222),
          ink: Color(0xfffafafa),
          icon: Color(0xfffafafa),
          selector: Color(0x19ffffff),
        ),
      );
      if (context.mounted && result == 'save') onSave();
    },
  );
}
