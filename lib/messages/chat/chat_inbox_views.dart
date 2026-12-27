import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../profile/profile_navigation.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';
import '../chat_api.dart';
import '../message_list_row.dart';
import '../notifications/notification_types.dart';
import 'chat_badge_display_scope.dart';
import 'chat_conversation_prefs.dart';
import 'chat_shared_helpers.dart';

/// Returns a copy of [item] with its unread counter cleared to zero.
ChatConversation markChatConversationRead(ChatConversation item) => (
      id: item.id,
      group: item.group,
      request: item.request,
      title: item.title,
      preview: item.preview,
      unread: 0,
      avatar: item.avatar,
      ext: item.ext,
    );

/// Computes total unread count across non-muted group conversations.
int computeGroupUnreadCount(
  Iterable<ChatConversation> items,
  ChatConversationPrefs prefs,
) {
  var groupUnread = 0;
  for (final item in items) {
    if (item.group && item.unread > 0 && !prefs.isMuted(item)) {
      groupUnread += item.unread;
    }
  }
  return groupUnread;
}

/// Merges [incomingItems] into [items], preserving reset order; returns whether new keys arrived.
bool mergeInboxConversations(
  Map<(bool, String), ChatConversation> items,
  Iterable<ChatConversation> incomingItems, {
  required bool requestsOnly,
  required bool reset,
}) {
  final incoming = <(bool, String), ChatConversation>{};
  for (final item in incomingItems) {
    if (requestsOnly ? !item.group : item.group || !item.request) {
      incoming[(item.group, item.id)] = item;
    }
  }
  final added = incoming.keys.any((id) => !items.containsKey(id));
  if (reset) {
    final preserved = [
      for (final entry in items.entries)
        if (!incoming.containsKey(entry.key)) entry,
    ];
    items
      ..clear()
      ..addAll(incoming)
      ..addEntries(preserved);
  } else {
    items.addAll(incoming);
  }
  return added;
}

/// Filters, sorts pinned-first, and deduplicates online matches for the inbox.
({List<ChatConversation> conversations, List<ChatConversation> online})
    prepareInboxVisibleConversations(
  BuildContext context, {
  required Iterable<ChatConversation> items,
  required ChatConversationPrefs prefs,
  required String query,
  required bool searching,
  required bool hasRemote,
  required List<ChatConversation> onlineResults,
}) {
  final pinned = <ChatConversation>[];
  final regular = <ChatConversation>[];
  for (final chat in items) {
    if (searching) {
      if (!chat.title.toLowerCase().contains(query) &&
          !localizeChatFallback(context, chat.title)
              .toLowerCase()
              .contains(query) &&
          chat.id != query) {
        continue;
      }
    } else if (prefs.isHidden(chat)) {
      continue;
    }
    (prefs.isPinned(chat) ? pinned : regular).add(chat);
  }
  if (pinned.length > 1) {
    pinned.sort((a, b) => prefs.pinnedAt(b)!.compareTo(prefs.pinnedAt(a)!));
  }
  final List<ChatConversation> conversations;
  if (pinned.isEmpty) {
    conversations = regular;
  } else {
    pinned.addAll(regular);
    conversations = pinned;
  }
  final List<ChatConversation> online;
  if (!searching || !hasRemote || onlineResults.isEmpty) {
    online = const [];
  } else {
    final visible = {for (final c in conversations) (c.group, c.id)};
    online = [
      for (final c in onlineResults)
        if (!visible.contains((c.group, c.id))) c,
    ];
  }
  return (conversations: conversations, online: online);
}

