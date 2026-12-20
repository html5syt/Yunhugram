import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/bar.dart';
import '../../ui/button.dart';
import '../../ui/page_route.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';

/// 资料与设置相关独立页：移动端沿用整屏推页，桌面端自动采用居中圆角悬浮弹窗。
Future<T?> openProfilePage<T>(
  BuildContext context,
  AppController app,
  WidgetBuilder builder, {
  TgPageTransition? motion,
}) {
  final generation = app.generation;
  Widget guarded(BuildContext ctx) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      if (app.phase == AppPhase.home && app.generation == generation) {
        return builder(context);
      }
      final route = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route?.isActive == true) route!.navigator?.removeRoute(route);
      });
      return const SizedBox.shrink();
    },
  );
  if (tgIsDesktopLayout(context)) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: Strings(app.locale)('cancel'),
      barrierColor: const Color(0x66000000),
      transitionDuration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 200),
      pageBuilder: (dialogContext, _, _) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.maybePop(dialogContext),
        },
        child: Focus(
          autofocus: true,
          child: Center(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = math.min(416.0, constraints.maxWidth - 32);
                final height = math.min(640.0, constraints.maxHeight - 48);
                return SizedBox(
                  width: width,
                  height: height,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: TgTheme.of(context).surface,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x55000000),
                          blurRadius: 24,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: guarded(context),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
      transitionBuilder: (_, animation, _, child) {
        final curve = CurvedAnimation(
          parent: animation,
          curve: const Cubic(0.16, 1.0, 0.3, 1.0),
        );
        return FadeTransition(
          opacity: curve,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.08, 0),
              end: Offset.zero,
            ).animate(curve),
            child: child,
          ),
        );
      },
    );
  }
  return pushTgPage<T>(context, guarded, motion: motion);
}

class ProfileSubpage extends StatelessWidget {
  const ProfileSubpage({
    required this.title,
    required this.strings,
    required this.body,
    this.actions = const [],
    super.key,
  });

  final String title;
  final Strings strings;
  final Widget body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    if (tgIsDesktopLayout(context)) {
      return ColoredBox(
        color: palette.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 54,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: 38,
                      child: TgButton(
                        label: strings('back'),
                        radius: 19,
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.maybePop(context),
                        child: Center(
                          child: TgIcon(
                            'ic_ab_back',
                            size: 20,
                            color: palette.secondaryText,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tgDesktopText(
                          16,
                          palette.primaryText,
                          semibold: true,
                        ),
                      ),
                    ),
                    ...actions,
                  ],
                ),
              ),
            ),
            ColoredBox(
              color: palette.desktopHeader.shadow,
              child: const SizedBox(height: 1),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }
    return ColoredBox(
      color: palette.groupedSurface,
      child: Column(
        children: [
          ColoredBox(
            color: palette.bar.surface,
            child: SafeArea(
              bottom: false,
              child: TgBar(
                title: TgBarTitle(title),
                leading: TgBarButton(
                  'ic_ab_back',
                  label: strings('back'),
                  onTap: () => Navigator.maybePop(context),
                ),
                actions: actions,
              ),
            ),
          ),
          ColoredBox(
            color: palette.divider,
            child: const SizedBox(height: 0.5, width: double.infinity),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: body,
            ),
          ),
        ],
      ),
    );
  }
}
