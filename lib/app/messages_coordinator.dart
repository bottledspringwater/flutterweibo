import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../detail/post_actions.dart';
import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../messages/chat_api.dart';
import '../messages/chat_draft_store.dart';
import '../messages/chat_pages.dart';
import '../messages/chat_remote_api.dart';
import '../messages/messages_api.dart';
import '../messages/messages_page.dart';
import '../messages/notifications/notification_types.dart';
import '../messages/unread_counts.dart';
import '../navigation/client_shell.dart';
import '../profile/profile_people_page.dart';
import '../session/account_session.dart';
import '../sharing/chat_share_page.dart';
import '../ui/app_ui.dart';
import 'account_switching_helper.dart';
import 'desktop_session_coordinator.dart';
import 'feed_probe_state.dart';
import 'unread_notification_coordinator.dart';

mixin MessagesCoordinator
    on
        FeedProbeState,
        DesktopSessionCoordinator,
        UnreadNotificationCoordinator,
        AccountSwitchingHelper {
  Future<void> openMyPeople(
      [ProfilePeopleKind initialKind = ProfilePeopleKind.following]);

  Widget buildChats(
    BuildContext context,
    ScrollController? scroll,
    List<Widget> leadingItems,
  ) =>
      ListenableBuilder(
        listenable: accountSession,
        builder: (context, _) => _chatInbox(context, scroll, leadingItems),
      );

  Widget _chatInbox(
    BuildContext context,
    ScrollController? scroll,
    List<Widget> leadingItems, {
    Future<void> Function(ChatConversation, ChatApi)? onSelected,
  }) {
    Widget withLeadingItems(Widget child) => leadingItems.isEmpty
        ? child
        : ListView(controller: scroll, children: [...leadingItems, child]);
    final uid = messageUid;
    if (uid == null &&
        (restoring ||
            accountSession.status == AccountStatus.restoring ||
            changingSession)) {
      return withLeadingItems(const Center(child: CircularProgressIndicator()));
    }
    final actions = PostActions.maybeOf(context);
    if (uid == null || actions == null) {
      return withLeadingItems(Center(
        child: FilledButton(
          onPressed: openSession,
          child: const UiText(Copy.logInToViewMessages),
        ),
      ));
    }
    final services = _chatServices(context)!;
    final generation = services.generation;
    final fingerprint = mobileSession.loginFingerprint;
    return ChatInbox(
      onOpenSession: openSession,
      onRenewWebIm: () => renewDesktopSession(uid),
      onReverifyWebIm: () => reverifyDesktopForWebIm(uid),
      key: ValueKey((uid, generation)),
      markReadRevision: chatReadRevision,
      syncRevision: chatSyncRevision,
      sessionListenable: accountSession,
      isSessionVerified: _isMessageSessionVerified,
      onSelected: onSelected,
      onConversationRead: (chat, cleared) =>
          onChatConversationRead(uid, generation, chat, cleared),
      onGroupUnreadObserved: (count) {
        if (!mounted ||
            changingSession ||
            !accountSession.isLoggedIn ||
            accountSession.verifiedUid != uid ||
            mobileSession.generation != generation ||
            mobileSession.loginFingerprint != fingerprint) {
          return;
        }
        if (unread.groups != count) {
          setState(() => unread = unread.withGroups(count));
        }
        final runtime = widget.notifications;
        if (runtime != null && fingerprint != null) {
          unawaited(runtime
              .observeForeground(
                UnreadCounts(groups: count),
                uid: uid,
                fingerprint: fingerprint,
                isCurrent: () =>
                    canReadNotificationBaseline(uid, fingerprint, generation),
              )
              .catchError((Object _) {}));
        }
      },
      cache: messageCache,
      draftStorage: draftStorage,
      remote: services.remote,
      scroll: scroll,
      leadingItems: leadingItems,
      api: services.api,
    );
  }

  ({ChatApi api, ChatRemoteApi remote, int generation})? _chatServices(
      BuildContext context) {
    final uid = messageUid;
    final actions = PostActions.maybeOf(context);
    if (uid == null || actions == null) return null;
    final generation = mobileSession.generation;
    void checkSession() {
      if (!mounted ||
          mobileSession.generation != generation ||
          messageUid != uid) {
        throw const FeedException(
            Copy.yourAccountHasChangedReturnToNotifications,
            needsSession: true);
      }
    }

    return (
      generation: generation,
      remote: ChatRemoteApi(
        uid: uid,
        isCurrent: () =>
            mounted &&
            mobileSession.generation == generation &&
            messageUid == uid,
        get: (path, params) async {
          checkSession();
          final result = await webIm.get(path, params, uid);
          checkSession();
          return result;
        },
        post: (path, fields) async {
          checkSession();
          final result = await webIm.post(path, fields, uid);
          checkSession();
          return result;
        },
      ),
      api: ChatApi(
        uid: uid,
        sendFile: (chat, file, name, text) async {
          checkSession();
          final fid = await webIm.uploadFile(file, uid,
              target: chat.id, group: chat.group, displayName: name);
          checkSession();
          await webIm.post(
              chat.group
                  ? '/webim/groupchat/send_message.json'
                  : '/webim/2/direct_messages/new.json',
              {
                if (chat.group) ...{
                  'id': chat.id,
                  'content': text.isEmpty ? name : text,
                  'return_detail': '1',
                  'annotations': jsonEncode(
                      {'video_pic_fid': '', 'webchat': 1, 'clientid': ''}),
                } else ...{
                  'uid': chat.id,
                  'text': text.isEmpty ? name : text,
                  'extensions':
                      jsonEncode({'clientid': '', 'video_pic_fid': ''}),
                },
                'fids': fid,
                'media_type': '5',
              },
              uid);
          checkSession();
        },
        isCurrent: () =>
            mounted &&
            mobileSession.generation == generation &&
            messageUid == uid,
        sendPhoto: (chat, file, text) async {
          checkSession();
          if (!accountSession.isLoggedIn)
            throw const FeedException(Copy.logInToContinue, needsSession: true);
          await actions.sendChat(chat.id, text,
              group: chat.group, photo: file, expectedUid: uid);
        },
        getJson: (uri) async {
          checkSession();
          await _verifyMessageIdentity();
          checkSession();
          final result = await transport.getJson(uri);
          checkSession();
          return result;
        },
        sendText: (chat, text) async {
          checkSession();
          if (!accountSession.isLoggedIn) {
            throw const FeedException(Copy.connectToTheInternetToVerifyYour,
                needsSession: true);
          }
          await actions.sendChat(chat.id, text,
              group: chat.group, expectedUid: uid);
        },
      ),
    );
  }

  Future<void> openDirectMessage(
      BuildContext context, String uid, String name, String? avatar) async {
    if (!accountSession.isLoggedIn) {
      await openSession();
      if (!mounted || !context.mounted || !accountSession.isLoggedIn) return;
    }
    final services = _chatServices(context);
    if (services == null || !context.mounted) return;
    final ChatConversation chat = (
      id: uid,
      group: false,
      request: false,
      title: name,
      preview: '',
      unread: 0,
      avatar: avatar,
      ext: null,
    );
    await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ChatThread(
            onOpenSession: openSession,
            onRenewWebIm: () => renewDesktopSession(services.api.uid),
            onReverifyWebIm: () => reverifyDesktopForWebIm(services.api.uid),
            api: services.api,
            chat: chat,
            cache: messageCache,
            drafts: ChatDraftStore(draftStorage, services.api.uid, chat),
            remote: services.remote)));
  }

  Future<void> shareToChat(BuildContext sourceContext, String text) async {
    final strings = AppLocalizations.of(sourceContext)!;
    final target = await Navigator.of(sourceContext)
        .push<({ChatConversation chat, ChatApi api})>(MaterialPageRoute(
            builder: (pageContext) => Scaffold(
                appBar: AppBar(title: Text(strings.shareChooseChat)),
                body: ListenableBuilder(
                    listenable: accountSession,
                    builder: (_, __) => _chatInbox(pageContext, null, const [],
                            onSelected: (chat, api) async {
                          Navigator.of(pageContext).pop((chat: chat, api: api));
                        })))));
    if (!sourceContext.mounted || target == null) return;
    final sent = await Navigator.of(sourceContext).push<bool>(MaterialPageRoute(
        builder: (_) =>
            ChatSharePage(api: target.api, chat: target.chat, text: text)));
    if (sourceContext.mounted && sent == true)
      showAppToast(sourceContext, strings.shareSent,
          tone: AppToastTone.success);
  }

  Widget buildNotificationFeed(
    BuildContext context,
    MessageKind kind,
    ScrollController scroll,
    int category,
  ) =>
      notificationFeed(context, kind, scroll, category);

  Widget notificationFeed(
    BuildContext context,
    MessageKind kind,
    ScrollController scroll,
    int category, {
    bool enableReturnToReading = true,
  }) {
    if (messageUid == null && (restoring || changingSession)) {
      return const Center(child: CircularProgressIndicator());
    }
    return _notificationPage(kind,
        mentions: kind == MessageKind.reposts,
        scroll: scroll,
        category: category,
        enableReturnToReading: enableReturnToReading);
  }

  bool _isMessageSessionVerified() => accountSession.isLoggedIn;

  Future<void> _verifyMessageIdentity() async {
    if (changingSession || !mounted) {
      throw const FeedException(Copy.yourAccountHasChanged, needsSession: true);
    }
    if (accountSession.isLoggedIn) return;
    if (restoring) await restoreFuture;
    if (mounted && !accountSession.isLoggedIn && !changingSession) {
      // A reconnect or manual refresh may follow a failed check immediately.
      await accountSession.recheck(DiagnosticTarget.identity, force: true);
    }
    if (!mounted || changingSession || !accountSession.isLoggedIn) {
      throw FeedException(
          accountSession.status == AccountStatus.expired
              ? Copy.loginHasExpired
              : Copy.connectToTheInternetToVerifyYour2,
          needsSession: true);
    }
  }

  Widget _notificationPage(MessageKind kind,
      {required bool mentions,
      ScrollController? scroll,
      int? category,
      int? initialCategory,
      ValueChanged<int>? onCategoryChanged,
      bool enableReturnToReading = true}) {
    final uid = messageUid;
    return MessagesPage(
      key: ValueKey(
          (kind, uid, mobileSession.generation, desktopSession.generation)),
      kind: kind,
      mentionsOnly: mentions,
      embeddedCategory: category,
      initialCategory: initialCategory,
      onCategoryChanged: onCategoryChanged,
      enableReturnToReading: enableReturnToReading,
      onSynced: (category) => onNotificationCategorySynced(kind, category),
      syncRevision: notificationSyncRevisions[kind] ?? 0,
      unreadCount: switch (kind) {
        MessageKind.reposts => unread.mentions ?? 0,
        MessageKind.comments => unread.comments ?? 0,
        MessageKind.likes => unread.likes ?? 0,
      },
      api: messagesApi,
      allowRelogin: !changingSession &&
          (accountSession.status == AccountStatus.guest ||
              accountSession.status == AccountStatus.expired),
      onLogin: () async {
        if (accountSession.status == AccountStatus.guest ||
            accountSession.status == AccountStatus.expired) {
          await openSession();
        }
      },
      sessionGeneration: () =>
          mobileSession.generation + desktopSession.generation,
      embedded: scroll != null,
      scroll: scroll,
      cache: messageCache,
      cacheUid: uid,
      sessionListenable: accountSession,
      isSessionVerified: _isMessageSessionVerified,
      verifyIdentity: uid == null
          ? null
          : () async {
              await _verifyMessageIdentity();
              if (!mounted || accountSession.uid != uid) {
                throw const FeedException(Copy.yourAccountHasChanged,
                    needsSession: true);
              }
            },
    );
  }

  void openShellMessages(MessageKind? kind) {
    if (!mounted) return;
    setState(() {
      shellNavigationRequest = ShellNavigationRequest.messages(
        ++shellNavigationId,
        messageKind: kind,
      );
      if (kind == null) {
        chatSyncRevision++;
      } else {
        notificationSyncRevisions[kind] =
            (notificationSyncRevisions[kind] ?? 0) + 1;
      }
    });
  }

  Future<void> openNotificationTarget(NotificationKind kind) async {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    switch (kind) {
      case NotificationKind.comments:
        openShellMessages(MessageKind.comments);
      case NotificationKind.likes:
        openShellMessages(MessageKind.likes);
      case NotificationKind.mentions:
        openShellMessages(MessageKind.reposts);
      case NotificationKind.direct:
      case NotificationKind.groups:
        openShellMessages(null);
      case NotificationKind.followers:
        setState(() {
          shellNavigationRequest =
              ShellNavigationRequest.account(++shellNavigationId);
        });
        await openMyPeople(ProfilePeopleKind.newFollowers);
    }
    unawaited(refreshUnread());
  }
}
