part of 'qr_page.dart';

/// 二维码场景只负责绘制、布局和操作区的语义，不读取会话或分享数据。
class _QrScene extends StatelessWidget {
  const _QrScene({
    required this.s,
    required this.brightness,
    required this.name,
    required this.art,
    required this.hasError,
    required this.exporting,
    required this.introMotion,
    required this.shareKey,
    required this.saveKey,
    required this.onRetry,
    required this.onScan,
    required this.onExport,
  });

  final Strings s;
  final Brightness brightness;
  final String name;
  final QrArtwork? art;
  final bool hasError, exporting;
  final Animation<double> introMotion;
  final GlobalKey shareKey, saveKey;
  final VoidCallback onRetry, onScan;
  final void Function(QrArtwork, Size, Rect, {required bool save}) onExport;

  @override
  Widget build(BuildContext context) {
    final art = this.art;
    final inset = MediaQuery.paddingOf(context);
    final scheme = qrColors(brightness);
    final colors = (
      solid: scheme.edge,
      frostTint: const Color(0x55000000),
      liquidTint: const Color(0x22000000),
      rimTop: const Color(0x99ffffff),
      rimBottom: const Color(0x35ffffff),
      shadow: const Color(0x24000000),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        systemNavigationBarColor: const Color(0x00000000),
      ),
      child: TgGlassScene(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final card = qrCardBounds(
              size,
              top: inset.top,
              bottom: inset.bottom,
            );
            final centerInset = (size.width - math.min(size.width, 536)) / 2;
            final exportable = art != null && !card.isEmpty && !exporting;
            return Stack(
              fit: StackFit.expand,
              children: [
                TgGlassBoxSource(
                  child: CustomPaint(painter: QrBackdrop(brightness)),
                ),
                if (art == null)
                  Center(
                    child: hasError
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  s('qrLoadFailed'),
                                  style: Tg.text(
                                    16,
                                    color: const Color(0xffffffff),
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                TgTextButton(
                                  s('retry'),
                                  textColor: const Color(0xffffffff),
                                  onPressed: onRetry,
                                ),
                              ],
                            ),
                          )
                        : Semantics(
                            label: s('loading'),
                            child: const TgProgress(color: Color(0xffffffff)),
                          ),
                  )
                else
                  Positioned.fromRect(
                    rect: card.inflate(24),
                    child: RepaintBoundary(
                      child: Semantics(
                        image: true,
                        label: '${s('profileQr')} · $name',
                        child: CustomPaint(
                          painter: _CardLayer(
                            art,
                            Directionality.of(context),
                            introMotion,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: inset.top + 8,
                  left: centerInset + inset.left + 9,
                  child: TgGlassAction(
                    label: s('back'),
                    colors: colors,
                    onTap: () => Navigator.maybePop(context),
                  ),
                ),
                Positioned(
                  top: inset.top + 8,
                  right: centerInset + inset.right + 9,
                  child: TgGlassAction(
                    icon: 'msg_qr_scan',
                    iconSize: 20,
                    showLabel: true,
                    label: s('qr'),
                    colors: colors,
                    onTap: onScan,
                  ),
                ),
                if (art != null) ...[
                  Positioned(
                    bottom: inset.bottom + 20,
                    left: centerInset + inset.left + 22,
                    child: TgGlassAction(
                      key: shareKey,
                      label: s('qrShareImage'),
                      colors: colors,
                      icon: 'msg_share',
                      onTap: exportable
                          ? () => onExport(art, size, card, save: false)
                          : null,
                    ),
                  ),
                  Positioned(
                    bottom: inset.bottom + 20,
                    right: centerInset + inset.right + 22,
                    child: TgGlassAction(
                      key: saveKey,
                      label: s('qrSaveImage'),
                      colors: colors,
                      icon: 'msg_download',
                      iconSize: 24,
                      onTap: exportable
                          ? () => onExport(art, size, card, save: true)
                          : null,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CardLayer extends CustomPainter {
  _CardLayer(this.art, this.direction, this.motion) : super(repaint: motion);
  final QrArtwork art;
  final TextDirection direction;
  final Animation<double> motion;

  @override
  void paint(Canvas canvas, Size size) => art.paint(
    canvas,
    (Offset.zero & size).deflate(24),
    direction,
    intro: motion.value,
  );

  @override
  bool shouldRepaint(_CardLayer oldDelegate) =>
      art != oldDelegate.art || direction != oldDelegate.direction;
}
