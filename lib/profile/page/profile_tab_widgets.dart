import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../navigation/glass_bottom_navigation.dart'
    show GlassBottomNavigation;
import '../../reading/reading_position.dart';
import '../../ui/app_ui.dart';
import '../../ui/responsive_reading_layout.dart' show AdaptiveShellLayoutScope;
import '../profile_page.dart';
import 'profile_pinned_sliver.dart';

double profileReadingBottomInset(
  BuildContext context, {
  required bool embedded,
}) {
  final paddingBottom = MediaQuery.paddingOf(context).bottom;
  if (!embedded) return 12 + paddingBottom;
  return 12 +
      math.max(
        paddingBottom,
        GlassBottomNavigation.effectiveHeightOf(
          context,
          useViewPadding: true,
          nativeCornerRadiusDp:
              AdaptiveShellLayoutScope.displayCornerRadiusDpOf(context),
        ),
      );
}

/// Fallback scaffold shown while the profile's session is no longer active.
class ProfileSessionUnavailableScaffold extends StatelessWidget {
  const ProfileSessionUnavailableScaffold({
    super.key,
    required this.showSettings,
    this.onOpenSettings,
  });

  final bool showSettings;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppPageBar(
          allowGlass: false,
          showBottomDivider: false,
          automaticallyImplyLeading: false,
          leading: GlassCircleButton.maybeLeadingOf(context),
          actions: [
            if (showSettings && onOpenSettings != null)
              IconButton(
                tooltip: ui(context, Copy.settings),
                onPressed: onOpenSettings,
                icon: const Icon(Icons.settings_outlined),
              ),
          ],
        ),
        body: const SizedBox.shrink(),
      );
}

/// Status-bar scrim and solid pinned background overlay for embedded self tabs.
class ProfileEmbeddedStatusBarOverlay extends StatelessWidget {
  const ProfileEmbeddedStatusBarOverlay({
    super.key,
    required this.pinnedProgress,
  });

  final ValueListenable<double> pinnedProgress;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: pinnedProgress,
        builder: (context, pinned, _) => Stack(
          children: [
            if (pinned < 1)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 1 - pinned,
                    child: const StatusBarScrim(extraFade: 44),
                  ),
                ),
              ),
            if (pinned > 0)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: MediaQuery.paddingOf(context).top,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: pinned,
                    child: ColoredBox(
                      color: Theme.of(context).scaffoldBackgroundColor,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// Thin progress indicator displayed while initial profile metadata loads.
class ProfileFeedLoadingIndicator extends StatelessWidget {
  const ProfileFeedLoadingIndicator({super.key});

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
        minHeight: 1.5,
        backgroundColor: Colors.transparent,
        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.45),
      );
}

/// Top divider and padded post-filter strip when only the posts tab is present.
class ProfileOriginalFilterHeader extends StatelessWidget {
  const ProfileOriginalFilterHeader({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 8),
            child: child,
          ),
        ],
      );
}

/// Filter selector row displayed above dynamic section content.
class ProfileSectionFilterCard extends StatelessWidget {
  const ProfileSectionFilterCard({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: AppSection(children: [
          AppRow(title: label, onTap: onTap),
        ]),
      );
}

/// Empty/fallback view for profile sections that must open on the web.
class ProfileUnsupportedSectionBox extends StatelessWidget {
  const ProfileUnsupportedSectionBox({
    super.key,
    required this.message,
    required this.openWebLabel,
    required this.onOpenWeb,
  });

  final String message;
  final String openWebLabel;
  final VoidCallback onOpenWeb;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          Text(message),
          TextButton.icon(
            icon: const Icon(Icons.open_in_new),
            label: Text(openWebLabel),
            onPressed: onOpenWeb,
          ),
        ]),
      );
}

/// Keeps embedded self tabs scrollable enough to pin cleanly below the status bar.
class ProfileEmbeddedBottomSpacerSliver extends StatelessWidget {
  const ProfileEmbeddedBottomSpacerSliver({
    super.key,
    required this.collapseOffsetOf,
  });

  final double Function(BuildContext context) collapseOffsetOf;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
        builder: (context, constraints) {
          final topPadding = MediaQuery.paddingOf(context).top;
          final stripHeight = profileTabStripHeight(context);
          final minBody = math.max(
            0.0,
            constraints.viewportMainAxisExtent - topPadding - stripHeight,
          );
          final headerAndTabs =
              collapseOffsetOf(context) + topPadding + stripHeight;
          final currentBody = math.max(
            0.0,
            constraints.precedingScrollExtent - headerAndTabs,
          );
          final pad = math.max(
            MediaQuery.paddingOf(context).bottom,
            minBody - currentBody,
          );
          return SliverToBoxAdapter(child: SizedBox(height: pad));
        },
      );
}

