import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../detail/comment_images.dart';
import '../../feed/feed_list.dart' show ReadingFeedButton;
import '../../feed/filtered_content.dart';
import '../../identity/user_name.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../navigation/glass_bottom_navigation.dart';
import '../../reading/cached_image.dart';
import '../../reading/reading_position.dart';
import '../../ui/app_ui.dart';
import '../../ui/responsive_reading_layout.dart';
import '../../widgets/auto_pagination.dart';
import '../../widgets/status_bar_scroll_to_top.dart';
import '../message_list_row.dart';
import '../messages_api.dart';
import '../messages_controller.dart';
import 'message_row_body.dart';
import 'messages_list_footer.dart';

double messagesReadingBottomInset(
  BuildContext context, {
  required bool embedded,
}) {
  final paddingBottom = MediaQuery.paddingOf(context).bottom;
  if (!embedded || !AdaptiveShellLayoutScope.hasBottomBarOf(context)) {
    return 12 + paddingBottom;
  }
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

class MessagesReturnToReadingOverlay extends StatelessWidget {
  const MessagesReturnToReadingOverlay({
    super.key,
    required this.target,
    required this.embedded,
    required this.returning,
    required this.strings,
    required this.onReturn,
    required this.onDismiss,
  });

  final ReadingPosition? target;
  final bool embedded;
  final bool returning;
  final AppLocalizations strings;
  final VoidCallback onReturn;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    if (target == null) return const SizedBox.shrink();
    return Positioned(
      left: 16,
      right: 16,
      bottom: messagesReadingBottomInset(context, embedded: embedded),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ReadingFeedButton(
          buttonKey: const ValueKey('messages-return-pill'),
          label: strings.returnToReading,
          icon: Icons.arrow_downward,
          onPressed: returning ? null : onReturn,
          onDismiss: returning ? null : onDismiss,
          dismissKey: const ValueKey('messages-return-dismiss'),
          dismissTooltip: Localizations.of<MaterialLocalizations>(
                      context, MaterialLocalizations)
                  ?.closeButtonTooltip ??
              strings.profileLastSeenDismiss,
        ),
      ),
    );
  }
}

class MessagesNotificationListView extends StatelessWidget {
  const MessagesNotificationListView({
    super.key,
    required this.controller,
    required this.scrollController,
    required this.cacheUid,
    required this.kind,
    required this.category,
    required this.generation,
    required this.embedded,
    required this.allowRelogin,
    required this.supportsReadingMemory,
    required this.readingViewport,
    required this.strings,
    required this.returnTarget,
    required this.returning,
    required this.itemViewportIds,
    required this.entryViewportId,
    required this.onScrollNotification,
    required this.onRefresh,
    required this.onLogin,
    required this.onReturnToReading,
    required this.onDismissReturnToReading,
    required this.onOpenProfile,
    required this.onOpenNotification,
  });

