import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import 'client_shell_preferences.dart';

/// Left-edge navigation rail rendered on tablet and wide-screen viewports.
class AdaptiveShellRail extends StatelessWidget {
  const AdaptiveShellRail({
    super.key,
    required this.selectedDestination,
    required this.showMessagesBadge,
    required this.showFollowersBadge,
    required this.composeLongPressOnly,
    required this.onSelectDestination,
    required this.onOpenSearch,
    required this.onComposeTap,
    required this.onComposeLongPress,
    required this.onComposeShortTapHint,
  });

  final ShellPage selectedDestination;
  final bool showMessagesBadge;
  final bool showFollowersBadge;
  final bool composeLongPressOnly;
  final ValueChanged<ShellPage> onSelectDestination;
  final VoidCallback onOpenSearch;
  final VoidCallback onComposeTap;
  final VoidCallback? onComposeLongPress;
  final VoidCallback onComposeShortTapHint;

  static const double width = 80.0;

  int get _selectedIndex => switch (selectedDestination) {
        ShellPage.home => 0,
        ShellPage.search => 1,
        ShellPage.messages => 2,
        ShellPage.account => 3,
      };

  Widget _badgeIcon(IconData icon, bool visible) =>
      AppUnreadBadge(isLabelVisible: visible, child: Icon(icon));

  Widget _railLabel(String text) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );

  Widget _buildComposeButton(BuildContext context, AppLocalizations strings) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 12),
      child: Tooltip(
        message: strings.bottomCompose,
        triggerMode: composeLongPressOnly ? TooltipTriggerMode.manual : null,
        child: Material(
          color: colors.primaryContainer,
          borderRadius: const BorderRadius.all(Radius.circular(appCardRadius)),
          clipBehavior: Clip.antiAlias,
          child: AppPressable(
            onPressed: composeLongPressOnly ? onComposeShortTapHint : onComposeTap,
            onLongPress: composeLongPressOnly ? onComposeLongPress : null,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Semantics(
                button: true,
                label: strings.bottomCompose,
                child: Icon(
                  Icons.add,
                  size: 24,
                  color: colors.onPrimaryContainer,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final inactive = colors.onSurface.withValues(alpha: .64);
    final labelBase = theme.textTheme.labelMedium;
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        right: false,
        child: LayoutBuilder(
          builder: (context, constraints) => NavigationRail(
            minWidth: width,
            selectedIndex: _selectedIndex,
            groupAlignment: -0.85,
            backgroundColor: theme.scaffoldBackgroundColor,
            labelType: constraints.maxHeight < 420
                ? NavigationRailLabelType.none
                : NavigationRailLabelType.all,
            indicatorColor: colors.primaryContainer,
            selectedIconTheme: IconThemeData(color: colors.onPrimaryContainer),
            unselectedIconTheme: IconThemeData(color: inactive),
            selectedLabelTextStyle: labelBase?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w600,
            ),
            unselectedLabelTextStyle: labelBase?.copyWith(color: inactive),
            leading: _buildComposeButton(context, strings),
            onDestinationSelected: (index) {
              switch (index) {
                case 0:
                  onSelectDestination(ShellPage.home);
                case 1:
                  onOpenSearch();
                case 2:
                  onSelectDestination(ShellPage.messages);
                case 3:
                  onSelectDestination(ShellPage.account);
              }
            },
            destinations: [
              NavigationRailDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: const Icon(Icons.home),
                label: _railLabel(ui(context, Copy.home)),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.search),
                selectedIcon: const Icon(Icons.search_rounded),
                label: _railLabel(ui(context, Copy.search)),
              ),
              NavigationRailDestination(
                icon: _badgeIcon(
                  Icons.notifications_outlined,
                  showMessagesBadge,
                ),
                selectedIcon: _badgeIcon(
                  Icons.notifications,
                  showMessagesBadge,
                ),
                label: _railLabel(strings.bottomNotifications),
              ),
              NavigationRailDestination(
                icon: _badgeIcon(
                  Icons.person_outline,
                  showFollowersBadge,
                ),
                selectedIcon: _badgeIcon(
                  Icons.person,
                  showFollowersBadge,
                ),
                label: _railLabel(ui(context, Copy.me)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