/// Floating pill offering a jump to the user's previously seen timeline post.
class ProfileLastSeenPill extends StatelessWidget {
  const ProfileLastSeenPill({
    super.key,
    required this.saved,
    required this.strings,
    required this.busy,
    required this.dismissHaptic,
    required this.onJump,
    required this.onDismiss,
  });

  final LatestSeenPost saved;
  final AppLocalizations strings;
  final bool busy;
  final bool dismissHaptic;
  final VoidCallback onJump;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: AppFloatingPill(
            icon: Icons.arrow_downward,
            label: saved.preview.isEmpty
                ? strings.profileLastSeenPost
                : strings.profileLastSeen(saved.preview),
            trailingLabel: strings.profileLastSeenJump,
            onPressed: busy ? null : onJump,
            dismissTooltip: strings.profileLastSeenDismiss,
            dismissHaptic: dismissHaptic,
            onDismiss: onDismiss,
          ),
        ),
      );
}

/// Floating pill offering to resume the user's previous reading position.
class ProfileResumeReadingPill extends StatelessWidget {
  const ProfileResumeReadingPill({
    super.key,
    required this.strings,
    required this.busy,
    required this.dismissHaptic,
    required this.onResume,
    required this.onDismiss,
  });

  final AppLocalizations strings;
  final bool busy;
  final bool dismissHaptic;
  final VoidCallback onResume;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: AppFloatingPill(
          dismissHaptic: dismissHaptic,
          buttonKey: const ValueKey('profile-resume-pill'),
          label: strings.profileContinueReading,
          icon: Icons.arrow_downward,
          onPressed: busy ? null : onResume,
          onDismiss: onDismiss,
          dismissKey: const ValueKey('profile-resume-dismiss'),
          dismissTooltip: strings.profileLastSeenDismiss,
        ),
      );
}

ProfileSelfTab? _findSelfTab(List<ProfileSelfTab> tabs, String id) {
  for (final tab in tabs) {
    if (tab.id == id) return tab;
  }
  return null;
}

/// Keeps visited embedded self tabs alive inside an [IndexedStack] with nested scrolling.
class ProfileSelfTabViewport extends StatelessWidget {
  const ProfileSelfTabViewport({
    super.key,
    required this.height,
    required this.ids,
    required this.selected,
    required this.wasVisible,
    required this.selfTabs,
    required this.canExpandOuter,
    required this.canCollapseOuter,
    required this.onScrollNotification,
    required this.refreshControllerFor,
    required this.buildEmbeddedAlbum,
  });

  final double height;
  final List<String> ids;
  final String? selected;
  final bool wasVisible;
  final List<ProfileSelfTab> selfTabs;
  final bool Function() canExpandOuter;
  final bool Function() canCollapseOuter;
  final bool Function(String id, ScrollNotification notification)
      onScrollNotification;
  final AppRefreshController Function(String id) refreshControllerFor;
  final WidgetBuilder buildEmbeddedAlbum;

  @override
  Widget build(BuildContext context) {
    final index = ids.indexOf(selected ?? '');
    return SizedBox(
      height: height < 240 ? 240 : height,
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: ScrollConfiguration(
          behavior: ProfileInnerScrollBehavior(
            canExpandOuter: canExpandOuter,
            canCollapseOuter: canCollapseOuter,
          ),
          child: IndexedStack(
            index: index < 0 ? null : index,
            sizing: StackFit.expand,
            children: [
              for (final id in ids)
                if (_findSelfTab(selfTabs, id) case final tab?)
                  TickerMode(
                    key: ValueKey('profile-self-$id'),
                    enabled: wasVisible && selected == id,
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (notification) =>
                          onScrollNotification(id, notification),
                      child: AppRefreshSlot(
                        controller: refreshControllerFor(id),
                        child: Builder(
                          builder: (context) => id == ProfileSelfTab.album
                              ? buildEmbeddedAlbum(context)
                              : tab.builder!(
                                  context, wasVisible && selected == id),
                        ),
                      ),
                    ),
                  )
                else
                  SizedBox.shrink(key: ValueKey('profile-self-$id')),
            ],
          ),
        ),
      ),
    );
  }
}
