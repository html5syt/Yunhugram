import 'package:flutter/widgets.dart';

import '../../ui/bar.dart';
import '../../ui/page_route.dart';
import '../../ui/theme/theme.dart';
import '../../app/controller.dart';
import '../../l10n/strings.dart';

/// 资料相关独立页共用 Telegram 的顶栏和进场动画。
Future<T?> openProfilePage<T>(
  BuildContext context,
  AppController app,
  WidgetBuilder builder, {
  TgPageTransition? motion,
}) {
  final generation = app.generation;
  return pushTgPage<T>(
    context,
    (context) => ListenableBuilder(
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
    ),
    motion: motion,
  );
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
  Widget build(BuildContext context) => ColoredBox(
    color: TgTheme.of(context).groupedSurface,
    child: SafeArea(
      child: Column(
        children: [
          TgBar(
            title: TgBarTitle(title),
            leading: TgBarButton(
              'ic_ab_back',
              label: strings('back'),
              onTap: () => Navigator.maybePop(context),
            ),
            actions: actions,
          ),
          ColoredBox(
            color: TgTheme.of(context).divider,
            child: const SizedBox(height: 0.5, width: double.infinity),
          ),
          Expanded(child: body),
        ],
      ),
    ),
  );
}
