import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/motion.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import 'live_icons.dart';
import 'live_media.dart';

typedef ScreenSourcePick = ({String sourceId, bool captureSystemAudio});

/// 1:1 复刻 Telegram Desktop `ChooseSourceBox`：3 列真实屏幕/窗口缩略图选择与共享系统音频开关。
Future<ScreenSourcePick?> showLiveScreenSourceDialog({
  required BuildContext context,
  required Strings strings,
}) => showGeneralDialog<ScreenSourcePick>(
  context: context,
  barrierDismissible: true,
  barrierLabel: strings('liveScreenPickerTitle'),
  barrierColor: const Color(0x99000000),
  transitionDuration: TgMotion.of(context, TgMotion.modal),
  pageBuilder: (_, _, _) => _LiveScreenSourceDialog(strings: strings),
  transitionBuilder: (_, anim, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
    child: child,
  ),
);

class _LiveScreenSourceDialog extends StatefulWidget {
  const _LiveScreenSourceDialog({required this.strings});
  final Strings strings;

  @override
  State<_LiveScreenSourceDialog> createState() =>
      _LiveScreenSourceDialogState();
}

class _LiveScreenSourceDialogState extends State<_LiveScreenSourceDialog> {
  List<rtc.DesktopCapturerSource> _sources = const [];
  String? _selectedId;
  bool _loading = true;
  bool _shareSystemAudio = false;
  StreamSubscription<rtc.DesktopCapturerSource>? _thumbSub;
  StreamSubscription<rtc.DesktopCapturerSource>? _addedSub;
  StreamSubscription<rtc.DesktopCapturerSource>? _removedSub;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _bindCapturerEvents();
    unawaited(_loadSources());
    // 部分平台（如 Windows WGC/GDI）首帧缩略图异步到达，补一次轻量定时刷新确保无需点击即可呈现预览。
    _refreshTimer = Timer(const Duration(milliseconds: 450), () {
      if (mounted) unawaited(_refreshThumbnails());
    });
  }

  void _bindCapturerEvents() {
    if (!LiveMediaBridge.isDesktop) return;
    try {
      _thumbSub = rtc.desktopCapturer.onThumbnailChanged.stream.listen((_) {
        if (mounted) setState(() {});
      });
      _addedSub = rtc.desktopCapturer.onAdded.stream.listen((src) {
        if (!mounted) return;
        if (_sources.any((s) => s.id == src.id)) return;
        setState(() {
          _sources = [..._sources, src];
          _sortSources(_sources);
        });
      });
      _removedSub = rtc.desktopCapturer.onRemoved.stream.listen((src) {
        if (!mounted) return;
        setState(() {
          _sources = _sources.where((s) => s.id != src.id).toList();
          if (_selectedId == src.id) {
            _selectedId = _sources.isNotEmpty ? _sources.first.id : null;
          }
        });
      });
    } catch (_) {}
  }

  void _sortSources(List<rtc.DesktopCapturerSource> list) {
    list.sort((a, b) {
      if (a.type == b.type) return 0;
      return a.type == rtc.SourceType.Screen ? -1 : 1;
    });
  }

  Future<void> _refreshThumbnails() async {
    if (!LiveMediaBridge.isDesktop || !mounted) return;
    try {
      await rtc.desktopCapturer.updateSources(
        types: const [rtc.SourceType.Screen, rtc.SourceType.Window],
      );
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    unawaited(_thumbSub?.cancel());
    unawaited(_addedSub?.cancel());
    unawaited(_removedSub?.cancel());
    super.dispose();
  }

  Future<void> _loadSources() async {
    final list = List<rtc.DesktopCapturerSource>.from(
      await LiveMediaBridge.listDesktopScreenSources(),
    );
    if (!mounted) return;
    // 显示器排在前，窗口排在后，与 Telegram Desktop 选择器一致。
    _sortSources(list);
    setState(() {
      _sources = list;
      _loading = false;
      if (list.isNotEmpty) _selectedId = list.first.id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final p = TgTheme.of(context);
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(680.0, math.max(360.0, screen.width - 40));
    final height = math.min(510.0, math.max(340.0, screen.height - 60));
    final cardBg = p.panel.surface;
    final primary = p.primaryText;
    final muted = p.secondaryText;
    final accent = p.accentText;

    return Center(
      child: SizedBox(
        width: width,
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ColoredBox(
            color: cardBg,
            child: Column(
              children: [
                SizedBox(
                  height: 44,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            s('liveScreenPickerTitle'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tg.text(
                              15,
                              color: primary,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TgButton(
                          label: s('close'),
                          radius: 14,
                          padding: const EdgeInsets.all(6),
                          onPressed: () => Navigator.pop(context),
                          child: LiveVectorIcon(
                            LiveVectorIconKind.close,
                            size: 16,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: _loading
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const TgProgress(),
                              const SizedBox(height: 12),
                              Text(
                                s('liveLoadingSources'),
                                style: Tg.text(13, color: muted),
                              ),
                            ],
                          ),
                        )
                      : _sources.isEmpty
                      ? Center(
                          child: Text(
                            s('liveNoScreenSources'),
                            style: Tg.text(14, color: muted),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                childAspectRatio: 1.24,
                              ),
                          itemCount: _sources.length,
                          itemBuilder: (_, index) {
                            final src = _sources[index];
                            final selected = src.id == _selectedId;
                            return _SourceCard(
                              source: src,
                              selected: selected,
                              accent: accent,
                              onTap: () => setState(() => _selectedId = src.id),
                              onDoubleTap: () => Navigator.pop(context, (
                                sourceId: src.id,
                                captureSystemAudio: _shareSystemAudio,
                              )),
                            );
                          },
                        ),
                ),
                DecoratedBox(
                  decoration: const BoxDecoration(
                    border: Border(
                      top: BorderSide(color: Color(0x18ffffff), width: 1),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                    child: Row(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(
                            () => _shareSystemAudio = !_shareSystemAudio,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _CheckSquare(
                                checked: _shareSystemAudio,
                                accent: accent,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                s(
                                    _sources.any(
                                          (item) =>
                                              item.id == _selectedId &&
                                              item.type == rtc.SourceType.Window,
                                        )
                                        ? 'liveShareWindowAudio'
                                        : 'liveShareSystemAudio',
                                  ),
                                style: Tg.text(13.5, color: primary),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        TgButton(
                          label: s('cancel'),
                          radius: 8,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          onPressed: () => Navigator.pop(context),
                          child: Text(
                            s('cancel'),
                            style: Tg.text(
                              13.5,
                              color: accent,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: _selectedId != null
                                ? accent
                                : accent.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: TgButton(
                            label: s('liveShareScreen'),
                            radius: 8,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 8,
                            ),
                            onPressed: _selectedId == null
                                ? null
                                : () => Navigator.pop(context, (
                                    sourceId: _selectedId!,
                                    captureSystemAudio: _shareSystemAudio,
                                  )),
                            child: Text(
                              s('liveShareScreen'),
                              style: Tg.text(
                                13.5,
                                color: const Color(0xffffffff),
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

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.source,
    required this.selected,
    required this.accent,
    required this.onTap,
    required this.onDoubleTap,
  });

  final rtc.DesktopCapturerSource source;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final thumb = source.thumbnail;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? accent : TgTheme.of(context).groupedSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? accent : const Color(0x1fffffff),
            width: selected ? 2 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(5, 5, 5, 6),
          child: Column(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: ColoredBox(
                    color: TgTheme.of(context).brightness == Brightness.dark ? const Color(0xff0b1016) : const Color(0xffe6ebf1),
                    child: thumb != null && thumb.isNotEmpty
                        ? Image.memory(
                            thumb,
                            fit: BoxFit.cover,
                            width: double.infinity,
                            height: double.infinity,
                            gaplessPlayback: true,
                          )
                        : const Center(
                            child: LiveVectorIcon(
                              LiveVectorIconKind.screenShare,
                              size: 28,
                              color: Color(0xff7d90a5),
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                source.name.trim().isNotEmpty ? source.name.trim() : source.id,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Tg.text(
                  12,
                  color: selected ? const Color(0xffffffff) : TgTheme.of(context).primaryText,
                  weight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckSquare extends StatelessWidget {
  const _CheckSquare({required this.checked, required this.accent});
  final bool checked;
  final Color accent;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: checked ? accent : const Color(0x00000000),
      borderRadius: BorderRadius.circular(4),
      border: Border.all(
        color: checked ? accent : const Color(0xff6b7c8f),
        width: 1.6,
      ),
    ),
    child: SizedBox.square(
      dimension: 18,
      child: checked
          ? const Center(
              child: CustomPaint(
                size: Size(12, 12),
                painter: _CheckmarkPainter(),
              ),
            )
          : null,
    ),
  );
}

class _CheckmarkPainter extends CustomPainter {
  const _CheckmarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xffffffff)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    final path = Path()
      ..moveTo(size.width * 0.16, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.78)
      ..lineTo(size.width * 0.86, size.height * 0.24);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