  final MessagesController controller;
  final ScrollController scrollController;
  final String? cacheUid;
  final MessageKind kind;
  final Enum category;
  final int generation;
  final bool embedded;
  final bool allowRelogin;
  final bool supportsReadingMemory;
  final ReadingViewport readingViewport;
  final AppLocalizations strings;
  final ReadingPosition? Function() returnTarget;
  final bool returning;
  final List<String> Function(Enum category) itemViewportIds;
  final String Function(Enum category, String id) entryViewportId;
  final NotificationListenerCallback<ScrollNotification> onScrollNotification;
  final Future<void> Function() onRefresh;
  final VoidCallback onLogin;
  final VoidCallback onReturnToReading;
  final VoidCallback onDismissReturnToReading;
  final void Function(MessageEntry entry) onOpenProfile;
  final void Function(MessageEntry entry) onOpenNotification;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (supportsReadingMemory) {
          readingViewport.retain(itemViewportIds(category));
        }
        return Stack(
          children: [
            AutoPagination(
              key: ValueKey((category, generation)),
              enabled: !controller.loading &&
                  controller.hasMore &&
                  controller.error == null &&
                  controller.attempted,
              progress: (controller.items.length, controller.nextCursor),
              onLoadMore: controller.more,
              child: AppRefreshIndicator(
                edgeOffset: MediaQuery.paddingOf(context).top,
                onRefresh: onRefresh,
                child: NotificationListener<ScrollNotification>(
                  onNotification: onScrollNotification,
                  child: LayoutBuilder(builder: (context, constraints) {
                    final items = controller.items;
                    final horizontal =
                        responsiveReadingPadding(constraints.maxWidth);
                    final mediaPadding = MediaQuery.maybePaddingOf(context);
                    final padding = horizontal == EdgeInsets.zero
                        ? null
                        : horizontal.copyWith(
                            top: mediaPadding?.top ?? 0,
                            bottom: mediaPadding?.bottom ?? 0,
                          );
                    return ListView.builder(
                      key: PageStorageKey((cacheUid, kind, category)),
                      controller: scrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: padding,
                      itemCount: items.length + 1,
                      itemBuilder: (context, index) {
                        if (index == items.length) {
                          return messagesListFooter(
                            controller,
                            allowRelogin: allowRelogin,
                            onLogin: onLogin,
                          );
                        }
                        final entry = items[index];
                        final row = _NotificationEntryRow(
                          key: ValueKey((category, entry.id)),
                          entry: entry,
                          kind: kind,
                          category: category,
                          embedded: embedded,
                          onOpenProfile: onOpenProfile,
                          onOpenNotification: onOpenNotification,
                        );
                        return supportsReadingMemory
                            ? readingViewport.item(
                                entryViewportId(category, entry.id),
                                row,
                              )
                            : row;
                      },
                    );
                  }),
                ),
              ),
            ),
            Builder(
              builder: (_) => MessagesReturnToReadingOverlay(
                target: supportsReadingMemory ? returnTarget() : null,
                embedded: embedded,
                returning: returning,
                strings: strings,
                onReturn: onReturnToReading,
                onDismiss: onDismissReturnToReading,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NotificationEntryRow extends StatelessWidget {
  const _NotificationEntryRow({
    super.key,
    required this.entry,
    required this.kind,
    required this.category,
    required this.embedded,
    required this.onOpenProfile,
    required this.onOpenNotification,
  });

  final MessageEntry entry;
  final MessageKind kind;
  final Enum category;
  final bool embedded;
  final void Function(MessageEntry entry) onOpenProfile;
  final void Function(MessageEntry entry) onOpenNotification;

  @override
  Widget build(BuildContext context) {
    final onTapSender = entry.uid == null ? null : () => onOpenProfile(entry);
    return FilteredContent(
      identity: 'notification:${entry.id}',
      match: (filters) =>
          filters.matchAccount(entry.uid) ??
          filters.matchText('${entry.text}\n${entry.reply}') ??
          (entry.post == null
              ? null
              : filters.match(entry.post!, includeOfficial: false)),
      child: MessageListRow(
        avatar: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTapSender,
          child: CachedAvatar(
            url: entry.avatar,
            child:
                entry.avatar == null ? const Icon(Icons.person_outline) : null,
          ),
        ),
        title: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTapSender,
          child: UserName(
            name: entry.author,
            identity: entry.identity,
          ),
        ),
        body: messageRowTextBody(context, entry, embedded: embedded),
        headerTrailing: entry.images.isEmpty
            ? null
            : CommentImages(key: ValueKey(entry.id), images: entry.images),
        footer: messageRowFooter(
          context,
          entry,
          kind: kind,
          category: category,
          embedded: embedded,
        ),
        onTap: entry.post == null || entry.deleted || entry.postDeleted
            ? null
            : () => onOpenNotification(entry),
      ),
    );
  }
}

class MessagesPageScaffold extends StatelessWidget {
  const MessagesPageScaffold({
    super.key,
    required this.embedded,
    required this.title,
    required this.filters,
    required this.scrollController,
    required this.body,
  });

  static const _narrowFilterPadding = EdgeInsetsDirectional.only(end: 6);
  static const _wideFilterPadding = EdgeInsetsDirectional.only(end: 12);

  final bool embedded;
  final Copy title;
  final Widget? filters;
  final ScrollController Function() scrollController;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width <= 400;
    final filterPadding = narrow ? _narrowFilterPadding : _wideFilterPadding;
    if (embedded) {
      return Column(
        children: [
          if (filters != null)
            Padding(
              padding: filterPadding,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: filters,
              ),
            ),
          Expanded(child: body),
        ],
      );
    }
    return StatusBarScrollToTop(
      controller: scrollController,
      child: Scaffold(
        appBar: AppPageBar(
          title: UiText(title),
          actions: [
            if (filters != null)
              Padding(
                padding: filterPadding,
                child: Center(
                  child: SizedBox(
                    width: narrow ? 112 : 130,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: filters,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: body,
      ),
    );
  }
}
