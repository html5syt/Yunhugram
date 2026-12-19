import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/motion.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import '../home/controller.dart';
import 'page.dart';
import 'qr_page.dart';

/// 参照 Telegram Desktop 在居中浮窗中展示个人资料（宽 396px，右上悬浮关闭键，支持按 Esc 或点击遮罩关闭）。
Future<void> showDesktopProfileModal(
  BuildContext context,
  AppController app,
  HomeController home,
  Strings strings, {
  required VoidCallback onSettings,
  required VoidCallback onAddContact,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: strings('profile'),
    barrierColor: const Color(0x66000000),
    transitionDuration: TgMotion.of(context, TgMotion.modal),
    pageBuilder: (dialogContext, _, _) => DesktopFloatingModalFrame(
      closeLabel: strings('close'),
      onClose: () => Navigator.pop(dialogContext),
      child: Stack(
        children: [
          Positioned.fill(
            child: ProfileView(
              app: app,
              strings: strings,
              active: true,
              bottomPadding: 16,
              onOpenQr: app.user == null
                  ? null
                  : () => openProfileQr(
                      dialogContext,
                      app,
                      strings,
                      app.user!,
                      () => home.refresh(force: true),
                    ),
              onSettings: () {
                Navigator.pop(dialogContext);
                onSettings();
              },
              onAddContact: onAddContact,
              onContactsChanged: () => home.refresh(force: true),
            ),
          ),
          PositionedDirectional(
            top: 8,
            end: 8,
            child: SizedBox.square(
              dimension: 40,
              child: TgButton(
                key: const ValueKey('desktop_profile_close'),
                label: strings('close'),
                radius: 20,
                padding: EdgeInsets.zero,
                onPressed: () => Navigator.pop(dialogContext),
                child: Center(
                  child: TgIcon(
                    'miniplayer_close',
                    size: 20,
                    color: TgTheme.of(dialogContext).secondaryText,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    transitionBuilder: (_, animation, _, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: TgMotion.desktopEaseOut,
        reverseCurve: TgMotion.easeIn,
      );
      return FadeTransition(
        opacity: curve,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curve),
          child: child,
        ),
      );
    },
  );
}

/// 桌面端个人资料与聊天资料共用的居中圆角浮窗外壳。
class DesktopFloatingModalFrame extends StatelessWidget {
  const DesktopFloatingModalFrame({
    required this.child,
    required this.closeLabel,
    required this.onClose,
    this.title,
    this.headerTrailing,
    super.key,
  });

  final Widget child;
  final String? title;
  final Widget? headerTrailing;
  final String closeLabel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final width = math.min(396.0, math.max(320.0, size.width - 48));
    final height = math.min(660.0, math.max(420.0, size.height - 64));

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onClose},
      child: Focus(
        autofocus: true,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: dark
                    ? const Color(0x28ffffff)
                    : const Color(0x14000000),
                width: 0.75,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x45000000),
                  blurRadius: 28,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: width,
                height: height,
                child: title == null
                    ? child
                    : Column(
                        children: [
                          SizedBox(
                            height: 52,
                            child: ColoredBox(
                              color: palette.surface,
                              child: Row(
                                children: [
                                  const SizedBox(width: 20),
                                  Expanded(
                                    child: Text(
                                      title!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: tgDesktopText(
                                        15,
                                        palette.primaryText,
                                        semibold: true,
                                      ),
                                    ),
                                  ),
                                  ?headerTrailing,
                                  SizedBox.square(
                                    dimension: 40,
                                    child: TgButton(
                                      label: closeLabel,
                                      radius: 20,
                                      padding: EdgeInsets.zero,
                                      onPressed: onClose,
                                      child: Center(
                                        child: TgIcon(
                                          'miniplayer_close',
                                          size: 20,
                                          color: palette.secondaryText,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                              ),
                            ),
                          ),
                          ColoredBox(
                            color: palette.divider,
                            child: const SizedBox(
                              height: 0.5,
                              width: double.infinity,
                            ),
                          ),
                          Expanded(child: child),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