/// Search bar and optional new-chat button shown at the top of the inbox.
class ChatInboxSearchBar extends StatelessWidget {
  const ChatInboxSearchBar({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    required this.hintText,
    required this.clearTooltip,
    required this.showNewChatButton,
    required this.newChatTooltip,
    this.onNewChat,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final String hintText;
  final String clearTooltip;
  final bool showNewChatButton;
  final String newChatTooltip;
  final VoidCallback? onNewChat;

  static const _padding = EdgeInsets.fromLTRB(16, 8, 16, 8);
  static const _newChatKey = Key('chat-inbox-new-chat');
  static const _newChatIcon = Icon(Icons.add_comment_outlined);

  @override
  Widget build(BuildContext context) => Padding(
        padding: _padding,
        child: Row(children: [
          Expanded(
            child: AppSearchField(
              controller: controller,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              hintText: hintText,
              clearTooltip: clearTooltip,
              clearIcon: Icons.close,
            ),
          ),
          if (showNewChatButton)
            IconButton(
              key: _newChatKey,
              tooltip: newChatTooltip,
              icon: _newChatIcon,
              onPressed: onNewChat,
            ),
        ]),
      );
}

/// Entry row linking to the message requests folder.
class ChatInboxMessageRequestsRow extends StatelessWidget {
  const ChatInboxMessageRequestsRow({
    super.key,
    required this.onTap,
  });

  final VoidCallback onTap;

  static const _avatar = CircleAvatar(child: Icon(Icons.person_outline));
  static const _title = UiText(Copy.messageRequests);

  @override
  Widget build(BuildContext context) => MessageListRow(
        body: const SizedBox.shrink(),
        avatar: _avatar,
        title: _title,
        trailing: Icon(
          Icons.chevron_right,
          size: 20,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        onTap: onTap,
      );
}

/// Conversation summary row with avatar profile shortcut, badges, and unread count.
class ChatInboxConversationTile extends StatelessWidget {
  const ChatInboxConversationTile({
    super.key,
    required this.chat,
    required this.pinned,
    required this.muted,
    required this.showProfileTap,
    required this.getJson,
    required this.onTap,
    this.onLongPress,
  });

  final ChatConversation chat;
  final bool pinned;
  final bool muted;
  final bool showProfileTap;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  static const _groupIcon = Icon(Icons.group_outlined);
  static const _personIcon = Icon(Icons.person_outline);
  static const _pinnedIcon = Icon(Icons.push_pin_rounded, size: 14);
  static const _mutedIcon = Icon(Icons.notifications_off_outlined, size: 14);
  static const _emptyBadges = <Widget>[];
  static const _pinnedBadges = <Widget>[_pinnedIcon];
  static const _mutedBadges = <Widget>[_mutedIcon];
  static const _pinnedMutedBadges = <Widget>[_pinnedIcon, _mutedIcon];
  static const _tabularBadgeStyle = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  List<Widget> get _badges {
    if (pinned && muted) return _pinnedMutedBadges;
    if (pinned) return _pinnedBadges;
    if (muted) return _mutedBadges;
    return _emptyBadges;
  }

  @override
  Widget build(BuildContext context) {
    final config = ChatBadgeDisplayScope.of(context);
    final quiet =
        muted || !(chat.group ? config.showGroupBadge : config.showDirectBadge);
    final hidden = quiet && config.mutedStyle == MutedChatBadgeStyle.hidden;
    final colors = Theme.of(context).colorScheme;
    final avatar = CachedAvatar(
      url: chat.avatar,
      child: chat.group ? _groupIcon : _personIcon,
    );
    return MessageListRow(
      avatar: !chat.group && showProfileTap
          ? GestureDetector(
              key: ValueKey('chat-inbox-avatar-${chat.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: profileTap(
                context,
                uid: chat.id,
                name: chat.title,
                avatar: chat.avatar,
                getJson: getJson,
              ),
              child: avatar,
            )
          : avatar,
      onLongPress: onLongPress,
      badges: _badges,
      title: SafeEmojiText(
        localizeChatFallback(context, chat.title),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      body: SafeEmojiText(
        localizeChatFallback(context, chat.preview),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: chat.unread > 0 && !hidden
          ? Badge(
              key: ValueKey(quiet
                  ? 'chat-unread-muted-${chat.id}'
                  : 'chat-unread-active-${chat.id}'),
              backgroundColor: quiet ? colors.surfaceContainerHighest : null,
              textColor: quiet ? colors.onSurfaceVariant : null,
              label: Text(
                '${chat.unread}',
                style: _tabularBadgeStyle,
              ),
            )
          : null,
      onTap: onTap,
    );
  }
}

/// Scrollable body for the chat inbox and message requests view.
class ChatInboxBody extends StatelessWidget {
  const ChatInboxBody({
    super.key,
    required this.strings,
    required this.scroll,
    required this.requests,
    required this.searching,
    required this.ready,
    required this.loading,
    required this.hasMore,
    required this.error,
    required this.query,
    required this.totalItems,
    required this.conversations,
    required this.online,
    required this.onlineLoading,
    required this.onlineFailed,
    required this.hasRemote,
    required this.showRequestsRow,
    required this.showProfileTap,
    required this.leadingItems,
    required this.searchController,
    required this.prefs,
    required this.getJson,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onRetryLoad,
    required this.onQueryChanged,
    required this.onNewChat,
    required this.onRetryOnlineSearch,
    required this.onOpenRequests,
    required this.onOpenConversation,
    this.onLongPressConversation,
  });

  final AppLocalizations strings;
  final ScrollController? scroll;
  final bool requests;
  final bool searching;
  final bool ready;
  final bool loading;
  final bool hasMore;
  final Object? error;
  final String query;
  final int totalItems;
  final List<ChatConversation> conversations;
  final List<ChatConversation> online;
  final bool onlineLoading;
  final bool onlineFailed;
  final bool hasRemote;
  final bool showRequestsRow;
  final bool showProfileTap;
  final List<Widget> leadingItems;
  final TextEditingController searchController;
  final ChatConversationPrefs prefs;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onLoadMore;
  final VoidCallback onRetryLoad;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback? onNewChat;
  final VoidCallback onRetryOnlineSearch;
  final VoidCallback onOpenRequests;
  final ValueChanged<ChatConversation> onOpenConversation;
  final void Function(ChatConversation chat)? onLongPressConversation;

  static const _onlineSpinner = Center(
    child: Padding(
      padding: EdgeInsets.all(12),
      child: CircularProgressIndicator(),
    ),
  );
  static const _onlineHeaderPadding =
      EdgeInsetsDirectional.fromSTEB(16, 12, 16, 4);
  static const _refreshIcon = Icon(Icons.refresh);

  Widget _buildTile(ChatConversation chat) => ChatInboxConversationTile(
        chat: chat,
        pinned: prefs.isPinned(chat),
        muted: prefs.isMuted(chat),
        showProfileTap: showProfileTap,
        getJson: getJson,
        onTap: () => onOpenConversation(chat),
        onLongPress: onLongPressConversation == null
            ? null
            : () => onLongPressConversation!(chat),
      );

  @override
  Widget build(BuildContext context) {
    final onSurfaceVariant = Theme.of(context).colorScheme.onSurfaceVariant;
    return AppRefreshIndicator(
      onRefresh: onRefresh,
      child: AutoPagination(
        enabled: !searching && ready && !loading && error == null && hasMore,
        progress: (query, totalItems, conversations.length),
        onLoadMore: onLoadMore,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          key: PageStorageKey(requests ? 'chat-requests' : 'chat-inbox'),
          controller: scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (!searching) ...leadingItems,
            ChatInboxSearchBar(
              controller: searchController,
              onChanged: onQueryChanged,
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
              hintText: requests
                  ? strings.chatSearchContacts
                  : strings.chatSearchContactsAndGroups,
              clearTooltip: strings.chatClearSearch,
              showNewChatButton: !requests && showProfileTap && hasRemote,
              newChatTooltip: strings.chatStartNew,
              onNewChat: onNewChat,
            ),
            for (final chat in conversations.take(2)) _buildTile(chat),
            if (showRequestsRow)
              ChatInboxMessageRequestsRow(onTap: onOpenRequests),
            for (final chat in conversations.skip(2)) _buildTile(chat),
            if (searching && hasRemote) ...[
              if (onlineLoading) _onlineSpinner,
              if (online.isNotEmpty) ...[
                Padding(
                  padding: _onlineHeaderPadding,
                  child: Semantics(
                    header: true,
                    child: Text(
                      strings.chatOnlineResults,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: onSurfaceVariant,
                          ),
                    ),
                  ),
                ),
                for (final chat in online) _buildTile(chat),
              ],
              if (onlineFailed)
                AppStateView(
                  title: strings.chatSearchOnlineFailed,
                  actions: [
                    IconButton(
                      tooltip: strings.retry,
                      onPressed: onRetryOnlineSearch,
                      icon: _refreshIcon,
                    ),
                  ],
                ),
            ],
            if (!loading && error == null && conversations.isEmpty)
              AppStateView(
                title: searching
                    ? (hasMore
                        ? strings.chatSearchNoLoadedMatches
                        : strings.chatSearchNoMatches)
                    : (hasMore
                        ? Copy.noConversationsOnThisPage
                        : Copy.noConversationsYet),
              ),
            if (!searching)
              PaginationFooter(
                loading: loading,
                hasMore: hasMore,
                error: error,
                onLoadMore: onLoadMore,
                onRetry: onRetryLoad,
              ),
          ],
        ),
      ),
    );
  }
}
