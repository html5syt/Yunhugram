part of 'qr_page.dart';

bool _qrUsesPhoneReveal(BuildContext context) => !tgIsDesktopLayout(context);

bool _closing(Animation<double> motion) =>
    motion.status == AnimationStatus.reverse;

/// 原版用同一条曲线驱动整页位移与各控件缩放。
double _revealProgress(Animation<double> motion) {
  final v = motion.value;
  if (v == 1) return 1;
  if (_closing(motion)) return 1 - (1 - v) * (1 - v);
  final t = v * .86, z = .9, w = 2 * math.pi / .62, k = math.sqrt(1 - z * z);
  final spring =
      1 -
      math.exp(-z * w * t) *
          (math.cos(w * k * t) + z / k * math.sin(w * k * t));
  final tail = ((v - .85) / .15).clamp(0.0, 1.0);
  return spring + (1 - spring) * tail * tail * (3 - 2 * tail);
}

Widget _qrReveal(
  BuildContext context,
  Animation<double> motion,
  Animation<double> _,
  Widget child,
) {
  final pixel = MediaQuery.devicePixelRatioOf(context);
  return AnimatedBuilder(
    animation: motion,
    child: child,
    builder: (context, child) {
      final active = motion.value < 1;
      final x = _revealProgress(motion);
      final travel = math.max(96.0, MediaQuery.sizeOf(context).height * 0.16);
      final offset = (travel * (1 - x) * pixel).round() / pixel;
      final rounded = active && !tgIsDesktopLayout(context);
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: Color.fromARGB(active ? (64 * x).round() : 0, 0, 0, 0),
          ),
          Transform.translate(
            offset: Offset(0, offset),
            child: Opacity(
              opacity: (x / .35).clamp(0.0, 1.0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(rounded ? 24 : 0),
                clipBehavior: rounded ? Clip.antiAlias : Clip.none,
                child: child,
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _QrScale extends StatelessWidget {
  const _QrScale({required this.child, this.card = false});
  final Widget child;
  final bool card;

  @override
  Widget build(BuildContext context) {
    final motion = ModalRoute.of(context)?.animation;
    if (motion == null || !_qrUsesPhoneReveal(context)) return child;
    return AnimatedBuilder(
      animation: motion,
      child: child,
      builder: (_, child) {
        final start = _closing(motion)
            ? .92
            : card
            ? .90
            : .85;
        final progress = _revealProgress(motion);
        return Transform.scale(
          scale: start + (1 - start) * (card ? progress : progress.clamp(0, 1)),
          child: child,
        );
      },
    );
  }
}
