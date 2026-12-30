// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appUpdateCheck => 'Check for updates';

  @override
  String appUpdateAvailable(String version) {
    return 'New version available: v$version';
  }

  @override
  String get appUpdateCurrent => 'Current version';

  @override
  String get appUpdateLatest => 'Latest version';

  @override
  String get appUpdateChecking => 'Checking for updates...';

  @override
  String get appUpdateUpToDate => 'You are up to date.';

  @override
  String get appUpdateDownload => 'Download and install';

  @override
  String get appUpdateCancel => 'Cancel download';

  @override
  String get appUpdatePermission => 'Allow installation from this app';

  @override
  String get appUpdateInstall => 'Install now';

  @override
  String get appUpdateInstalling => 'Opening installer...';

  @override
  String get appUpdateLaunched => 'System installer opened';

  @override
  String get appUpdateMirror => 'HTTPS download mirror (optional)';

  @override
  String get appUpdateApply => 'Apply';

  @override
  String get appUpdateMirrorInvalid =>
      'Enter an HTTPS address without spaces or sign-in details.';

  @override
  String get appUpdateMirrorFailed => 'Could not save the mirror. Try again.';

  @override
  String get appUpdateMirrorSaved => 'Download settings saved';

  @override
  String get appUpdateMissingHash =>
      'No SHA-256 checksum is available. Clear the mirror to download from GitHub.';

  @override
  String get appUpdateMismatch => 'APK verification failed. Download it again.';

  @override
  String get appUpdateCheckFailed => 'Could not check for updates. Try again.';

  @override
  String get appUpdateDownloadFailed => 'Download failed. Try again.';

  @override
  String get appUpdateInstallFailed =>
      'Could not open the installer. Try again.';

  @override
  String get appUpdateBrowser => 'Open GitHub Releases in browser';

  @override
  String get appUpdateBrowserFailed => 'Could not open the browser.';

  @override
  String get chatRecallConfirmTitle => 'Recall message?';

  @override
  String get chatRecallConfirmMessage =>
      'Others may have already seen this message. Future recalls will be immediate.';

  @override
  String get offlineClearCacheMessage =>
      'Cached data will be cleared. Offline saves will be kept.';

  @override
  String get offlineCacheCleared => 'Cache cleared';

  @override
  String get settingsLocalSearchCleared => 'Search history cleared';

  @override
  String get draftDeleteMessage =>
      'This draft and its photos will be permanently deleted.';

  @override
  String get draftDeleted => 'Draft deleted';

  @override
  String get draftsCleared => 'Drafts cleared';

  @override
  String get backupDeleted => 'Backup deleted';

  @override
  String get userUnblocked => 'Account unblocked';

  @override
  String get userBlocked => 'Account blocked';

  @override
  String get retryVerifyLogin => 'Retry verification';

  @override
  String get signInOnWeb => 'Sign in on the web';

  @override
  String get notificationsMarkAllRead => 'Mark all as read';

  @override
  String get notificationsMarkedRead => 'All marked as read';

  @override
  String get notificationsMarkReadFailed =>
      'Couldn\'t mark all as read. Try again.';

  @override
  String get profileAllPosts => 'All posts';

  @override
  String get profileOriginalPosts => 'Original posts';

  @override
  String get profileLikedPosts => 'Liked posts';

  @override
  String get profileSearchReposts => 'Reposts';

  @override
  String get profileSearchTextOnly => 'Text only';

  @override
  String get profileSearchImages => 'With images';

  @override
  String get profileSearchVideos => 'With video';

  @override
  String get profileSearchMusic => 'With music';

  @override
  String get profileAdvancedSearch => 'Advanced search';

  @override
  String get profileSearchStart => 'Start date';

  @override
  String get profileSearchEnd => 'End date';

  @override
  String get profileSearchReset => 'Reset';

  @override
  String get postPinned => 'Pinned';

  @override
  String get postRecommendedTip => 'Recommended';

  @override
  String get postUnfollowedRecommendedTip => 'Suggested (not following)';

  @override
  String get postVisibilityOnlyMe => 'Only me';

  @override
  String get postVisibilityFriendsOnly => 'Friends circle only';

  @override
  String get postVisibilityFollowersOnly => 'Followers only';

  @override
  String get postVisibilityPaidMembersOnly => 'Paid members only';

  @override
  String get mediaDownload => 'Download';

  @override
  String get mediaSaving => 'Saving';

  @override
  String get detailSaveVideo => 'Save video';

  @override
  String detailSaveAllVideos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Save all videos ($count)',
      one: 'Save video',
    );
    return '$_temp0';
  }

  @override
  String detailSaveAllMedia(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Save all media ($count)',
      one: 'Save media',
    );
    return '$_temp0';
  }

  @override
  String get detailAllMediaSaved => 'All media already saved';

  @override
  String detailAllMediaSavedMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'All $count items were already saved. Save them again?',
      two: 'Both items were already saved. Save them again?',
      one: 'This item was already saved. Save it again?',
    );
    return '$_temp0';
  }

  @override
  String get detailSomeMediaSaved => 'Some media already saved';

  @override
  String detailSaveUnsavedMedia(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Save unsaved media ($count)',
      one: 'Save unsaved media (1)',
    );
    return '$_temp0';
  }

  @override
  String detailMediaSavePartial(int saved, int failed) {
    return 'Saved $saved, $failed failed';
  }

  @override
  String get detailSaveOriginalImage => 'Save original image';

  @override
  String detailSaveAllOriginalImages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Save all original images ($count)',
      one: 'Save original image',
    );
    return '$_temp0';
  }

  @override
  String get mediaAlreadySaved => 'Image already saved';

  @override
  String get mediaAlreadySavedMessage =>
      'You already saved this image to Photos. Save another copy?';

  @override
  String get mediaSaveAgain => 'Save again';

  @override
  String get detailAllImagesSaved => 'All images already saved';

  @override
  String detailAllImagesSavedMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'All $count images are already in Photos. Save them again?',
      two: 'Both images are already in Photos. Save them again?',
      one: 'This image is already in Photos. Save it again?',
    );
    return '$_temp0';
  }

  @override
  String get detailSomeImagesSaved => 'Some images already saved';

  @override
  String detailSaveUnsavedImages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Save unsaved images ($count)',
      one: 'Save unsaved image (1)',
    );
    return '$_temp0';
  }

  @override
  String detailSaveAllAgain(int count) {
    return 'Save all again ($count)';
  }

  @override
  String detailImagesSavePartial(int saved, int failed) {
    return 'Saved $saved, $failed failed';
  }

  @override
  String get mediaSavedToPhotos => 'Saved to photos';

  @override
  String get mediaSaveFailed => 'Save failed. Try again.';

  @override
  String get searchFollowingPosts => 'Following';

  @override
  String get searchProfilePosts => 'Search this profile';

  @override
  String get detailFromNotification => 'From notification';

  @override
  String get composerPhotoTooLarge => 'Each photo must be 25 MB or smaller.';

  @override
  String get composerOriginalPhoto => 'Original';

  @override
  String composerOriginalPhotoWithSize(String size) {
    return 'Original ($size)';
  }

  @override
  String get composerUnsupportedPhoto =>
      'Choose a JPG, PNG, GIF, WebP, or BMP photo.';

  @override
  String get composerPhotoUploadFailed =>
      'Photo upload failed. Check your connection and retry.';

  @override
  String get composerPhotoPickFailed =>
      'Couldn\'t read photos. Choose them again.';

  @override
  String get composerPhotoMembersOnly =>
      'Only Weibo members can attach photos. You can still send text.';

  @override
  String get composerPhotoAccessUnknown =>
      'Can\'t verify photo access. Retry or send text.';

  @override
  String get composerRemovePhoto => 'Remove photo';

  @override
  String get composerMention => '@';

  @override
  String get composerTopic => 'Topic';

  @override
  String get composerMentionSearch => 'Search people';

  @override
  String get composerTopicSearch => 'Search topics';

  @override
  String composerInsertTyped(String token) {
    return 'Insert $token';
  }

  @override
  String get composerAddPhotos => 'Add photos';

  @override
  String get composerVisibility => 'Audience';

  @override
  String get composerVisibilityFollowers => 'Followers';

  @override
  String get postVisibilityUnavailable =>
      'This post\'s audience can\'t be changed right now';

  @override
  String get postVisibilityChanged => 'This post has changed. Choose again';

  @override
  String get postVisibilityUnconfirmed =>
      'Result unconfirmed. Refresh to check first';

  @override
  String postVisibilityConfirm(String audience) {
    return 'Change to $audience?';
  }

  @override
  String get postVisibilityPublicWarning =>
      'This post and its comments, likes, and other interactions will become public.';

  @override
  String get postVisibilityApply => 'Change';

  @override
  String get postVisibilitySaved => 'Saved';

  @override
  String get composerVisibilityPublic => 'Public';

  @override
  String get composerVisibilityFriends => 'Friends circle';

  @override
  String get composerVisibilityPrivate => 'Only me';

  @override
  String get readingTextSize => 'Reading text size';

  @override
  String get readingTextPreview => 'Preview';

  @override
  String get readingTextSample =>
      'A quiet morning to read something worth keeping. [微笑]';

  @override
  String get readingTextSmall => 'Small';

  @override
  String get readingTextStandard => 'Standard';

  @override
  String get readingTextLarge => 'Large';

  @override
  String get readingTextExtraLarge => 'Extra large';

  @override
  String get readingTextSaveFailed => 'Couldn\'t save the reading text size';

  @override
  String get filterSelectedText => 'Filter selected text';

  @override
  String get keywordFilterAdded => 'Keyword filter added';

  @override
  String get keywordFilterFailed => 'Couldn\'t save keyword filters';

  @override
  String get removeKeywordFilter => 'Remove keyword';

  @override
  String get blockOnWeibo => 'Block on Weibo';

  @override
  String get blockOnWeiboConfirm =>
      'Blocking syncs to Weibo and unfollows this account if you follow it.';

  @override
  String get weiboBlockUnavailable =>
      'Unable to block on Weibo. Try again later.';

  @override
  String get cannotBlockYourOwnAccount =>
      'You can\'t block your own Weibo account';

  @override
  String get weiboBlockNeedsMatchingDesktopLogin =>
      'Sign in to Weibo on the web with your current account.';

  @override
  String get timelineImageLayoutSaveFailed =>
      'Couldn\'t save the image layout setting.';

  @override
  String get timelineImagePreferenceFailed =>
      'Couldn\'t save the image quality setting.';

  @override
  String get unableToLoadPleaseTryAgainLater => 'Couldn\'t load. Try again.';

  @override
  String get messageRequests => 'Message requests';

  @override
  String get retry => 'Retry';

  @override
  String get pressBackAgainToExit => 'Press back again to exit';

  @override
  String get noConversationsOnThisPage => 'No conversations on this page';

  @override
  String get subscriptions => 'Subscriptions';

  @override
  String get subscriptionsEmpty => 'No followed accounts';

  @override
  String get subscriptionAdd => 'Subscribe';

  @override
  String get subscriptionRemove => 'Unsubscribe';

  @override
  String get chatSearchContactsAndGroups => 'Search contacts and groups';

  @override
  String get chatDraftSaveFailed => 'Draft not saved. Try again.';

  @override
  String get chatDraftCleanupFailed => 'Sent. Draft could not be cleared.';

  @override
  String get chatAttachment => 'Attachment';

  @override
  String get chatPlay => 'Play';

  @override
  String get chatPause => 'Pause';

  @override
  String get chatPlaybackUnavailable => 'Unable to play';

  @override
  String get chatRemoveFile => 'Remove file';

  @override
  String get chatCreateGroup => 'New group';

  @override
  String get chatInviteMembers => 'Invite members';

  @override
  String get chatInvitePending => 'Invitation awaiting approval';

  @override
  String get chatOnlineResults => 'Online results';

  @override
  String get chatSearchOnlineFailed => 'Search failed. Try again.';

  @override
  String get chatGroupInfo => 'Group info';

  @override
  String get chatGroupMembers => 'Members';

  @override
  String get chatGroupRename => 'Rename group';

  @override
  String get chatGroupLeave => 'Leave group';

  @override
  String get chatGroupLeaveConfirm =>
      'You will stop receiving messages from this group.';

  @override
  String get chatGroupRemoveMember => 'Remove member';

  @override
  String get chatGroupMakeAdmin => 'Make admin';

  @override
  String get chatGroupRemoveAdmin => 'Remove admin role';

  @override
  String get chatGroupOwner => 'Owner';

  @override
  String get chatGroupAdmin => 'Admin';

  @override
  String get chatGroupName => 'Group name';

  @override
  String get chatGroupNameInvalid =>
      'Up to 15 Chinese characters or 30 letters';

  @override
  String get chatSearchContacts => 'Search contacts';

  @override
  String get chatClearSearch => 'Clear search';

  @override
  String get chatSearchNoLoadedMatches => 'No matches in loaded conversations';

  @override
  String get chatSearchNoMatches => 'No matching conversations';

  @override
  String get chatThreadSearch => 'Search chat history';

  @override
  String get chatThreadSearchNoLoadedMatches => 'No matches in loaded messages';

  @override
  String get chatThreadSearchNoMatches => 'No matching messages';

  @override
  String get noConversationsYet => 'No conversations yet';

  @override
  String get loadMoreConversations => 'Load more conversations';

  @override
  String get deliveryCouldNotBeConfirmedRefreshThe =>
      'Delivery unconfirmed. Refresh the chat before retrying.';

  @override
  String get unableToOpenLink => 'Unable to open link';

  @override
  String get webLink => 'Web link';

  @override
  String get thisMessageTypeIsNotSupportedYet =>
      'This message type is not supported yet';

  @override
  String get refreshMessages => 'Refresh messages';

  @override
  String get chatHistoryRefreshWarning =>
      'Refreshing may trigger an automatic reply from support.';

  @override
  String get chatCachedHistory => 'Saved messages';

  @override
  String get chatNoCachedHistory => 'No saved messages';

  @override
  String get retry2 => 'Retry';

  @override
  String get noMessagesYet => 'No messages yet';

  @override
  String get loadEarlierMessages => 'Load earlier messages';

  @override
  String get message => 'Message';

  @override
  String get sendMessage => 'Send message';

  @override
  String get unableToLoadNotificationsTryAgain =>
      'Unable to load notifications. Try again.';

  @override
  String reply0(String value0) {
    return 'Reply: $value0';
  }

  @override
  String get originalPostUnavailable => 'Original post unavailable';

  @override
  String get logInOrVerifyAccount => 'Sign in or verify account';

  @override
  String get noNotificationsYet => 'No notifications yet';

  @override
  String get loadMore => 'Load more';

  @override
  String get noMoreNotifications => 'No more notifications';

  @override
  String get mentions => 'Mentions';

  @override
  String get unableToVerifyWhichAccountTheseNotifications =>
      'Unable to verify which account these notifications belong to.';

  @override
  String get unableToLoadConversations => 'Couldn\'t load chats. Try again.';

  @override
  String get groupChat => 'Group chat';

  @override
  String get weiboUser => 'Weibo user';

  @override
  String get unableToLoadMessageHistory =>
      'Couldn\'t load chat history. Try again.';

  @override
  String get thisMessageFormatIsNotSupportedYet =>
      'This message format is not supported yet.';

  @override
  String get postsMentioningMe => 'Posts mentioning me';

  @override
  String get postsFromPeopleIFollow => 'Posts from people I follow';

  @override
  String get originalPosts => 'Original posts';

  @override
  String get commentsMentioningMe => 'Comments mentioning me';

  @override
  String get commentsFromPeopleIFollow => 'Comments from people I follow';

  @override
  String get received => 'Received';

  @override
  String get sent => 'Sent';

  @override
  String get repost => 'Repost';

  @override
  String get comment => 'Comment';

  @override
  String get like => 'Like';

  @override
  String get unableToLoadTheNextPageOf =>
      'Couldn\'t load more likes. Refresh to retry.';

  @override
  String get yourAccountHasChangedRefreshNotifications =>
      'Your account has changed. Refresh notifications.';

  @override
  String get unableToLoadLikesRefreshToTry =>
      'Unable to load likes. Refresh to try again.';

  @override
  String get unableToLoadTheNextPageRefresh =>
      'Couldn\'t load more notifications. Refresh to retry.';

  @override
  String get yourWebSessionHasExpiredPleaseLog =>
      'Your login expired. Sign in again.';

  @override
  String get theWebSessionsBelongToDifferentAccounts =>
      'The accounts differ. Sign in again.';

  @override
  String get noUsableNotificationDataWasReturned =>
      'Couldn\'t load notifications. Try again.';

  @override
  String get unableToReadNotificationsPleaseTryAgain =>
      'Couldn\'t load notifications. Try again.';

  @override
  String get unableToReadThisNotification =>
      'Couldn\'t display this notification.';

  @override
  String get thisNotificationIsMissingRequiredInformation =>
      'This notification couldn\'t be displayed.';

  @override
  String get likedYourComment => 'liked your comment';

  @override
  String get likedYourPost => 'liked your post';

  @override
  String get mentionedYouInAComment => 'mentioned you in a comment';

  @override
  String get mentionedYouInAPost => 'mentioned you in a post';

  @override
  String get commentedOnYourPost => 'commented on your post';

  @override
  String get unableToLoadTheNextPageTry =>
      'Couldn\'t load more notifications. Try again.';

  @override
  String get showHotSearchFeed => 'Show hot searches on the search page';

  @override
  String get searchScope => 'Search scope';

  @override
  String get searchHotSwitch => 'Switch trending chart';

  @override
  String get searchHotRealtime => 'Trending searches';

  @override
  String get searchHotEntertainment => 'Entertainment';

  @override
  String get searchHotSocial => 'Society';

  @override
  String get searchHotTechnology => 'Technology';

  @override
  String get searchHotLife => 'Lifestyle';

  @override
  String get searchHotSports => 'Sports';

  @override
  String get searchHotAcg => 'ACG';

  @override
  String get hideNavigationWhileScrolling => 'Hide navigation while scrolling';

  @override
  String get tapTheHeaderToScrollToTop => 'Tap the header to scroll to top';

  @override
  String get tapTheCurrentTabToScrollTo =>
      'Tap the current tab to scroll to top';

  @override
  String get doubleTapTheCurrentTabToRefresh =>
      'Double-tap the current tab to refresh';

  @override
  String get couldNotSaveSettingsChangesApplyUntil =>
      'Settings weren\'t saved. Active until the app closes.';

  @override
  String get unableToRefreshTryAgain => 'Unable to refresh. Try again.';

  @override
  String get couldNotSaveYourHomeFeedPreferences =>
      'Could not save your home feed preferences.';

  @override
  String get keepAtLeastOneBuiltInFeed =>
      'Keep at least one built-in feed enabled.';

  @override
  String get manageHomeFeeds => 'Manage home feeds';

  @override
  String get homeBoardsTitle => 'Home feeds';

  @override
  String get homeBoardsDefault => 'Built-in feeds';

  @override
  String get homeBoardsPinned => 'Pinned feeds';

  @override
  String get homeBoardsEdit => 'Edit';

  @override
  String get homeBoardsDone => 'Done';

  @override
  String get homeBoardsUnpin => 'Unpin feed';

  @override
  String get homeBoardsKeepOne => 'Keep at least one feed pinned.';

  @override
  String get dragToReorderEnableAFeedTo =>
      'Drag to reorder. Enable to show in the home menu.';

  @override
  String get weiboWebsite => 'Weibo website';

  @override
  String get dragToReorder => 'Drag to reorder';

  @override
  String get switchFeed => 'Switch feed';

  @override
  String get navigation => 'Navigation';

  @override
  String get home => 'Home';

  @override
  String get search => 'Search';

  @override
  String get notifications => 'Messages';

  @override
  String get me => 'Me';

  @override
  String get settings => 'Settings';

  @override
  String get comingSoon => 'Coming soon';

  @override
  String get showMembershipBadges => 'Show membership badges';

  @override
  String get appearance => 'Appearance';

  @override
  String get couldNotSaveThemePreferencePleaseTry =>
      'Could not save the theme. Please try again.';

  @override
  String get systemDefault => 'System default';

  @override
  String get light => 'Light';

  @override
  String get dark => 'Dark';

  @override
  String get useTheTopLeftMenuWhenDisabled =>
      'Use the top-left menu when disabled';

  @override
  String get navigationGestures => 'Navigation gestures';

  @override
  String get hideNavigationAsYouScrollDownThe =>
      'Scroll down to hide navigation; up to show it.';

  @override
  String get longPressTheHeartOnAPost => 'Hold the heart to like or unlike.';

  @override
  String get readingAndMedia => 'Reading and media';

  @override
  String get adjustTextSizeFeedDensityImageQuality =>
      'Adjust text size, feed density, image quality, and video playback.';

  @override
  String get muteAndFilter => 'Mute and filter';

  @override
  String get manageMutedKeywordsAccountsAndContentFilters =>
      'Manage muted keywords, accounts, and content filters.';

  @override
  String get notificationSettings => 'Notification settings';

  @override
  String get storageAndOfflineAccess => 'Storage and offline access';

  @override
  String get reportAProblem => 'Report a problem';

  @override
  String get previewAndCopyADiagnosticReport =>
      'Preview and copy a diagnostic report';

  @override
  String get logOut => 'Sign out';

  @override
  String get logOutOfWeibo => 'Sign out of Weibo?';

  @override
  String get thisRemovesSavedLoginsForBothWeibo =>
      'Signing out removes saved logins and offline messages from this device. You\'ll need to sign in again.';

  @override
  String get cancel => 'Cancel';

  @override
  String get clear => 'Clear';

  @override
  String get messagesAndGroups => 'Messages and groups';

  @override
  String get chatTab => 'Direct';

  @override
  String get likes => 'Likes';

  @override
  String get myPosts => 'My posts';

  @override
  String get weiboAccount => 'Weibo account';

  @override
  String get logInToWeibo => 'Sign in to Weibo';

  @override
  String get followingAndFollowers => 'Following and followers';

  @override
  String get bookmarksAndLikes => 'Bookmarks and likes';

  @override
  String get drafts => 'Drafts';

  @override
  String get accountAndLogin => 'Account & sign-in';

  @override
  String get seeWhoRecentlyFollowedYou => 'See who recently followed you.';

  @override
  String get openNavigationMenu => 'Open navigation menu';

  @override
  String get searchPostsAndPeople => 'Search posts and people';

  @override
  String get openMessagesAndGroups => 'Open messages and groups';

  @override
  String get search2 => 'Search';

  @override
  String get closeSearch => 'Close search';

  @override
  String get newPost => 'New post';

  @override
  String get notAvailableYet => 'Not available yet';

  @override
  String get back => 'Back';

  @override
  String upTo0Characters(int value0) {
    String _temp0 = intl.Intl.pluralLogic(
      value0,
      locale: localeName,
      other: 'Up to $value0 characters',
      one: 'Up to 1 character',
    );
    return '$_temp0';
  }

  @override
  String get weiboEmoji => 'Weibo emoji';

  @override
  String get recent => 'Recent';

  @override
  String get noEmojiAvailable => 'No emoji available';

  @override
  String get emojiYouUseWillAppearHere => 'Emoji you use will appear here';

  @override
  String get frequentlyUsed => 'Frequently used';

  @override
  String get other => 'Other';

  @override
  String get filmAndTv => 'Film and TV';

  @override
  String get doraemon => 'Doraemon';

  @override
  String get luoXiaohei => 'Luo Xiaohei';

  @override
  String get weibo => 'Weibo';

  @override
  String get thisHomeFeedIsNoLongerAvailable =>
      'This home feed is no longer available.';

  @override
  String get unableToOpenTheWeiboWebsite => 'Unable to open the Weibo website.';

  @override
  String get restoringYourLoginPleaseWait => 'Restoring login...';

  @override
  String get updatingYourLoginPleaseWait => 'Updating login...';

  @override
  String get couldNotClearThePreviousSessionTry =>
      'Couldn\'t clear the previous login. Retry before logging in.';

  @override
  String get noDraftsYet => 'No drafts yet';

  @override
  String get yourLoginHasChangedReopenTheComposer =>
      'Your login has changed. Reopen the composer.';

  @override
  String get postPublishedButTheDraftCouldNot =>
      'Post published, but the draft could not be removed.';

  @override
  String get couldNotSaveDraft => 'Could not save draft.';

  @override
  String get postPublished => 'Post published';

  @override
  String get unableToOpenDraftsTryAgainLater =>
      'Unable to open drafts. Try again later.';

  @override
  String get yourLoginHasChangedGoBackAnd =>
      'Your login changed. Go back and try again.';

  @override
  String get logInToViewMessages => 'Sign in to view messages';

  @override
  String get yourAccountHasChangedReturnToNotifications =>
      'Your account has changed. Return to notifications and reopen this page.';

  @override
  String get connectToTheInternetToVerifyYour =>
      'Connect to the internet to verify your login before sending.';

  @override
  String get connectToTheInternetToVerifyYour2 =>
      'Connect to the internet to verify your login before syncing notifications.';

  @override
  String get yourAccountHasChanged => 'Your account has changed.';

  @override
  String get youHaveBeenLoggedOutLocalFeed =>
      'Logged out. Saved logins and offline content cleared.';

  @override
  String get unableToClearYourLoginPleaseTry =>
      'Couldn\'t sign out. Try again.';

  @override
  String get restoringLogin => 'Restoring login...';

  @override
  String get loggedIn => 'Logged in';

  @override
  String get loginHasExpired => 'Your sign-in expired. Sign in again.';

  @override
  String get logInToSeePostsFromPeople =>
      'Sign in to see posts from people you follow';

  @override
  String get unableToVerifyLoginYourSavedLogin =>
      'Login unverified. Saved login retained.';

  @override
  String get searchFailedCheckYourConnectionAndTry =>
      'Search failed. Check your connection and retry.';

  @override
  String get enterASearchTerm => 'Enter a search term.';

  @override
  String get unableToReadSearchResultsTryAgain =>
      'Couldn\'t load results. Try again.';

  @override
  String get searchWeibo => 'Search Weibo';

  @override
  String get keywordsNameOrUserId => 'Keywords, name, or user ID';

  @override
  String get people => 'People';

  @override
  String searchResultsFor0(String value0) {
    return 'Search results for \"$value0\"';
  }

  @override
  String get logInOrVerify => 'Sign in or verify';

  @override
  String get searchForPostsOrSwitchToPeople =>
      'Enter keywords to find posts or people.';

  @override
  String get noResultsFound => 'No results found';

  @override
  String get noMoreResults => 'No more results';

  @override
  String get unableToLoadThisPostTryAgain =>
      'Unable to load this post. Try again.';

  @override
  String get unableToLoadTheListTryAgain =>
      'Unable to load the list. Try again.';

  @override
  String get reposted => 'Reposted';

  @override
  String get commentSent => 'Comment sent';

  @override
  String get actionFailedCheckTheResultBeforeTrying =>
      'Result unconfirmed. Refresh before retrying.';

  @override
  String get bookmarked => 'Bookmarked';

  @override
  String get bookmarkRemoved => 'Bookmark removed';

  @override
  String get unableToUpdateBookmarkTryAgain =>
      'Unable to update bookmark. Try again.';

  @override
  String get moreOptions => 'More options';

  @override
  String get removeBookmark => 'Remove bookmark';

  @override
  String get bookmark => 'Bookmark';

  @override
  String get repostingIsUnavailableForThisPost =>
      'Reposting is unavailable for this post';

  @override
  String get sort => 'Sort';

  @override
  String get latest => 'Latest';

  @override
  String get top => 'Top';

  @override
  String get defaultOrder => 'Default order';

  @override
  String emptyCategory(String value0) {
    return 'No $value0 yet';
  }

  @override
  String get youReAllCaughtUp => 'You\'re all caught up';

  @override
  String get hideReplies => 'Hide replies';

  @override
  String viewRepliesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'View $count replies',
      one: 'View 1 reply',
    );
    return '$_temp0';
  }

  @override
  String get retryLoadingReplies => 'Retry loading replies';

  @override
  String get noRepliesAvailable => 'No replies available';

  @override
  String get invalidCommentId => 'Invalid comment.';

  @override
  String get repost2 => 'Repost';

  @override
  String get writeACommentFirst => 'Write a comment first.';

  @override
  String get invalidPostId => 'Invalid post link.';

  @override
  String get pleaseWaitForThePreviousActionTo =>
      'Previous action in progress. Please wait.';

  @override
  String get logInToContinue => 'Sign in to continue.';

  @override
  String get yourLoginHasChangedTryAgain =>
      'Your login has changed. Try again.';

  @override
  String get yourLoginHasChangedRefreshToCheck =>
      'Your login has changed. Refresh to check the result.';

  @override
  String get actionFailedCheckYourLoginOrComplete =>
      'Action failed. Check your login or complete verification on the website.';

  @override
  String get logIn => 'Sign in';

  @override
  String get unableToLoadTheRequestedPostTry =>
      'Couldn\'t load this post. Try again.';

  @override
  String get viewFullText => 'Read full post';

  @override
  String get fullTextUnavailable => 'Full text unavailable';

  @override
  String get couldNotLoadTheFullPostShowing =>
      'Full post unavailable. Pull down to retry.';

  @override
  String get unableToSortCommentsByTimeWithout =>
      'Unable to sort comments by time without the author\'s details.';

  @override
  String get time => 'Time';

  @override
  String get timeSortingIsUnavailableForThisPost =>
      'Time sorting is unavailable for this post.';

  @override
  String get unableToReadTheListPleaseTry => 'Can\'t read this list right now.';

  @override
  String get theResponseIsMissingRequiredInformationTry =>
      'Couldn\'t load this list completely. Try again later.';

  @override
  String replyTo(String username) {
    return 'Reply to $username';
  }

  @override
  String get replySent => 'Reply sent';

  @override
  String get reply => 'Reply';

  @override
  String get loadMoreReplies => 'Load more replies';

  @override
  String get liked => 'Liked';

  @override
  String get detailActionLike => 'Like';

  @override
  String get detailActionLiked => 'Liked';

  @override
  String get longPressToInteract => 'Long press to interact';

  @override
  String get sendingFailedCheckTheResultBeforeTrying =>
      'Sending failed. Check the result before trying again.';

  @override
  String get sending => 'Sending...';

  @override
  String get send => 'Send';

  @override
  String get addACommentOptional => 'Add a comment (optional)';

  @override
  String writeA0(String value0) {
    return 'Write a $value0';
  }

  @override
  String get following => 'Following';

  @override
  String get followers => 'Followers';

  @override
  String get unableToLoadUsers => 'Couldn\'t load accounts. Try again.';

  @override
  String get unableToReadUserDetails =>
      'Couldn\'t load profile details. Try again.';

  @override
  String get unableToLoadTryAgain => 'Unable to load. Try again.';

  @override
  String get invalidUserId => 'Invalid account ID.';

  @override
  String get unableToLoadThisProfileTryAgain =>
      'Couldn\'t load profile. Try again.';

  @override
  String get theReturnedProfileDoesNotMatchThis =>
      'Couldn\'t load this profile. Try again.';

  @override
  String get postsAreUnavailableForThisUser =>
      'This user\'s posts are unavailable.';

  @override
  String get unableToLoadThisProfileTryAgain2 =>
      'Unable to load this profile. Try again.';

  @override
  String get postsAreUnavailableForThisUser2 =>
      'This user\'s posts are unavailable.';

  @override
  String get noPostsAvailable => 'No posts available';

  @override
  String get noMorePosts => 'No more posts';

  @override
  String verified0(String value0) {
    return 'Verified: $value0';
  }

  @override
  String followers0(String value0) {
    return 'Followers $value0';
  }

  @override
  String following0(String value0) {
    return 'Following $value0';
  }

  @override
  String interactions0(String value0) {
    return 'Interactions $value0';
  }

  @override
  String posts0(String value0) {
    return 'Posts $value0';
  }

  @override
  String get thisVideoCanOnlyBeViewedOn =>
      'Watch this video on its original page.';

  @override
  String get unableToPlayThisVideoTryAgain =>
      'Playback failed. Retry or open the original page.';

  @override
  String get unableToOpenTheVideoPageTry =>
      'Unable to open the video page. Try again later.';

  @override
  String get openOriginalVideo => 'Open original video';

  @override
  String get pause => 'Pause';

  @override
  String get play => 'Play';

  @override
  String get noBookmarksYet => 'No bookmarks yet';

  @override
  String get noLikedPostsYet => 'No liked posts yet';

  @override
  String get unableToLoadChannelsCheckYourLogin =>
      'Couldn\'t load channels. Check login and retry.';

  @override
  String get popular => 'Popular';

  @override
  String get rankings => 'Rankings';

  @override
  String get thisChannelIsCurrentlyUnavailable =>
      'This channel is unavailable.';

  @override
  String get thisChannelIsMissingTheInformationNeeded =>
      'Can\'t open this channel right now.';

  @override
  String get unableToLoadCheckYourConnectionAnd =>
      'Unable to load. Check your connection and try again.';

  @override
  String get noPostsYet => 'No posts yet';

  @override
  String get logInToViewPosts => 'Sign in to view posts';

  @override
  String get logInToSeeYourFollowingFeed =>
      'Sign in for followed posts, or choose Trending in the home menu.';

  @override
  String get retry3 => 'Retry';

  @override
  String get unableToLoad => 'Unable to load';

  @override
  String get readyToBrowse => 'Ready to browse';

  @override
  String get noContentReturnedPullDownToRefresh =>
      'No posts. Pull down to refresh.';

  @override
  String get pullDownToLoadNewPosts => 'Pull down to load new posts.';

  @override
  String get refresh => 'Refresh';

  @override
  String get noMorePosts2 => 'No more posts';

  @override
  String get logInToViewYourFollowingFeed =>
      'Sign in to view your following feed.';

  @override
  String get unableToLoadYourFollowingFeedCheck =>
      'Couldn\'t load your following feed. Try again.';

  @override
  String get playVideo => 'Play video';

  @override
  String get unableToVerifyLikeStatusLogIn =>
      'Unable to verify like status. Sign in or refresh the post before trying again.';

  @override
  String get repostingIsUnavailableForThisPost2 =>
      'Reposting is unavailable for this post.';

  @override
  String get yourLoginHasChangedReopenTheComposer2 =>
      'Your login changed. Reopen the composer.';

  @override
  String get w => 'W';

  @override
  String get longImage => 'Long image';

  @override
  String get weiboVideo => 'Weibo video';

  @override
  String get unableToFindPostsInTheResponse =>
      'Couldn\'t load posts. Try again later.';

  @override
  String get pleaseLogInAgainOrCompleteVerification =>
      'Please sign in again or complete verification on the login page.';

  @override
  String get noUsableContentReturnedTryAgainLater =>
      'Couldn\'t load content. Check your sign-in or try again later.';

  @override
  String todayAt(String time) {
    return 'Today $time';
  }

  @override
  String get myLikes => 'My likes';

  @override
  String get unableToVerifyTheDesktopLoginFor =>
      'Sign in again with your current account.';

  @override
  String unableToLoad0(String value0) {
    return 'Unable to load $value0.';
  }

  @override
  String unableToRead0(String value0) {
    return 'Unable to read $value0.';
  }

  @override
  String get imageFailedToLoadTapToRetry =>
      'Image failed to load. Tap to retry';

  @override
  String get viewOriginal => 'View original';

  @override
  String get latest2 => 'Latest';

  @override
  String get following2 => 'Following';

  @override
  String get forYou => 'For you';

  @override
  String get trending => 'Trending';

  @override
  String get favorites => 'Special Follows';

  @override
  String get friends => 'Friends Circle';

  @override
  String get privateFollows => 'Private follows';

  @override
  String get originalPosts2 => 'Original posts';

  @override
  String get followingVideos => 'Following videos';

  @override
  String get nearby => 'Nearby';

  @override
  String get society => 'Society';

  @override
  String get technology => 'Technology';

  @override
  String get celebrities => 'Celebrities';

  @override
  String get movies => 'Movies';

  @override
  String get music => 'Music';

  @override
  String get gadgets => 'Gadgets';

  @override
  String get cars => 'Cars';

  @override
  String get gaming => 'Gaming';

  @override
  String get nearbyDesktop => 'Nearby (web)';

  @override
  String get superTopics => 'Super Topics';

  @override
  String get vPosts => 'V+ posts';

  @override
  String get groupPosts => 'Group posts';

  @override
  String get popularDesktop => 'Popular (web)';

  @override
  String get topPostsDesktop => 'Top posts (web)';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get twoDaysAgo => 'Two days ago';

  @override
  String get thisWeek => 'This week';

  @override
  String get men => 'Men';

  @override
  String get women => 'Women';

  @override
  String get mutualFollows => 'Mutual follows';

  @override
  String get video => 'Video';

  @override
  String get defaultGroup => 'Default group';

  @override
  String get myGroups => 'My groups';

  @override
  String get myChannels => 'My channels';

  @override
  String get suggestedChannels => 'Suggested channels';

  @override
  String message0desktop(String value0) {
    return '$value0 (web)';
  }

  @override
  String get thisChannelIsCurrentlyUnavailable2 =>
      'This channel is currently unavailable.';

  @override
  String get yourFavoritesGroupIsCurrentlyUnavailable =>
      'Your Special Follows group is currently unavailable.';

  @override
  String get logInToViewFollowingGroups => 'Sign in to view following groups.';

  @override
  String get yourDesktopLoginBelongsToADifferent =>
      'The signed-in account differs.';

  @override
  String get thisFollowingFeedIsCurrentlyUnavailable =>
      'This following feed is currently unavailable.';

  @override
  String get thisFeedOpensOnTheWeiboWebsite =>
      'This feed opens on the Weibo website.';

  @override
  String get trendingSearches => 'Trending searches';

  @override
  String get ranking => 'Ranking';

  @override
  String get rank => 'Rank';

  @override
  String get unknown => 'Unknown';

  @override
  String get notProvided => 'Not provided';

  @override
  String get weiboClientDiagnosticReport => 'Weibo client diagnostic report';

  @override
  String get reportFormat1 => 'Report format: 1';

  @override
  String get reportFormat2 => 'Report format: 2';

  @override
  String nativeDiagnosticEvents(int count) {
    return 'Native and runtime incidents ($count):';
  }

  @override
  String appVersion0(String value0) {
    return 'App version: $value0';
  }

  @override
  String system01(String value0, String value1) {
    return 'System: $value0 $value1';
  }

  @override
  String generated0(String value0) {
    return 'Generated: $value0';
  }

  @override
  String stepsToReproduce0(String value0) {
    return 'Steps to reproduce: $value0';
  }

  @override
  String expectedResult0(String value0) {
    return 'Expected result: $value0';
  }

  @override
  String actualResult0(String value0) {
    return 'Actual result: $value0';
  }

  @override
  String recentDiagnosticEvents0(String value0) {
    return 'Recent diagnostic events ($value0):';
  }

  @override
  String get noRecordsYet => 'No records yet';

  @override
  String get reportPreview => 'Report preview';

  @override
  String get backToEdit => 'Back to edit';

  @override
  String get copyDiagnosticReport => 'Copy diagnostic report';

  @override
  String get reportCopied => 'Copied';

  @override
  String get unableToCreateOrCopyTheReport =>
      'Unable to create or copy the report. Try again.';

  @override
  String get theReportIncludesRecentDiagnosticsWithSensitive =>
      'Reports include redacted diagnostics. Leave out account details, passwords, and personal information.';

  @override
  String get stepsToReproduce => 'Steps to reproduce';

  @override
  String get expectedResult => 'Expected result';

  @override
  String get actualResult => 'Actual result';

  @override
  String get previewReport => 'Preview report';

  @override
  String get loginDetectionIsUnavailableGoBackAnd =>
      'Login detection is unavailable. Go back and reopen the login page.';

  @override
  String get diagnosticsCouldNotLoadRestartTheApp =>
      'Couldn\'t load diagnostics. Restart the app.';

  @override
  String get unableToConfirmDiagnosticSettingsCloseAnd =>
      'Setting unconfirmed. Reopen the sign-in page.';

  @override
  String get unableToEnableDiagnosticsCollectionHasBeen =>
      'Couldn\'t start diagnostics. Try again.';

  @override
  String loginRequests0(String value0) {
    return 'Login requests: $value0\n';
  }

  @override
  String loginHttpStatus0(String value0) {
    return 'Login HTTP status: $value0\n';
  }

  @override
  String get notRecorded => 'Not recorded';

  @override
  String weiboResponseCode0(String value0) {
    return 'Weibo response code: $value0\n';
  }

  @override
  String verificationStage0(String value0) {
    return 'Verification stage: $value0\n';
  }

  @override
  String pageRedirect0(String value0) {
    return 'Page redirect: $value0';
  }

  @override
  String get noFailureRecorded => 'No failure recorded';

  @override
  String get desktopLoginSavedMobileLoginHasNot =>
      'Web sign-in complete. Continue verification.';

  @override
  String get completeLoginOnTheDesktopWeiboWebsite =>
      'Sign in on the web page.';

  @override
  String get logInOnTheWebsiteThisPage =>
      'Sign in on the website. This page closes automatically when login succeeds.';

  @override
  String get verifyingLogin => 'Verifying login...';

  @override
  String get loggedInSavingYourSession => 'Saving your login...';

  @override
  String get loginVerifiedButItCouldNotBe =>
      'Login verified, but it could not be saved securely. Retrying...';

  @override
  String get unableToVerifyLoginCheckYourConnection =>
      'Unable to verify login. Check your connection.';

  @override
  String get loggedInSuccessfully => 'Logged in successfully';

  @override
  String get unableToLoadTheLoginPageReturn =>
      'Couldn\'t load the sign-in page. Try again.';

  @override
  String unableToLoadTheLoginPageHttp(String statusCode) {
    return 'Unable to load the login page (HTTP $statusCode). Return to Weibo and try again.';
  }

  @override
  String get logInToWeibo2 => 'Sign in to Weibo';

  @override
  String get desktopWeiboLogin => 'Web sign-in';

  @override
  String get reloadPage => 'Reload page';

  @override
  String get useTheSameAccountAsYourMobile =>
      'Sign in with the same Weibo account.';

  @override
  String loginDiagnostics0(String value0) {
    return 'Login diagnostics ($value0)';
  }

  @override
  String get offByDefault => 'Off by default';

  @override
  String get messageOn => 'On';

  @override
  String get unconfirmed => 'Unconfirmed';

  @override
  String get recordLoginDiagnosticsTemporarily =>
      'Record login diagnostics temporarily';

  @override
  String get alsoWritesToTheFlutterDebugConsole =>
      'Also writes to the Flutter debug console. Records status codes and verification stages only, never accounts, passwords, cookies, or response bodies.';

  @override
  String get closeAndReopenTheLoginPageTo =>
      'Reopen the sign-in page to confirm recording stopped.';

  @override
  String get loginDiagnosticsCopiedWithoutAccountInformation => 'Copied';

  @override
  String get copyDiagnostics => 'Copy diagnostics';

  @override
  String get verifyMobileLogin => 'Continue verification';

  @override
  String desktopLoginSaved0(String value0) {
    return 'Web sign-in complete. $value0';
  }

  @override
  String get verifyMobileSession => 'Verify login';

  @override
  String get returnToWeiboAndRetry => 'Return to Weibo and retry';

  @override
  String get useDesktopLogin => 'Sign in on the web';

  @override
  String get mobileWeibo => 'Mobile Weibo';

  @override
  String get desktopWeibo => 'Desktop Weibo';

  @override
  String get unableToRestoreWebviewCookiesYourSaved =>
      'Couldn\'t restore your login. Your login details are saved.';

  @override
  String get readingTheAppSSavedWebSession => 'Reading saved login...';

  @override
  String get preparingWebSession => 'Opening sign-in...';

  @override
  String get sessionLoadedButCouldNotBeSaved =>
      'Couldn\'t save your login. Try again.';

  @override
  String get sessionSavedSecurelyLoginStillNeedsTo =>
      'Login saved securely. Verification pending.';

  @override
  String get noSavedSessionPleaseLogInFirst => 'Sign in first.';

  @override
  String get unableToReadYourSavedLoginIt =>
      'Couldn\'t read saved login. It is retained. Retry.';

  @override
  String get updatingTheWebSessionReturnToThe =>
      'Updating your login. Try again shortly.';

  @override
  String noSaved0SessionOpenTheLogin(String value0) {
    return 'No saved $value0 session. Open the login page first.';
  }

  @override
  String get clearingWebSession => 'Clearing login details...';

  @override
  String get unableToClearWebSessionTryAgain =>
      'Couldn\'t clear your login. Try again.';

  @override
  String get unableToFullyClearTheSessionTry =>
      'Some login details remain. Try again.';

  @override
  String get sessionClearedReopenTheWeiboWebsite =>
      'Login cleared. Reopen Weibo.';

  @override
  String get unableToClearWebSessionTryAgain2 =>
      'Couldn\'t clear your login. Try again.';

  @override
  String get unableToStartAGuestSessionTry =>
      'Guest access is unavailable. Try again or sign in.';

  @override
  String get thisAddressIsOutsideTheCurrentWeibo => 'Can\'t open this link.';

  @override
  String get unableToReadYourSavedLoginTry =>
      'Couldn\'t read your login. Try again.';

  @override
  String get requestTimedOutCheckYourConnectionAnd =>
      'Request timed out. Check your connection and try again.';

  @override
  String get unableToConnectToWeiboCheckYour =>
      'Unable to connect to Weibo. Check your connection and try again.';

  @override
  String get networkRequestFailedTryAgainOrCheck => 'Network error. Try again.';

  @override
  String get actionsCannotBeSubmittedToThisAddress =>
      'This action isn\'t supported on this page.';

  @override
  String get yourLoginHasChangedTryAgain2 => 'Your login changed. Try again.';

  @override
  String get yourLoginHasChangedRefreshToCheck2 =>
      'Your login changed. Refresh to check the result.';

  @override
  String get unableToConfirmTheResultRefreshBefore =>
      'Unable to confirm the result. Refresh before trying again to avoid sending twice.';

  @override
  String get unableToConnectToWeiboTheAction =>
      'Unable to connect to Weibo. The action was not sent.';

  @override
  String http0NoContentReturnedCheckYour(String statusCode) {
    return 'HTTP $statusCode: No content returned. Check your login or try again later.';
  }

  @override
  String get unexpectedResponseFormatExpectedAJsonObject =>
      'Couldn\'t read the content. Try again.';

  @override
  String get aWebpageWasReturnedOpenTheLogin =>
      'Sign in again or complete verification.';

  @override
  String get noLoginRequestRecorded => 'No login request recorded.';

  @override
  String get loginRequestSentWaitingForWeibo =>
      'Login request sent. Waiting for Weibo.';

  @override
  String get readingWeiboLoginConfiguration =>
      'Reading Weibo login configuration.';

  @override
  String get noValidResponseReceivedTheRequestMay =>
      'Connection failed. Try again.';

  @override
  String get weiboLoginConfigurationReceived =>
      'Weibo login configuration received.';

  @override
  String get unableToConfirmWeiboLoginConfiguration =>
      'Unable to confirm Weibo login configuration.';

  @override
  String get weiboRequiresAdditionalVerificationLoginIsNot =>
      'Weibo requires additional verification. Login is not complete.';

  @override
  String get redirectReceivedWaitingToReturnToWeibo =>
      'Verifying your login...';

  @override
  String get loginIsNotCompleteCheckTheResponse =>
      'Sign-in incomplete. Try again.';

  @override
  String get unableToRestoreLogin => 'Couldn\'t restore your login.';

  @override
  String get loginIdentityNotVerified => 'Login identity not verified.';

  @override
  String get unexpectedLoginResponseFormat =>
      'Couldn\'t verify your login. Try again.';

  @override
  String get language => 'Language';

  @override
  String get appLanguage => 'App language';

  @override
  String get languageChinese => '简体中文';

  @override
  String get languageEnglish => 'English';

  @override
  String get couldNotSaveLanguagePreferencePleaseTry =>
      'Could not save language preference. Please try again.';

  @override
  String labelWithValue(String value0, String value1) {
    return '$value0 $value1';
  }

  @override
  String get deleted => 'Deleted';

  @override
  String get noCommentsYet => 'No comments yet';

  @override
  String get noRepostsYet => 'No reposts yet';

  @override
  String get noLikesYet => 'No likes yet';

  @override
  String get viewHighResolutionImage => 'View high-resolution image';

  @override
  String get justNow => 'Just now';

  @override
  String message0minago(int value0) {
    String _temp0 = intl.Intl.pluralLogic(
      value0,
      locale: localeName,
      other: '$value0 min ago',
      one: '1 min ago',
    );
    return '$_temp0';
  }

  @override
  String message0hrago(int value0) {
    String _temp0 = intl.Intl.pluralLogic(
      value0,
      locale: localeName,
      other: '$value0 hr ago',
      one: '1 hr ago',
    );
    return '$_temp0';
  }

  @override
  String message0daysago(int value0) {
    String _temp0 = intl.Intl.pluralLogic(
      value0,
      locale: localeName,
      other: '$value0 days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String get writeSomething => 'Write something...';

  @override
  String yesterday0(String value0) {
    return 'Yesterday $value0';
  }

  @override
  String twoDaysAgo0(String value0) {
    return 'Two days ago $value0';
  }

  @override
  String get readingHistory => 'Reading history';

  @override
  String get noReadingHistory => 'No reading history yet';

  @override
  String get clearReadingHistoryQuestion => 'Clear reading history?';

  @override
  String get continueTimelineGap => 'Load more';

  @override
  String get timelineGapUnavailable => 'Posts unavailable here';

  @override
  String get timelineRefreshPageLimit => 'Pages loaded per refresh';

  @override
  String get offlineStorageLimit => 'Offline storage limit';

  @override
  String offlineStorageUsage(String size) {
    return '$size MB used';
  }

  @override
  String offlineStorageMb(int size) {
    return '$size MB';
  }

  @override
  String get offlineStorageOneGb => '1 GB';

  @override
  String get editPost => 'Edit post';

  @override
  String get deletePost => 'Delete post';

  @override
  String get deletePostQuestion => 'Delete this post?';

  @override
  String get deletePostWarning => 'This cannot be undone.';

  @override
  String get postDeleted => 'Deleted';

  @override
  String get postSaved => 'Saved';

  @override
  String get ownPostOnly => 'You can only change your own posts';

  @override
  String get postEditUnavailable =>
      'This post must be edited on the Weibo website';

  @override
  String get postChangedReopenEditor =>
      'This post has changed. Reopen the editor.';

  @override
  String get postEditNeedsDesktopSession => 'Complete web sign-in first.';

  @override
  String get commentOptions => 'Comment options';

  @override
  String get saveChanges => 'Save';

  @override
  String get unlike => 'Unlike';

  @override
  String get followUser => 'Follow';

  @override
  String get unfollowUser => 'Unfollow';

  @override
  String get unfollowUserQuestion => 'Unfollow this account?';

  @override
  String get followingUser => 'Following';

  @override
  String get followStateUnavailable =>
      'Could not verify follow status. Refresh and try again.';

  @override
  String get followStateChanged =>
      'Follow status changed. Refresh and try again.';

  @override
  String get followResultUnconfirmed =>
      'Could not confirm the result. Refresh to check.';

  @override
  String get cannotFollowYourself => 'You cannot follow yourself.';

  @override
  String get newFollowers => 'New followers';

  @override
  String get noNewFollowers => 'No new followers';

  @override
  String get unableToLoadNewFollowers =>
      'Could not load new followers. Try again.';

  @override
  String get superTopicDiscover => 'Discover';

  @override
  String get superTopicFollowing => 'Followed';

  @override
  String get superTopicSearchHint => 'Search Super Topics';

  @override
  String get superTopicEmpty => 'No Super Topics yet';

  @override
  String get superTopicUnavailable => 'Super Topic unavailable';

  @override
  String get unableToLoadSuperTopic => 'Couldn\'t load Super Topic. Try again.';

  @override
  String get superTopicNotice => 'Notice';

  @override
  String get superTopicRules => 'Rules';

  @override
  String get superTopicOffline => 'Saved copy - refresh to update';

  @override
  String get superTopicCheckIn => 'Check in';

  @override
  String get superTopicCheckedIn => 'Checked in today';

  @override
  String get superTopicPublish => 'Post to Super Topic';

  @override
  String get superTopicActionUnavailable =>
      'This action is unavailable. Refresh to check current permissions.';

  @override
  String get superTopicSyncToProfile => 'Also post to my profile';

  @override
  String get superTopicUnfollowQuestion => 'Unfollow this supertopic?';

  @override
  String get superTopicUnfollowed => 'Unfollowed';

  @override
  String get filterPlaceholder => 'Show filtered placeholders';

  @override
  String get filterPlaceholderHelp =>
      'Show placeholders to view filtered posts once.';

  @override
  String get filterReposts => 'Reposts';

  @override
  String get filterImages => 'With images';

  @override
  String get filterVideos => 'With video';

  @override
  String get filterTextOnly => 'Text only';

  @override
  String get filterAccounts => 'Locally muted accounts';

  @override
  String get filterAccountsHelp =>
      'Add from profile menus. Applies only in this app.';

  @override
  String get filterMuteAccount => 'Mute account';

  @override
  String get filterUnmuteAccount => 'Unmute account';

  @override
  String get filterAccountMuted => 'Account muted';

  @override
  String get filterAccountUnmuted => 'Account unmuted';

  @override
  String get filterViewOnce => 'View once';

  @override
  String get filterAddKeyword => 'Add keyword';

  @override
  String get filterKeywordHint => 'Text to filter';

  @override
  String get filterSaving => 'Saving...';

  @override
  String get filterSaveFailed => 'Couldn\'t save. Try again.';

  @override
  String get weiboBlockedUsers => 'Weibo blocked accounts';

  @override
  String get unblockUser => 'Unblock';

  @override
  String get noBlockedUsers => 'No blocked accounts';

  @override
  String get profileBlocked => 'You blocked this account';

  @override
  String get profileBlockedBy =>
      'This account has restricted interactions with you';

  @override
  String filteredKeyword(String value) {
    return 'Filtered - $value';
  }

  @override
  String filteredAccount(String value) {
    return 'Muted - $value';
  }

  @override
  String filteredContentType(String value) {
    return 'Filtered - $value';
  }

  @override
  String unblockUserConfirm(String value) {
    return 'Unblock $value?';
  }

  @override
  String get profileSectionMore => 'View more';

  @override
  String get profileSectionOpenWeb => 'Open on Weibo';

  @override
  String get profileSectionUnsupported => 'Open this section on Weibo';

  @override
  String get profileLikedVideos => 'Liked videos';

  @override
  String get livePhotoLabel => 'Live Photo';

  @override
  String get livePhotoPlaybackHint => 'Touch and hold to play';

  @override
  String get mediaLivePhotoSaved => 'Live Photo saved';

  @override
  String get mediaMotionPhotoSaved => 'Motion Photo saved';

  @override
  String get mediaPhotoPermission => 'Allow photo access to save';

  @override
  String get mediaFormatUnsupported => 'This format can\'t be saved yet';

  @override
  String get mediaTooLarge => 'File is too large to save';

  @override
  String get mediaDownloadFailed => 'Download failed. Try again.';

  @override
  String get subscriptionManage => 'Manage subscriptions';

  @override
  String get subscriptionSearchHint => 'Search accounts';

  @override
  String get subscriptionIncludeSpecial => 'Include Special Follows';

  @override
  String get subscriptionSaveFailed => 'Couldn\'t save. Try again.';

  @override
  String get profileViewCover => 'View cover';

  @override
  String get offlineLibrary => 'Offline saves';

  @override
  String get offlineAndHistory => 'Offline & history';

  @override
  String get offlineDownload => 'Save offline';

  @override
  String get offlineDownloaded => 'Saved offline';

  @override
  String get offlineDownloading => 'Saving offline';

  @override
  String get offlineDownloadPaused => 'Paused';

  @override
  String get offlineDownloadFailed => 'Couldn\'t save offline';

  @override
  String get offlineEmpty => 'No posts saved offline';

  @override
  String get offlineSearch => 'Search offline saves';

  @override
  String get offlineStorageFull =>
      'Remove some offline saves or raise the storage limit';

  @override
  String get offlineUnsupported => 'This media can\'t be saved offline';

  @override
  String get offlineClearCache => 'Clear cache';

  @override
  String get offlineKeepSaved => 'Keeps posts and media saved offline';

  @override
  String get offlineStorageReading => 'Posts & profiles';

  @override
  String get offlineStorageMedia => 'Images & videos';

  @override
  String get offlineStorageMessages => 'Messages';

  @override
  String get offlineStorageDownloads => 'Media saved offline';

  @override
  String get offlineRemoveDownload => 'Remove from offline saves';

  @override
  String get offlineSaveFailed => 'Couldn\'t save. Try again.';

  @override
  String offlineSizeMb(String size) {
    return '$size MB';
  }

  @override
  String get offlineDownloadChanged => 'Update needed';

  @override
  String get notificationEnable => 'Receive system notifications';

  @override
  String get notificationInAppBadges => 'In-app badges';

  @override
  String get notificationInAppBadgesSubtitle =>
      'Show unread dots and counts on the bottom bar, Messages, and Me';

  @override
  String get notificationMutedChatBadge =>
      'Badges for muted chats and disabled categories';

  @override
  String get notificationMutedChatBadgeGray => 'Muted gray count';

  @override
  String get notificationMutedChatBadgeHidden => 'Hide row badge';

  @override
  String get notificationComments => 'Comments';

  @override
  String get notificationLikes => 'Likes';

  @override
  String get notificationMentions => 'Mentions';

  @override
  String get notificationFollowers => 'New followers';

  @override
  String get notificationDirect => 'Direct messages';

  @override
  String get notificationGroups => 'Group chats';

  @override
  String get notificationWifiOnly => 'Check on Wi-Fi only';

  @override
  String get notificationPermissionOff => 'System notifications are off';

  @override
  String get notificationOpenSettings => 'System settings';

  @override
  String get notificationSaveFailed => 'Couldn\'t save settings. Try again.';

  @override
  String get notificationSendTest => 'Send test notification';

  @override
  String get notificationTestTitle => 'Test notification';

  @override
  String get notificationTestSent => 'Test notification sent';

  @override
  String get notificationTestFailed =>
      'Couldn\'t send the test notification. Try again.';

  @override
  String get notificationKeepAlive => 'Background keep-alive';

  @override
  String get notificationKeepAliveSubtitle =>
      'Shows a low-priority status bar notification and checks every 2-10 minutes as needed.';

  @override
  String get notificationQuietHours => 'Quiet hours (01:00-08:00)';

  @override
  String get notificationAutoStart => 'Auto-start management';

  @override
  String get notificationBackgroundNote => 'Background checks may be delayed.';

  @override
  String notificationUnreadCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count unread messages',
      one: '1 unread message',
    );
    return '$_temp0';
  }

  @override
  String notificationFollowerCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new followers',
      one: '1 new follower',
    );
    return '$_temp0';
  }

  @override
  String get chatPhotoUnsupported => 'Choose a JPG, PNG or GIF image.';

  @override
  String get chatPhotoTooLarge => 'Images must be under 5 MB.';

  @override
  String get notificationRemoteTitle => 'Weibo reminder display';

  @override
  String get notificationRemoteNote => 'Follows Weibo settings';

  @override
  String get notificationRemoteNumber => 'Numbers';

  @override
  String get notificationRemoteDot => 'Dot';

  @override
  String get notificationRemoteFollowing =>
      'Numbers for following / Dot for others';

  @override
  String get notificationRemoteUnknown => 'Unavailable';

  @override
  String get notificationRemoteCached => 'Saved settings - Refresh failed';

  @override
  String get notificationRemoteFailed => 'Couldn\'t load Weibo settings';

  @override
  String get notificationRemoteRefresh => 'Refresh Weibo settings';

  @override
  String get notificationRemoteFollowingNote =>
      'Following-only counts are unavailable; a dot is shown.';

  @override
  String get notificationRemoteUnfollow => 'Messages from others';

  @override
  String get notificationRemoteReceive => 'Receive';

  @override
  String get notificationRemoteReject => 'Do not receive';

  @override
  String get notificationRemotePlacement => 'Message placement';

  @override
  String get notificationRemoteInbox => 'Chat list';

  @override
  String get notificationRemoteSeparate => 'Separate inbox';

  @override
  String get notificationRemoteDmDisplay => 'Message requests badge';

  @override
  String get notificationRemoteGroupReceive => 'Group notices';

  @override
  String get notificationRemoteGroupDisplay => 'Group notice display';

  @override
  String get notificationRemoteProtected => 'Managed by Weibo protection mode';

  @override
  String get notificationLocalTitle => 'Notification channels';

  @override
  String get notificationRemoteLogin => 'Sign in to view';

  @override
  String get notificationRemoteSaved => 'Saved settings';

  @override
  String get identityVerified => 'Verified account';

  @override
  String get identityInactive => 'Inactive verification';

  @override
  String get identityMember => 'Member';

  @override
  String identityVipLevel(int level) {
    return 'VIP $level';
  }

  @override
  String identitySvipLevel(int level) {
    return 'SVIP $level';
  }

  @override
  String get share => 'Share';

  @override
  String get shareToChat => 'Send in Weibo';

  @override
  String get shareCopyText => 'Copy text';

  @override
  String get feedNotInterested => 'Not interested';

  @override
  String get feedNotInterestedSaved => 'Feedback sent';

  @override
  String get feedBlock => 'Mute';

  @override
  String get feedBlockLocalHelp => 'Applies in this app only';

  @override
  String get shareCopyPostBody => 'Copy post text';

  @override
  String get shareCopyLink => 'Copy link';

  @override
  String get shareMore => 'More sharing';

  @override
  String get shareCopied => 'Copied';

  @override
  String get shareFailed => 'Couldn\'t share. Try again.';

  @override
  String get shareChooseChat => 'Choose conversation';

  @override
  String shareSendTo(String name) {
    return 'Send to $name';
  }

  @override
  String get shareSendFailed => 'Send unconfirmed. Check the conversation.';

  @override
  String get shareImage => 'Share image';

  @override
  String get shareVideo => 'Share video';

  @override
  String get shareAccountChanged =>
      'Account changed. Choose the conversation again.';

  @override
  String get shareSent => 'Sent';

  @override
  String get chatAddAttachment => 'Add attachment';

  @override
  String get chatAttachPhoto => 'Photo';

  @override
  String get chatAttachFile => 'File';

  @override
  String get pinPost => 'Pin';

  @override
  String get unpinPost => 'Unpin';

  @override
  String get postPinSaved => 'Post pinned';

  @override
  String get postPinRemoved => 'Post unpinned';

  @override
  String get postPinUnavailable => 'Cannot change this pin right now';

  @override
  String get postPinPublicOnly => 'Only public posts can be pinned';

  @override
  String get postPinNeedsDesktop => 'Sign in again to change pinned posts';

  @override
  String get postPinUnconfirmed => 'Pin change unconfirmed. Refresh to check.';

  @override
  String get backgroundCheckLatest => 'Latest background check';

  @override
  String get backgroundCheckLoading => 'Loading...';

  @override
  String get backgroundCheckEmpty => 'No checks yet';

  @override
  String get backgroundCheckUnavailable => 'History unavailable';

  @override
  String get backgroundCheckRunning => 'Checking';

  @override
  String get backgroundCheckIncomplete => 'Incomplete';

  @override
  String get backgroundCheckChecked => 'Checked';

  @override
  String get backgroundCheckSkipped => 'Skipped';

  @override
  String get backgroundCheckFailed => 'Failed';

  @override
  String get backgroundCheckTimedOut => 'Timed out';

  @override
  String get backgroundCheckCancelled => 'Stopped';

  @override
  String get backgroundCheckDisabled => 'Notifications disabled';

  @override
  String get backgroundCheckSignedOut => 'Logged out';

  @override
  String get backgroundCheckNoCategories => 'No notification types selected';

  @override
  String get backgroundCheckWifiRequired => 'Waiting for Wi-Fi';

  @override
  String get backgroundCheckBusy => 'Already checking';

  @override
  String get backgroundCheckForeground => 'App in use';

  @override
  String get backgroundCheckSessionChanged => 'Account or settings changed';

  @override
  String get backgroundCheckSessionExpired => 'Sign in again';

  @override
  String get backgroundCheckNoData => 'No usable data';

  @override
  String get backgroundCheckNetwork => 'Network error';

  @override
  String get backgroundCheckServiceUnavailable => 'Service unavailable';

  @override
  String get backgroundCheckPermissionOff => 'System notifications off';

  @override
  String get backgroundCheckDeliveryFailed => 'Couldn\'t send notifications';

  @override
  String get backgroundCheckQuietHours => 'Quiet hours';

  @override
  String get backgroundCheckRateLimited => 'Too many requests';

  @override
  String get backgroundCheckSkippedQuietHours => 'Skipped during quiet hours';

  @override
  String get backgroundCheckSkippedRateLimited =>
      'Paused due to frequent requests';

  @override
  String get backgroundCheckDiagnostics => 'Background check diagnostics';

  @override
  String get backgroundCheckKeepAliveRunning => 'Running';

  @override
  String backgroundCheckNextAt(String time) {
    return 'Next check: $time';
  }

  @override
  String backgroundCheckLastAt(String time) {
    return 'Last check: $time';
  }

  @override
  String backgroundCheckLastTrigger(String trigger) {
    return 'Last trigger: $trigger';
  }

  @override
  String get backgroundCheckTriggerAlarm => 'Scheduled check';

  @override
  String get backgroundCheckTriggerUnlock => 'Screen unlock';

  @override
  String get backgroundCheckTriggerNetwork => 'Network reconnect';

  @override
  String backgroundCheckRateLimitUntil(String time) {
    return 'Too many requests. Checks resume at $time.';
  }

  @override
  String backgroundCheckNetworkRetryAt(String time) {
    return 'Network error. Checks resume at $time.';
  }

  @override
  String get backgroundCheckNotificationTip =>
      'You can collapse or hide the background check notification using its channel settings.';

  @override
  String get backgroundCheckNow => 'Check now';

  @override
  String get backgroundCheckManualFailed =>
      'Couldn\'t complete the check. Try again.';

  @override
  String get backgroundCheckRecentHistory => 'Recent checks';

  @override
  String backgroundCheckSubmitted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notifications sent',
      one: '1 notification sent',
    );
    return '$_temp0';
  }

  @override
  String backgroundCheckReport(int count) {
    return 'Background checks ($count):';
  }

  @override
  String get manageFavoriteTags => 'Manage tags';

  @override
  String get editFavoriteTags => 'Edit tags';

  @override
  String get favoriteTagCreate => 'New tag';

  @override
  String get favoriteTagChooseBookmark => 'Choose a bookmark for the new tag';

  @override
  String get favoriteTagRename => 'Rename tag';

  @override
  String get favoriteTagDelete => 'Delete tag';

  @override
  String get favoriteTagDeleteEffect =>
      'This removes the tag from every post that uses it. The posts stay bookmarked.';

  @override
  String get favoriteTagName => 'Tag name';

  @override
  String get favoriteTagNameRequired => 'Enter a tag name.';

  @override
  String get favoriteTagNameTooLong =>
      'Up to 12 Chinese characters or 24 letters/numbers';

  @override
  String get favoriteTagNameCharacters =>
      'Use Chinese characters, English letters, numbers, underscores, or colons.';

  @override
  String get favoriteTagDuplicate => 'This tag already exists.';

  @override
  String get favoriteTagLimit => 'Choose up to two tags per bookmark.';

  @override
  String get favoriteTagWriteFailed => 'Couldn\'t save tags. Try again.';

  @override
  String get favoriteTagAssignmentUnavailable =>
      'Couldn\'t load this post\'s tags. Refresh and try again.';

  @override
  String get favoriteTags => 'Bookmark tags';

  @override
  String get allFavorites => 'All bookmarks';

  @override
  String get untaggedFavorites => 'Untagged';

  @override
  String get favoriteTagsUnavailable => 'Couldn\'t load tags';

  @override
  String get emptyFavoriteTag => 'No bookmarks';

  @override
  String get returnToReading => 'Back to reading';

  @override
  String get profileContinueReading => 'Continue reading';

  @override
  String get profileRecordReading => 'Remember reading position';

  @override
  String get profileShowReading => 'Show resume button';

  @override
  String get readingPositionSaveFailed => 'Couldn\'t save reading position';

  @override
  String get mediaLivePhotoShareHint => 'Requires a compatible receiving app';

  @override
  String get composerMotionPhotoAddedAsStill => 'Added as a still photo';

  @override
  String get composerLivePhotoEditWarning =>
      'Editing may affect Live Photo playback.';

  @override
  String get composerDiscardTitle => 'Discard your changes?';

  @override
  String get composerKeepEditing => 'Keep editing';

  @override
  String get composerDiscard => 'Discard';

  @override
  String get composerPublicWarning =>
      'Anyone can see this post after you publish it.';

  @override
  String get settingsBackgroundBlur => 'Blur app switcher preview';

  @override
  String get pureBlackAppearance => 'Pure black (AMOLED)';

  @override
  String get signInAgain => 'Sign in again';

  @override
  String imageViewerPage(int index, int total) {
    return '$index / $total';
  }

  @override
  String get shareLongImage => 'Long image';

  @override
  String get posterBackground => 'Background';

  @override
  String get posterWhite => 'White';

  @override
  String get posterPaper => 'Warm paper';

  @override
  String get posterGray => 'Soft gray';

  @override
  String get posterDark => 'Dark';

  @override
  String get posterStackImages => 'Stack multiple images';

  @override
  String get posterShowImages => 'Show images';

  @override
  String get posterCounts => 'Repost, comment and like counts';

  @override
  String get posterIncludeHotComments => 'Include top comments';

  @override
  String get posterHotComments => 'Top comments';

  @override
  String get posterHotCommentsEmpty => 'No top comments';

  @override
  String get posterHotCommentsFailed => 'Couldn\'t load top comments';

  @override
  String get posterQr => 'Original post QR code';

  @override
  String get posterScan => 'Scan to view post';

  @override
  String get posterSave => 'Save to photos';

  @override
  String get posterSaved => 'Saved';

  @override
  String get posterShareFailed => 'Couldn\'t share. Try again.';

  @override
  String get posterClose => 'Close';

  @override
  String get shareLivePhoto => 'Share Live Photo';

  @override
  String get shareStillImageOnly => 'Share still image only';

  @override
  String get shareLivePhotoFailed => 'Couldn\'t share Live Photo';

  @override
  String get postActionInProgress => 'Working...';

  @override
  String get notificationBatteryRestrictions =>
      'Background battery restrictions';

  @override
  String get notificationBatteryUnrestricted => 'Unrestricted';

  @override
  String get notificationBatteryRestricted => 'Battery restricted';

  @override
  String get backgroundCheckNoNewAlerts => 'No new alerts';

  @override
  String get backgroundCheckSkippedWifi => 'Skipped without Wi-Fi';

  @override
  String get backgroundCheckSkippedForeground => 'Skipped while app in use';

  @override
  String get officialSettingsTitle => 'Official account and privacy';

  @override
  String get officialSettingsReadOnly => 'Synced from Weibo. View only.';

  @override
  String get officialSettingsSignIn => 'Sign in to view these settings.';

  @override
  String get officialSettingsUnavailable => 'Couldn\'t sync. Try again.';

  @override
  String get officialSettingsCached =>
      'Couldn\'t refresh. Showing saved settings.';

  @override
  String get officialSettingsSaved => 'Saved settings';

  @override
  String get officialSettingsLastSync => 'Last synced';

  @override
  String officialSettingsSyncTime(String date, String time) {
    return '$date $time';
  }

  @override
  String get officialSettingsProfile => 'Basic profile';

  @override
  String get officialSettingsPrivacy => 'Privacy and comments';

  @override
  String get officialSettingsWatermarks => 'Post watermarks';

  @override
  String get officialSettingsNickname => 'Nickname';

  @override
  String get officialSettingsBio => 'Bio';

  @override
  String get officialSettingsGender => 'Gender';

  @override
  String get officialSettingsLocation => 'Location';

  @override
  String get officialSettingsHistory => 'Post visibility period';

  @override
  String get officialSettingsLocalRestriction => 'Hide my posts from Nearby';

  @override
  String get officialSettingsProfileLikes => 'Who can see profile likes';

  @override
  String get officialSettingsProfileComments => 'Who can see profile comments';

  @override
  String get officialSettingsAllowedCommenters => 'Who can comment on my posts';

  @override
  String get officialSettingsFirewall => 'Comment firewall';

  @override
  String get officialSettingsCommentImages => 'Allow images in comments';

  @override
  String get officialSettingsImageWatermark => 'Image watermark';

  @override
  String get officialSettingsVideoWatermark => 'Video watermark';

  @override
  String get officialSettingsWatermarkPosition => 'Image watermark position';

  @override
  String get officialSettingsAll => 'All posts';

  @override
  String get officialSettingsHalfYear => 'Last 6 months';

  @override
  String get officialSettingsOneYear => 'Last year';

  @override
  String get officialSettingsThreeYears => 'Last 3 years';

  @override
  String get officialSettingsCustom => 'Custom period';

  @override
  String get officialSettingsEveryone => 'Everyone';

  @override
  String get officialSettingsFollowers => 'My followers';

  @override
  String get officialSettingsFriends => 'Friends Circle';

  @override
  String get officialSettingsOnlyMe => 'Only me';

  @override
  String get officialSettingsFollowing => 'People I follow';

  @override
  String get officialSettingsOn => 'On';

  @override
  String get officialSettingsOff => 'Off';

  @override
  String get officialSettingsBottomRight => 'Bottom right';

  @override
  String get officialSettingsBottomCenter => 'Bottom center';

  @override
  String get officialSettingsCenter => 'Image center';

  @override
  String get officialSettingsMale => 'Male';

  @override
  String get officialSettingsFemale => 'Female';

  @override
  String get officialSettingsUnknown => 'Unavailable';

  @override
  String get localFilterRules => 'Local keywords - No expiry';

  @override
  String get filterEditKeyword => 'Edit keyword';

  @override
  String get officialFilterRules => 'Weibo blocks - Read-only';

  @override
  String get officialFiltersCached => 'Couldn\'t refresh. Showing saved rules.';

  @override
  String get officialFilterUnknownExpiry => 'Posts - Expiry unknown';

  @override
  String officialFilterActive(String date) {
    return 'Posts - Active until $date';
  }

  @override
  String get officialFilterExpired => 'Posts - Expired';

  @override
  String get officialFilterInteraction => 'Interactions';

  @override
  String get officialFilterUnknownScope => 'Scope unknown';

  @override
  String get officialFilterNoWords => 'No blocked keywords';

  @override
  String officialBlockedPosts(int count) {
    return 'Blocked posts ($count)';
  }

  @override
  String get officialFilterPartial => 'Showing synced posts only';

  @override
  String get officialFilterAssistant => 'Blocked assistants';

  @override
  String get officialFilterUnknownAssistant => 'Unknown rule';

  @override
  String get officialFilterNoAssistants => 'No blocked assistants';

  @override
  String get officialFilterAssistantFirstPage => 'Showing the first page only';

  @override
  String get officialFilterNoPosts => 'No blocked posts';

  @override
  String get officialFilterUnknownPost => 'Blocked post';

  @override
  String filteredOfficialKeyword(String word) {
    return 'Weibo blocked keyword: $word';
  }

  @override
  String get filteredOfficialPost => 'Blocked on Weibo';

  @override
  String get searchRecent => 'Recent searches';

  @override
  String get searchClearRecentQuestion => 'Clear recent searches?';

  @override
  String searchRemoveRecent(String query) {
    return 'Remove $query';
  }

  @override
  String get searchHistoryUpdateFailed =>
      'Couldn\'t update recent searches. Try again.';

  @override
  String get searchExpandRecent => 'Expand';

  @override
  String get searchCollapseRecent => 'Collapse';

  @override
  String get articleCardLabel => 'Article';

  @override
  String get articleOpenWeb => 'Open on the web';

  @override
  String get articleRetryLoad => 'Retry loading';

  @override
  String get articleLockedNotice =>
      'Membership or purchase required. Unlock on Weibo web, then try again.';

  @override
  String get articleBodyUnavailable =>
      'Couldn\'t load the full article. Try again or read on Weibo web.';

  @override
  String get articleReadOnWeb => 'Read full article on the web';

  @override
  String get pollCardLabel => 'Poll';

  @override
  String get pollOpenWeb => 'View poll';

  @override
  String get pollOngoing => 'Open';

  @override
  String get pollEnded => 'Ended';

  @override
  String get pollSingle => 'Single choice';

  @override
  String get pollMultiple => 'Multiple choice';

  @override
  String pollParticipants(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString participants',
      one: '1 participant',
    );
    return '$_temp0';
  }

  @override
  String pollVotes(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString votes',
      one: '1 vote',
    );
    return '$_temp0';
  }

  @override
  String pollPercent(String value) {
    return '$value%';
  }

  @override
  String pollDaysLeft(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '${countString}d left';
  }

  @override
  String pollHoursLeft(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '${countString}h left';
  }

  @override
  String pollMinutesLeft(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '${countString}m left';
  }

  @override
  String get followGroupsTitle => 'Following groups';

  @override
  String get followGroupsDefault => 'Default groups';

  @override
  String get followGroupsCustom => 'Custom groups';

  @override
  String get followGroupsEmpty => 'No following groups';

  @override
  String get followGroupsViewMembers => 'View members';

  @override
  String get followGroupsMembersTitle => 'Group members';

  @override
  String get followGroupsEmptyMembers => 'No members yet';

  @override
  String get followGroupsMembersUnavailable =>
      'Members are unavailable right now. Try again.';

  @override
  String get followGroupsAccountChanged =>
      'Your login changed. Go back and reopen this page.';

  @override
  String get readingLocalSearch => 'Search local posts';

  @override
  String get readingFilterAll => 'All';

  @override
  String get readingFilterMedia => 'With media';

  @override
  String get readingNoMatches => 'No matching posts';

  @override
  String get readingResetSearch => 'Clear search and filters';

  @override
  String get readingSelect => 'Select';

  @override
  String get readingSelectAll => 'Select all';

  @override
  String get readingDeselectAll => 'Deselect all';

  @override
  String readingSelectedCount(int count) {
    return '$count selected';
  }

  @override
  String get readingSelectPost => 'Select post';

  @override
  String get readingRemoveSelected => 'Remove selected';

  @override
  String get readingRemoveSelectedQuestion => 'Remove selected posts?';

  @override
  String get readingRemove => 'Remove';

  @override
  String get readingRemoved => 'Removed';

  @override
  String get readingRemoveFailed => 'Couldn\'t remove posts. Try again.';

  @override
  String get readingRemoveDownloadImpact =>
      'Removes the offline copies of the posts and their media.';

  @override
  String get readingRemoveHistoryImpact =>
      'Only browsing history on this device is removed.';

  @override
  String get readingRemoveHistoryPost => 'Remove this history entry';

  @override
  String get readingClearHistoryImpact =>
      'Clear all browsing history on this device for this account.';

  @override
  String get chatContactsLoadFailed => 'Couldn\'t load friends. Try again.';

  @override
  String get chatInviteFailed => 'Couldn\'t invite these friends.';

  @override
  String get chatChooseMutualFriends => 'Choose friends who follow you back.';

  @override
  String get chatRemoteSearchFailed => 'Search failed. Try again.';

  @override
  String get chatGroupLoadFailed => 'Couldn\'t load group info. Try again.';

  @override
  String get chatGroupNotMember => 'You\'re no longer in this group.';

  @override
  String get chatGroupLeaveUnconfirmed =>
      'Couldn\'t confirm you left. Check the group list first.';

  @override
  String get chatGroupRemoveFailed => 'Couldn\'t remove this member.';

  @override
  String get chatGroupAdminChangeFailed =>
      'Couldn\'t change this member\'s permissions.';

  @override
  String get chatGroupActionUnconfirmed =>
      'Result unconfirmed. Check the group info first.';

  @override
  String get chatRemoteAccountChanged =>
      'Your account or conversation changed.';

  @override
  String get chatGroupManageDenied =>
      'You don\'t have permission to manage this group.';

  @override
  String get chatGroupActionFailed =>
      'Couldn\'t complete the action. Try again.';

  @override
  String get bottomCompose => 'Compose';

  @override
  String get bottomNotifications => 'Messages';

  @override
  String get composerPublish => 'Publish';

  @override
  String get searchOpenSharedPost => 'Open post';

  @override
  String groupedRepostCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count consecutive reposts of this post',
      one: '1 person reposted this post',
    );
    return '$_temp0';
  }

  @override
  String get groupedRepostCollapse => 'Group';

  @override
  String get groupedRepostExpand => 'Show separately';

  @override
  String get followedTopicsAll => 'All';

  @override
  String followedTopicNotCheckedIn(String name) {
    return '$name, not checked in';
  }

  @override
  String get settingsEditProfile => 'Edit profile';

  @override
  String get settingsEditProfileShort => 'Edit profile';

  @override
  String get settingsPrivacyWatermark => 'Weibo privacy & watermarks';

  @override
  String get settingsAppearanceDisplay => 'Appearance & display';

  @override
  String get settingsAppearanceMode => 'Appearance mode';

  @override
  String get settingsHaptics => 'Haptic feedback';

  @override
  String get settingsBodyTextSize => 'Post text size';

  @override
  String get settingsInterfaceLanguage => 'App language';

  @override
  String get settingsShowFeedActions => 'Show feed action buttons';

  @override
  String get settingsShowIpLocation => 'Show IP location';

  @override
  String profileIpLocation(String region) {
    return 'IP location: $region';
  }

  @override
  String get settingsGroupReposts => 'Group consecutive reposts';

  @override
  String get settingsSquareSingleImage => 'Square single-image previews';

  @override
  String get settingsShowTrending => 'Show trending searches';

  @override
  String get settingsReadingPosition => 'Reading position';

  @override
  String get settingsHomeReadingPosition => 'Remember Home reading position';

  @override
  String get settingsProfileRecording => 'Remember profile reading position';

  @override
  String get settingsProfilePrompt => 'Show resume prompt on profiles';

  @override
  String get settingsImageLoading => 'Auto-load full-size images';

  @override
  String get settingsImagesAlways => 'Always';

  @override
  String get settingsImagesWifi => 'Wi-Fi only';

  @override
  String get settingsOff => 'Off';

  @override
  String get settingsRefreshPages => 'Pages per refresh';

  @override
  String get settingsBlocking => 'Filters & blocked accounts';

  @override
  String get settingsOfficialBlockedKeywords => 'Blocked keywords on Weibo';

  @override
  String get settingsOfficialBlockedPosts => 'Blocked posts on Weibo';

  @override
  String get settingsBackgroundNotifications =>
      'Background alerts & preferences';

  @override
  String get settingsEnabled => 'On';

  @override
  String get settingsDisabled => 'Off';

  @override
  String get settingsStorageCache => 'Storage & cache';

  @override
  String get settingsRuntimeDiagnostics => 'Feedback & diagnostics';

  @override
  String get settingsAboutLicenses => 'About & open-source licenses';

  @override
  String get settingsLogoutCurrent => 'Sign out of this account';

  @override
  String get settingsClearLocalSearch => 'Clear local search history';

  @override
  String get settingsClearLocalSearchMessage =>
      'This clears search history for all accounts and guests on this device.';

  @override
  String get settingsSearchHint => 'Search settings';

  @override
  String get settingsSearchEmpty => 'No matching settings';

  @override
  String get settingsSaveFailed => 'Could not save. Try again.';

  @override
  String get composerShowKeyboard => 'Show keyboard';

  @override
  String get profileViewOriginalPost => 'View original post';

  @override
  String get profileAlbumViewFull => 'View full image';

  @override
  String get profileAlbumSaveImage => 'Save image';

  @override
  String profileLastSeen(String post) {
    return 'Last seen: $post';
  }

  @override
  String get profileLastSeenPost => 'Last seen post';

  @override
  String get profileLastSeenJump => 'Jump';

  @override
  String get profileLastSeenDismiss => 'Dismiss last seen prompt';

  @override
  String get profileLastSeenMissing => 'Couldn\'t find the last seen post.';

  @override
  String get homeDefaultBoard => 'Default home board';

  @override
  String get homeDefaultBoardSet => 'Set as default home board';

  @override
  String get longPressToCompose => 'Long-press + to compose';

  @override
  String get tabHorizontalSwipe => 'Swipe horizontally between tabs';

  @override
  String get composeAccidentalTap =>
      'Tapped + by mistake? Enable long-press to compose';

  @override
  String get composeGuardEnable => 'Enable';

  @override
  String get homeTopBarGlass => 'Translucent glass top bar';

  @override
  String get detailActionBarPosition => 'Post detail action bar';

  @override
  String get detailActionBarBottomRight => 'Bottom right (default)';

  @override
  String get detailActionBarBottomLeft => 'Bottom left';

  @override
  String get searchScopePosts => 'All';

  @override
  String get searchScopePeople => 'People';

  @override
  String get searchScopeTopics => 'Topics';

  @override
  String get searchScopeFollowing => 'Following';

  @override
  String get searchScopeHistory => 'Local';

  @override
  String get searchScopeRealtime => 'Live';

  @override
  String get searchScopeImages => 'Images';

  @override
  String get searchScopeVideos => 'Videos';

  @override
  String get searchScopeHot => 'Popular';

  @override
  String get searchScopeSuperTopics => 'Super Topics';

  @override
  String get searchFilter => 'Filters';

  @override
  String get searchClearFilters => 'Clear';

  @override
  String get searchApplyFilters => 'Apply filters';

  @override
  String get searchFilterType => 'Post type';

  @override
  String get searchFilterContent => 'Contains';

  @override
  String get searchFilterTime => 'Posted';

  @override
  String get searchFilterOriginal => 'Original';

  @override
  String get searchFilterFollowing => 'People I follow';

  @override
  String get searchFilterVerified => 'Verified users';

  @override
  String get searchFilterMedia => 'Media';

  @override
  String get searchFilterViewpoint => 'Viewpoints';

  @override
  String get searchFilterShortLink => 'With short links';

  @override
  String get searchFilterAnyTime => 'Any time';

  @override
  String get searchFilterHour1 => 'Past hour';

  @override
  String get searchFilterHour24 => 'Past 24 hours';

  @override
  String get searchFilterDay7 => 'Past 7 days';

  @override
  String get searchFilterDay30 => 'Past 30 days';

  @override
  String get searchFilterCustomTime => 'Custom';

  @override
  String get searchFilterStartHour => 'Start hour';

  @override
  String get searchFilterEndHour => 'End hour';

  @override
  String get searchFilterInvalidRange =>
      'Choose an end time on or after the start time.';

  @override
  String get accountSwitchFailed =>
      'Could not switch accounts. Try again or sign in again.';

  @override
  String get addAccount => 'Add account';

  @override
  String get closeComposerDiscard => 'Don\'t save';

  @override
  String get closeComposerDraft => 'Save this draft?';

  @override
  String get currentAccount => 'Current';

  @override
  String get draftClear => 'Clear';

  @override
  String get draftClearMessage =>
      'All drafts and their photos for this account will be deleted.';

  @override
  String get draftClearTitle => 'Clear drafts?';

  @override
  String get draftDelete => 'Delete draft';

  @override
  String get draftDeleteFailed => 'Could not delete drafts. Try again.';

  @override
  String get draftKindPost => 'Original post';

  @override
  String draftPhotoCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos',
      one: '1 photo',
    );
    return '$_temp0';
  }

  @override
  String draftUpdatedDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String draftUpdatedHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String draftUpdatedMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes ago',
      one: '1 minute ago',
    );
    return '$_temp0';
  }

  @override
  String get draftUpdatedNow => 'Just now';

  @override
  String get hapticAll => 'Strong (all taps)';

  @override
  String get hapticMinimal => 'Minimal (alerts only)';

  @override
  String get hapticOff => 'Off';

  @override
  String get hapticTiered => 'Standard';

  @override
  String get logoutSavedAccountMessage =>
      'This account\'s web login and local cache will be cleared. You can sign in again later.';

  @override
  String get saveDraft => 'Save draft';

  @override
  String get switchAccount => 'Switch account';

  @override
  String get translateText => 'Translate';

  @override
  String get translationOnline => 'Open Google Translate';

  @override
  String get translationOnlineDisclosure =>
      'The selected text will be sent to Google Translate.';

  @override
  String get translationOpenFailed => 'Could not open translation. Try again.';

  @override
  String get translationUnavailable =>
      'System translation is unavailable. Copy the text or choose online translation.';

  @override
  String get videoBrightness => 'Brightness';

  @override
  String get videoPlaybackSpeed => 'Playback speed';

  @override
  String videoSeekBackwardSeconds(int seconds) {
    return '-${seconds}s';
  }

  @override
  String videoSeekForwardSeconds(int seconds) {
    return '+${seconds}s';
  }

  @override
  String get videoSpeedBoost => 'Playing at 2.0x';

  @override
  String get videoSpeedBoostSlideUpToLock => 'Slide up to lock 2.0x';

  @override
  String get videoSpeedBoostReleaseToLock => 'Release to lock 2.0x';

  @override
  String get videoSpeedBoostLocked => 'Locked at 2.0x';

  @override
  String videoSpeedRestore(String speed) {
    return 'Restore $speed';
  }

  @override
  String videoSpeedValue(String speed) {
    return '${speed}x';
  }

  @override
  String get videoVolume => 'Volume';

  @override
  String get writeWeibo => 'Write a post';

  @override
  String get draftSentCleanupFailed =>
      'Sent, but the draft could not be removed.';

  @override
  String get notificationFilterTitle => 'Filter notifications';

  @override
  String get notificationFilterPosts => 'Posts';

  @override
  String get notificationFilterFollowing => 'Following';

  @override
  String get notificationFilterOriginal => 'Original';

  @override
  String get notificationFilterMentions => 'Comments';

  @override
  String get notificationFilterFollowingComments => 'Comments from following';

  @override
  String get notificationFilterReceived => 'Received';

  @override
  String get notificationFilterSent => 'Sent';

  @override
  String get backupSettings => 'Backup & restore';

  @override
  String get backupFiles => 'Backup files';

  @override
  String get backupContents =>
      'Backups include settings and lists. Posts and media saved offline stay on this device.';

  @override
  String get backupExport => 'Export backup file';

  @override
  String get backupImport => 'Restore from backup file';

  @override
  String get backupCreate => 'Create backup';

  @override
  String get backupRefresh => 'Refresh backups';

  @override
  String get backupRestore => 'Restore backup';

  @override
  String get backupMerge => 'Merge';

  @override
  String get backupMergeDescription =>
      'Combine lists and use the saved preferences.';

  @override
  String get backupOverwrite => 'Overwrite';

  @override
  String get backupOverwriteDescription =>
      'Replace current settings and lists included in the backup. Local items missing from those lists will be removed.';

  @override
  String get backupDelete => 'Delete backup';

  @override
  String get backupDeleteDescription =>
      'This backup file will be permanently deleted.';

  @override
  String get backupCloudUnavailable => 'Cloud backup unavailable';

  @override
  String get backupCloudFiles =>
      'Choose iCloud Drive in Files when exporting or importing.';

  @override
  String get backupSaved => 'Backup saved';

  @override
  String get backupRestored => 'Backup restored';

  @override
  String get backupInvalid => 'This backup is invalid or unsupported.';

  @override
  String get backupFailed => 'Backup operation failed. Try again.';

  @override
  String get backupAccountChanged =>
      'Your account changed. Reopen Backup & restore.';

  @override
  String get backupLoginRequired => 'Sign in to restore local subscriptions.';

  @override
  String get backupRollbackFailed =>
      'Restore failed. Some settings may have changed.';

  @override
  String get imageVisionScan => 'Scan codes in image';

  @override
  String get imageVisionText => 'Extract text from image';

  @override
  String get imageVisionCodes => 'Recognized codes';

  @override
  String get imageVisionScanning => 'Recognizing...';

  @override
  String get imageVisionNoCodes => 'No QR codes or barcodes found.';

  @override
  String get imageVisionNoText => 'No text found.';

  @override
  String get imageVisionUnavailable =>
      'Image recognition is unavailable on this device.';

  @override
  String get imageVisionFailed => 'Could not recognize this image. Try again.';

  @override
  String get imageVisionOpenPost => 'Open Weibo post';

  @override
  String get imageVisionOpenProfile => 'Open Weibo profile';

  @override
  String get imageVisionCopyCode => 'Copy content';

  @override
  String get imageVisionOpenExternal => 'Open externally';

  @override
  String get imageVisionCopyAll => 'Copy all';

  @override
  String get chatRecordVoice => 'Record voice';

  @override
  String get chatStartRecording => 'Start recording';

  @override
  String get chatRecording => 'Recording';

  @override
  String get chatRecordingPermission =>
      'Allow microphone access in system settings.';

  @override
  String get chatRecordingFailed => 'Could not record audio. Try again.';

  @override
  String get chatRecordingTooShort => 'The recording is too short.';

  @override
  String get chatVoiceMessage => 'Voice message';

  @override
  String get chatVideoMessage => 'Video message';

  @override
  String get chatSaveAttachment => 'Save file';

  @override
  String get backupDownloading =>
      'iCloud is downloading this backup. Try again shortly.';

  @override
  String get postEdited => 'Edited';

  @override
  String get editHistoryTitle => 'Edit history';

  @override
  String get editHistoryEmpty => 'No edit history available';

  @override
  String get editHistoryCurrent => 'Current';

  @override
  String get editHistoryOriginal => 'Original';

  @override
  String editHistoryVersion(int number) {
    return 'Edit #$number';
  }

  @override
  String get longPressToComposeHint => 'Long-press + to compose a new post';

  @override
  String get meTabPosts => 'Posts';

  @override
  String get meTabComments => 'Comments';

  @override
  String get meTabLikes => 'Likes';

  @override
  String get meTabFavorites => 'Bookmarks';

  @override
  String get meTabAlbum => 'Photos';

  @override
  String get meTabHistory => 'History';

  @override
  String get welcomeSkip => 'Skip';

  @override
  String get welcomeTitle => 'Welcome to FlutterWeibo';

  @override
  String get welcomeSubtitle =>
      'Complete these quick steps for the full experience';

  @override
  String get welcomeLoginTitle => 'Sign in to Weibo';

  @override
  String get welcomeLoginDoneSubtitle => 'Signed in';

  @override
  String get welcomeLoginSubtitle =>
      'View your feed, messages, and interactions. Sign-in stays on this device.';

  @override
  String get welcomeLoginDone => 'Signed in';

  @override
  String get welcomeLoginAction => 'Sign in';

  @override
  String get welcomeNotificationTitle => 'Allow notifications';

  @override
  String get welcomeNotificationDoneSubtitle =>
      'Notifications enabled for timely alerts';

  @override
  String get welcomeNotificationSubtitle =>
      'Allow alerts for new messages and special follows';

  @override
  String get welcomeBatteryTitle => 'Unrestricted battery';

  @override
  String get welcomeBatteryDoneSubtitle =>
      'Set to unrestricted for reliable background checks';

  @override
  String get welcomeBatterySubtitle =>
      'Prevent battery saver from delaying notifications';

  @override
  String get welcomeAutoStartTitle => 'Allow background auto-start';

  @override
  String get welcomeAutoStartDoneSubtitle => 'Auto-start settings reviewed';

  @override
  String get welcomeAutoStartSubtitle =>
      'Keep checking for new messages after background cleanup';

  @override
  String get welcomeActionEnabled => 'Enabled';

  @override
  String get welcomeActionConfigured => 'Reviewed';

  @override
  String get welcomeActionGoSettings => 'Set up';

  @override
  String get welcomeStart => 'Get started';

  @override
  String get settingsSetupWizard => 'Setup wizard';

  @override
  String get settingsSetupWizardSubtitle =>
      'Reopen onboarding to configure sign-in, notifications, and permissions';

  @override
  String get settingsAutoPlayVideo => 'Auto-play videos on open';

  @override
  String get settingsMuteVideo => 'Mute videos by default';

  @override
  String get settingsMuteLivePhoto => 'Mute Live Photos';

  @override
  String get settingsVideoGestures => 'Video gesture controls';

  @override
  String get videoMute => 'Mute';

  @override
  String get videoUnmute => 'Unmute';

  @override
  String get videoGesturesEnabledToast => 'Video gestures enabled';

  @override
  String get videoGesturesDisabledToast => 'Video gestures disabled';

  @override
  String get videoExpandFullscreen => 'Expand fullscreen';

  @override
  String get videoEnterFullscreen => 'Full screen';

  @override
  String get videoExitFullscreen => 'Exit full screen';

  @override
  String get videoRotateToFullscreen => 'Rotate to landscape';

  @override
  String get videoCloseFloating => 'Close floating player';

  @override
  String get videoCollapseFloating => 'Collapse floating player';

  @override
  String get videoUnfoldFloating => 'Expand floating player';

  @override
  String get profileViewAvatar => 'View avatar';

  @override
  String get profileBackToTop => 'Back to top';

  @override
  String get settingsLoopVideo => 'Loop video playback';

  @override
  String get videoLoopOn => 'Disable loop';

  @override
  String get videoLoopOff => 'Enable loop';

  @override
  String get videoLoopEnabledToast => 'Loop playback enabled';

  @override
  String get videoLoopDisabledToast => 'Loop playback disabled';

  @override
  String get liveCardLabel => 'Weibo Live';

  @override
  String get liveStatusLive => 'LIVE';

  @override
  String get liveStatusReplay => 'Replay';

  @override
  String get liveOpenWebRoom => 'Open live room';

  @override
  String get liveLoading => 'Loading live stream...';

  @override
  String get liveEndedTitle => 'Live stream ended';

  @override
  String get liveEndedNoReplayMessage =>
      'This live stream has ended and has no replay available.';

  @override
  String get liveUnavailableTitle => 'Unable to play live stream';

  @override
  String get liveRestrictedMessage =>
      'This live stream is paid or restricted and cannot be played in-app.';

  @override
  String get unrecognizedLinkTitle => 'Unable to open link';

  @override
  String get liveUnavailableMessage =>
      'Could not recognize or resolve this live link. It may have expired, have no replay, or be unsupported in-app.';

  @override
  String get unrecognizedLinkMessage =>
      'This link could not be recognized for in-app viewing.';

  @override
  String get openInSystemBrowser => 'Open in browser';

  @override
  String get linkDialogClose => 'Close';

  @override
  String get videoAudioOnly => 'Audio-only mode';

  @override
  String get copyFullText => 'Copy full text';

  @override
  String get longPressToRepostAndComment =>
      'Long-press to repost, comment & like';

  @override
  String get longPressToRepostAndCommentHint =>
      'Long-press to repost, comment, or like';

  @override
  String get repostCommentAccidentalTap =>
      'Accidental tap? Enable long-press to repost, comment & like';

  @override
  String get feedLikeAccidentalTap =>
      'Accidental like? Enable long-press to repost, comment & like';

  @override
  String get bottomTabTopAccidentalTap =>
      'Accidental scroll to top? Switch to double-tap only';

  @override
  String get bottomTabTopGuardSwitch => 'Switch to double-tap only';

  @override
  String get videoMuteHabitPrompt =>
      'Prefer muted videos? Enable mute by default';

  @override
  String get followsYouBadge => 'Follows you';

  @override
  String get followBackUser => 'Follow back';

  @override
  String get commonFollowsTab => 'In common';

  @override
  String followedByFollowingSummary(String names, int count) {
    return 'Followed by $names ($count you follow)';
  }

  @override
  String followedByFollowingSummaryExact(String names) {
    return 'Followed by $names you follow';
  }

  @override
  String get commonFollowsSectionMutual => 'Accounts you both follow';

  @override
  String get commonFollowsSectionKnownFollowers =>
      'Followed by people you follow';

  @override
  String get commonFollowsEmpty => 'No common follows';

  @override
  String get settingsAutoRefreshOnColdStart => 'Auto-refresh on launch';

  @override
  String get settingsFeedRefreshOrder => 'After refreshing feed';

  @override
  String get settingsFeedRefreshOrderHint =>
      'Choose whether refresh jumps to the newest post at the top or keeps your position to read upward.';

  @override
  String get feedRefreshOrderNewestFirst => 'Newest to oldest';

  @override
  String get feedRefreshOrderOldestFirst => 'Oldest to newest';

  @override
  String get weiboRateLimitedTryAgainLater =>
      'Too many requests, or Weibo verification is required. Try again later.';

  @override
  String get weiboServerErrorTryAgainLater =>
      'Weibo server error. Try again later.';

  @override
  String get unableToParseResponseTryAgain =>
      'Couldn\'t read the content. Try again.';

  @override
  String get copyErrorDetails => 'Copy diagnostic';

  @override
  String get errorDetailsCopied => 'Diagnostic info copied';

  @override
  String get followGroupsCreate => 'New group';

  @override
  String get followGroupsEdit => 'Edit group';

  @override
  String get followGroupsRename => 'Edit name & visibility';

  @override
  String get followGroupsDelete => 'Delete group';

  @override
  String followGroupsDeleteConfirm(String name) {
    return 'Delete group \"$name\"? People in this group will stay followed.';
  }

  @override
  String get followGroupsNameLabel => 'Group name';

  @override
  String get followGroupsNameHint => 'Group name (1-8 characters)';

  @override
  String get followGroupsNameEmpty => 'Enter a group name';

  @override
  String get followGroupsNameTooLong =>
      'Group name must be 8 characters or fewer';

  @override
  String get followGroupsPublicToggle => 'Public group';

  @override
  String get followGroupsPublicHint =>
      'Others can see this group on your profile';

  @override
  String get followGroupsPublicBadge => 'Public';

  @override
  String get followGroupsReorder => 'Reorder';

  @override
  String get followGroupsReorderHint => 'Drag handles to reorder custom groups';

  @override
  String get followGroupsReorderSaved => 'Group order saved';

  @override
  String get followGroupsCreated => 'Group created';

  @override
  String get followGroupsUpdated => 'Group updated';

  @override
  String get followGroupsDeleted => 'Group deleted';

  @override
  String get followGroupsSetGroup => 'Set groups';

  @override
  String get followGroupsSaved => 'Groups saved';

  @override
  String get followGroupsActionFailed => 'Unable to update groups. Try again.';

  @override
  String get followGroupsAddMembers => 'Add members';

  @override
  String followGroupsAddMembersAction(int count) {
    return 'Add ($count)';
  }

  @override
  String get followGroupsMembersAdded => 'Added to group';

  @override
  String get followGroupsRemoveMember => 'Remove from group';

  @override
  String followGroupsRemoveMemberConfirm(String name) {
    return 'Remove \"$name\" from this group? They will stay followed.';
  }

  @override
  String get followGroupsMemberRemoved => 'Removed from group';

  @override
  String get followGroupsAlreadyInGroup => 'In group';

  @override
  String get followGroupsSearchFollowingHint => 'Search following';

  @override
  String get followGroupsManage => 'Manage group';

  @override
  String get followGroupsSpecialFollow => 'Special Follow';

  @override
  String get followGroupsNoCustomYet => 'No custom groups yet';

  @override
  String get settingsVideoBackgroundExit => 'Video when backgrounded';

  @override
  String get settingsVideoPageExit => 'Video when going back';

  @override
  String get videoExitBehaviorOff => 'Stop playback';

  @override
  String get videoExitBehaviorFloating => 'Auto floating window';

  @override
  String get videoExitBehaviorAudioOnly => 'Audio-only playback';

  @override
  String videoMenuBackgroundExit(String mode) {
    return 'On background: $mode';
  }

  @override
  String videoMenuPageExit(String mode) {
    return 'On exit page: $mode';
  }

  @override
  String get videoMenuGesturesEnabled => 'Gesture controls: On';

  @override
  String get videoMenuGesturesDisabled => 'Gesture controls: Off';

  @override
  String videoBackgroundExitToast(String mode) {
    return 'On background: $mode';
  }

  @override
  String videoPageExitToast(String mode) {
    return 'On exit page: $mode';
  }

  @override
  String get topTabDoubleTapSetting => 'Double-tap top tab';

  @override
  String get topTabDoubleTapScrollAndRefresh => 'Scroll to top & refresh';

  @override
  String get topTabDoubleTapRefreshAtTop => 'Refresh only at top';

  @override
  String get topTabDoubleTapScrollOnly => 'Scroll to top only';

  @override
  String get topTabDoubleTapOff => 'Off';

  @override
  String get detailFoldedCommentsDivider => 'Folded comments below';

  @override
  String get detailPossibleFoldedComments => 'Some comments may be folded';

  @override
  String get detailLoadFoldedComments => 'Show hidden comments';

  @override
  String get detailLoadingFoldedComments => 'Loading hidden comments...';

  @override
  String get detailNoFoldedCommentsFound =>
      'No folded comments found (they may be deleted or restricted by Weibo)';

  @override
  String get repostOptions => 'Repost options';

  @override
  String get viewPostDetail => 'View post details';

  @override
  String get viewAuthorProfile => 'View profile';

  @override
  String get chatCopy => 'Copy';

  @override
  String get chatCopied => 'Copied';

  @override
  String get chatRecall => 'Recall';

  @override
  String get chatRecalled => 'Message recalled';

  @override
  String get chatRecallExpired =>
      'Messages can only be recalled within 3 minutes';

  @override
  String get chatReact => 'React';

  @override
  String get chatReactFailed => 'Reaction failed. Try again.';

  @override
  String get chatDeleteMessage => 'Delete';

  @override
  String get chatDeleteMessageConfirm => 'Delete this message?';

  @override
  String get chatForward => 'Forward';

  @override
  String get chatActionFailed => 'Action failed. Try again.';

  @override
  String chatReplyingTo(String sender) {
    return 'Replying to $sender';
  }

  @override
  String get chatCancelReply => 'Cancel reply';

  @override
  String get chatWebImSessionBanner =>
      'Web sign-in expired. Quote replies and some actions are unavailable.';

  @override
  String get chatReverifySession => 'Re-verify';

  @override
  String get chatReplyRequiresWebSession => 'Verify web sign-in to quote-reply';

  @override
  String get chatQuoteAttachment => '[Attachment]';

  @override
  String viewAllRepliesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'View all $count replies',
      one: 'View 1 reply',
    );
    return '$_temp0';
  }

  @override
  String repliesCountHeader(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count replies',
      one: '1 reply',
    );
    return '$_temp0';
  }

  @override
  String allRepliesSheetTitle(int count) {
    return 'All replies ($count)';
  }

  @override
  String get viewCommentImages => 'View image';

  @override
  String viewCommentImagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'View images ($count)',
      one: 'View image (1)',
    );
    return '$_temp0';
  }

  @override
  String get deleteComment => 'Delete comment';

  @override
  String get deleteCommentQuestion => 'Delete this comment?';

  @override
  String get deleteCommentWarning =>
      'This comment cannot be restored after deletion.';

  @override
  String get commentDeleted => 'Comment deleted';

  @override
  String replyInputHint(String author) {
    return 'Reply to @$author...';
  }

  @override
  String replyingToTarget(String author) {
    return 'Replying to @$author';
  }

  @override
  String get imageCommentPlaceholder => 'Photo comment';

  @override
  String get viewReplyChain => 'View thread';

  @override
  String get replyChainTitle => 'Reply thread';

  @override
  String get backToAllReplies => 'Back to all replies';

  @override
  String get replyChainDeletedComment => 'Original comment deleted';

  @override
  String get replyChainMissingComment =>
      'Replied comment not loaded or deleted';

  @override
  String get replyChainUnloadedSummary => 'Original comment not loaded';

  @override
  String get replyChainLoadMoreContext => 'Load more replies for context';

  @override
  String get replyChainFootnote =>
      'Showing replies found among loaded comments';

  @override
  String get settingsStripPhotoExif => 'Remove photo EXIF data on upload';

  @override
  String get bottomTabCurrentIconTap => 'Tapping active bottom tab';

  @override
  String get bottomTabTapSingleTopDoubleRefresh =>
      'Single tap to top, double tap to refresh';

  @override
  String get bottomTabTapDoubleTopOnly => 'Double tap to top only';

  @override
  String get segmentSystem => 'System';

  @override
  String get segmentExtraLarge => 'XL';

  @override
  String get settingsFollowSystemTextSize => 'Use system text size';

  @override
  String get settingsGroupAccount => 'Account';

  @override
  String get settingsGroupFeedMediaControls => 'Feed, media & controls';

  @override
  String get settingsGroupNotificationsPrivacy => 'Notifications & privacy';

  @override
  String get settingsGroupDataSupportAbout => 'Data, support & about';

  @override
  String get settingsFeedCardPreferences => 'Feed cards & reading options';

  @override
  String get settingsVideoPlaybackPreferences => 'Video & Live Photo options';

  @override
  String get settingsNavigationGesturePreferences =>
      'Navigation & gesture options';

  @override
  String get settingsFilterHideContentTypes => 'Hide content types';

  @override
  String get settingsOfficialBlockingGroup => 'Synced Weibo blocks';

  @override
  String get settingsPendingOfflineSaves => 'Pending offline saves';

  @override
  String get settingsPermissionsAndGuide => 'Permissions & setup guide';

  @override
  String settingsEnabledCountValue(int enabled, int total) {
    return '$enabled/$total on';
  }

  @override
  String officialBlockingRemoveKeywordQuestion(String keyword) {
    return 'Remove Weibo keyword filter \"$keyword\"? Local filters will stay.';
  }

  @override
  String get officialBlockingRemoveKeywordAction => 'Remove filter';

  @override
  String get officialBlockingRemovePostQuestion =>
      'Unblock this post on Weibo?';

  @override
  String get officialBlockingResultUnconfirmed =>
      'Couldn\'t confirm the change. Refresh to check.';

  @override
  String get officialBlockingKeywordsTitle => 'Weibo muted keywords';

  @override
  String get officialBlockingPostsTitle => 'Weibo hidden posts';

  @override
  String get officialBlockingKeywordsNote =>
      'Synced from your Weibo account. Official keyword filters expire after 30 days.';

  @override
  String get officialBlockingPostsNote =>
      'Synced from your Weibo account. Manages individual posts hidden from your feed.';

  @override
  String get officialBlockingAddKeyword => 'Add Weibo muted keyword';

  @override
  String get officialBlockingAddPost => 'Hide a post by ID';

  @override
  String get officialBlockingShowingCached =>
      'Showing last synced copy. Refresh to verify.';

  @override
  String officialBlockingPostTitle(String id) {
    return 'Post $id';
  }

  @override
  String get officialBlockingScopeUnknown => 'Scope unavailable';

  @override
  String get officialBlockingPostUnavailable => 'Post content unavailable';

  @override
  String get officialBlockingEmptyKeywords => 'No Weibo muted keywords';

  @override
  String get officialBlockingEmptyPosts => 'No Weibo hidden posts';

  @override
  String get officialBlockingKeywordLabel => 'Keyword';

  @override
  String get officialBlockingPostIdLabel => 'Numeric post ID';

  @override
  String get officialBlockingScopePosts => 'Feed posts';

  @override
  String get officialBlockingExpires30Days => 'Active for 30 days';

  @override
  String get officialBlockingScopeInteractions => 'Interactions';

  @override
  String get officialBlockingScopeInteractionsHint =>
      'Comments, reposts, and message requests';

  @override
  String get officialBlockingPostEffectHint =>
      'This post will be hidden from your home feed.';

  @override
  String get officialBlockingInputRetained =>
      'Couldn\'t confirm the change. Refresh to check; your input was kept.';

  @override
  String get officialBlockingConfirmAction => 'Hide';

  @override
  String get officialPrefsTitle => 'Weibo privacy & watermarks';

  @override
  String get officialPrefsReadOnlyNote =>
      'Read-only summary of your Weibo web settings.';

  @override
  String get officialPrefsSignInRequired => 'Sign in to Weibo first.';

  @override
  String get officialPrefsLoadFailed => 'Couldn\'t load settings. Try again.';

  @override
  String get officialPrefsRefreshFailedCached =>
      'Refresh failed. Showing saved copy.';

  @override
  String officialPrefsLastChecked(String time) {
    return 'Last synced: $time';
  }

  @override
  String get officialPrefsSavedCopySuffix => ' - Saved copy';

  @override
  String get officialPrefsPrivacySection => 'Privacy';

  @override
  String get officialPrefsEmptySummary => 'No preference details available.';

  @override
  String get officialPrefsWatermarkSection => 'Watermarks';

  @override
  String get officialPrefsWatermarkBottomCenter => 'Bottom center';

  @override
  String get officialPrefsWatermarkCenter => 'Center';

  @override
  String officialPrefsAvailableChoices(String choices) {
    return 'Options: $choices';
  }

  @override
  String get officialPrefsReadOnlyAccount => 'Change on Weibo web';

  @override
  String get officialOptionMyFollowers => 'My followers';

  @override
  String get officialOptionAllFollowers => 'All followers';

  @override
  String get officialOptionFollowed7Days => 'Following for 7+ days';

  @override
  String get officialOptionFollowed100Days => 'Following for 100+ days';

  @override
  String get officialOptionCoreFans => 'Core fans';

  @override
  String get officialOptionAllTime => 'All time';

  @override
  String get officialOptionLast3Years => 'Past 3 years';

  @override
  String get officialOptionLast1Year => 'Past year';

  @override
  String get officialOptionLastHalfYear => 'Past 6 months';

  @override
  String get officialOptionCustomTime => 'Custom range';

  @override
  String officialOptionCustomYear(String year) {
    return 'Custom range - $year';
  }

  @override
  String get officialProfileTitle => 'Edit profile';

  @override
  String get officialProfileWebTitle => 'Weibo web profile editor';

  @override
  String get officialProfileSaved => 'Profile saved';

  @override
  String get officialProfileSaveUnconfirmed =>
      'Couldn\'t confirm save. Refresh before trying again.';

  @override
  String get officialProfileSaveFailed =>
      'Couldn\'t save changes. Check your input and try again.';

  @override
  String get officialProfileOpenFailed =>
      'Couldn\'t open this page. Try again.';

  @override
  String get officialProfileNotSet => 'Not set';

  @override
  String get officialProfileGenderMale => 'Male';

  @override
  String get officialProfileGenderFemale => 'Female';

  @override
  String get officialProfileBirthdayZodiacOnly => 'Zodiac sign only';

  @override
  String get officialProfileBirthdayShow => 'Show birthday';

  @override
  String get officialProfileRelSingle => 'Single';

  @override
  String get officialProfileRelLooking => 'Looking for a relationship';

  @override
  String get officialProfileRelCrush => 'Have a crush';

  @override
  String get officialProfileRelComplicated => 'It\'s complicated';

  @override
  String get officialProfileRelDating => 'In a relationship';

  @override
  String get officialProfileRelEngaged => 'Engaged';

  @override
  String get officialProfileRelMarried => 'Married';

  @override
  String get officialProfileRelSeparated => 'Separated';

  @override
  String get officialProfileRelDivorced => 'Divorced';

  @override
  String get officialProfileRelWidowed => 'Widowed';

  @override
  String get officialProfileLoadFailed =>
      'Couldn\'t load profile details. Refresh and try again.';

  @override
  String get officialProfileStaleBanner =>
      'Showing cached profile. Refresh to edit.';

  @override
  String get officialProfileNickname => 'Nickname';

  @override
  String get officialProfileBio => 'Bio';

  @override
  String get officialProfileGender => 'Gender';

  @override
  String get officialProfileBirthday => 'Birthday';

  @override
  String get officialProfileBirthdayVisibility => 'Birthday visibility';

  @override
  String get officialProfileLocation => 'Location';

  @override
  String get officialProfileHometown => 'Hometown';

  @override
  String get officialProfileRelationship => 'Relationship';

  @override
  String get officialProfileMoreFields => 'More profile details';

  @override
  String get officialProfileMoreFieldsSubtitle =>
      'Edit education, work, and verification on Weibo web';

  @override
  String get officialProfileAccountChangedTitle => 'Account changed';

  @override
  String get officialProfileAccountChangedBody =>
      'Go back and reopen Edit profile.';

  @override
  String get officialProfileProvince => 'Province / region';

  @override
  String get officialProfileCity => 'City / district';

  @override
  String get keepAliveNotificationTitle => 'Weibo notifications';

  @override
  String get keepAliveNotificationSubtitle =>
      'Checking for new messages in the background';

  @override
  String get noFollowingYet => 'Not following anyone yet';

  @override
  String get noFollowersYet => 'No followers yet';

  @override
  String get unableToLoadBookmarks => 'Couldn\'t load bookmarks. Try again.';

  @override
  String get unableToReadBookmarks => 'Couldn\'t read bookmarks. Try again.';

  @override
  String get unableToLoadLikedPosts => 'Couldn\'t load liked posts. Try again.';

  @override
  String get unableToReadLikedPosts => 'Couldn\'t read liked posts. Try again.';

  @override
  String get weiboLiveFallbackTitle => 'Weibo Live';

  @override
  String weiboLiveAuthorTitle(String author) {
    return '$author\'s Weibo Live';
  }

  @override
  String get weiboVideoFallbackTitle => 'Weibo video';

  @override
  String get profileSectionPosts => 'Posts';

  @override
  String get profileSectionFeatured => 'Featured';

  @override
  String get profileSectionVideos => 'Videos';

  @override
  String get profileSectionAlbum => 'Album';

  @override
  String get profileSectionSuperTopics => 'Super Topics';

  @override
  String get profileSectionArticles => 'Articles';

  @override
  String get emojiCategoryDefault => 'Default';

  @override
  String get emojiCategoryPopular => 'Popular';

  @override
  String get emojiCategoryMood => 'Mood';

  @override
  String get emojiCategoryAnime => 'Anime';

  @override
  String get emojiCategoryOthers => 'Others';

  @override
  String get emojiCategoryThemes => 'Themes';

  @override
  String get emojiCategoryMore => 'More';

  @override
  String get emojiSearchHint => 'Search emoji';

  @override
  String get emojiSearchEmpty => 'No matching emoji';

  @override
  String get feedGapLoadFailedTapRetry => 'Couldn\'t load gap. Tap to retry';

  @override
  String get detailFoldedLoadFailedRetry => 'Couldn\'t load - Tap to retry';

  @override
  String get returnToReadingUpdated => 'Previous position was updated';

  @override
  String pollMoreOptionsCount(int count) {
    return '$count options';
  }

  @override
  String get detailJumpToTargetComment => 'View target comment';

  @override
  String get chatJumpToLatest => 'Latest';

  @override
  String chatNewMessagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new messages',
      one: '1 new message',
    );
    return '$_temp0';
  }

  @override
  String get chatLocateInContext => 'Show in chat';

  @override
  String get chatAttachmentClearsReply =>
      'Attachment sent separately; quote reply kept for your text';

  @override
  String get chatQuotedMessageNotFound => 'Original message not found';

  @override
  String searchLookupByUidTitle(String uid) {
    return 'Open profile for user ID $uid';
  }

  @override
  String get searchClearActiveFilters => 'Clear filters';

  @override
  String get viewEditHistory => 'View edit history';

  @override
  String get editHistoryAddedMedia => 'Added';

  @override
  String get editHistoryRemovedMedia => 'Removed';

  @override
  String get postAuthorBadge => 'Author';

  @override
  String get settingsMuteLiveStream => 'Mute live streams by default';

  @override
  String get liveMenuDefaultMuteEnabled => 'Mute live streams by default: On';

  @override
  String get liveMenuDefaultMuteDisabled => 'Mute live streams by default: Off';

  @override
  String get liveDefaultMuteEnabledToast =>
      'Live streams will start muted by default';

  @override
  String get liveDefaultMuteDisabledToast =>
      'Live streams will start with sound on';

  @override
  String get chatStartNew => 'New chat';

  @override
  String get chatStartConversation => 'Start chat';

  @override
  String get chatPinConversation => 'Pin chat';

  @override
  String get chatUnpinConversation => 'Unpin chat';

  @override
  String get chatMuteConversation => 'Mute notifications';

  @override
  String get chatUnmuteConversation => 'Unmute notifications';

  @override
  String get chatMarkConversationRead => 'Mark as read';

  @override
  String get chatDeleteConversation => 'Delete chat';

  @override
  String get chatDeleteConversationConfirm =>
      'Remove this chat and clear its message history?';

  @override
  String get chatRemoveFromListConfirm =>
      'Hide this group from the chat list on this device without leaving the group?';

  @override
  String get chatGroupDescription => 'Group description';

  @override
  String get chatGroupEditDescription => 'Edit group description';

  @override
  String get chatGroupDescriptionEmpty => 'No description';

  @override
  String get chatGroupTransferOwner => 'Transfer ownership';

  @override
  String chatGroupTransferOwnerConfirm(String name) {
    return 'Transfer group ownership to $name? You will no longer be the group owner';
  }

  @override
  String get chatSelectText => 'Select text';

  @override
  String get chatMentionMember => 'Mention member';

  @override
  String get chatMentionAll => 'Everyone';

  @override
  String get chatTakePhoto => 'Take photo';

  @override
  String get chatForwardImage => 'Forward image';

  @override
  String get notificationHideDetails => 'Hide message details in notifications';

  @override
  String get notificationHideDetailsSubtitle =>
      'Show unread counts only without sender names or message previews';

  @override
  String get mediaSaveAllOriginals => 'Save all originals';

  @override
  String mediaSaveAllOriginalsCount(int count) {
    return 'Save all originals ($count)';
  }

  @override
  String mediaSaveUnsavedOnlyCount(int count) {
    return 'Save unsaved only ($count)';
  }

  @override
  String mediaResaveAllCount(int count) {
    return 'Save all again ($count)';
  }

  @override
  String mediaBatchAlreadySavedMessage(int count) {
    return 'All $count original images are already saved to Photos. Save them again?';
  }

  @override
  String mediaBatchSavingProgress(int current, int total) {
    return 'Saving originals ($current/$total)';
  }

  @override
  String mediaBatchSavedAll(int count) {
    return 'Saved all $count original images';
  }

  @override
  String mediaBatchSavedPartial(int saved, int total, int failed) {
    return 'Saved $saved of $total; $failed failed';
  }

  @override
  String get videoQuality => 'Quality';

  @override
  String get videoQualityAuto => 'Auto';

  @override
  String videoQualitySwitched(String quality) {
    return 'Quality: $quality';
  }

  @override
  String get videoQualityUnavailable => 'No other quality options available';

  @override
  String get videoQualityFailedFallback =>
      'Selected quality unavailable; switched back to Auto';

  @override
  String get videoSubtitles => 'Subtitles';

  @override
  String get videoSubtitlesOff => 'Subtitles off';

  @override
  String get videoSubtitlesOriginal => 'Original subtitles';

  @override
  String get videoSubtitlesTranslated => 'Translated subtitles';

  @override
  String videoSubtitlesTranslatedLang(String language) {
    return 'Translated subtitles ($language to Chinese)';
  }

  @override
  String get videoSubtitlesEnabledToast => 'Subtitles enabled';

  @override
  String get videoSubtitlesDisabledToast => 'Subtitles disabled';

  @override
  String get videoSubtitlesLoadFailed => 'Failed to load subtitles';

  @override
  String get pollVoteAction => 'Vote';

  @override
  String get pollVoteSubmitted => 'Vote submitted';

  @override
  String get pollVoteCancel => 'Withdraw vote';

  @override
  String get pollVoteCancelConfirm => 'Withdraw your vote from this poll?';

  @override
  String get pollVoteCancelled => 'Vote withdrawn';

  @override
  String pollSelectAtLeast(int count) {
    return 'Select at least $count options';
  }

  @override
  String pollSelectAtMost(int count) {
    return 'Select at most $count options';
  }

  @override
  String get pollVotedSelectionBadge => 'Voted';

  @override
  String get webPageOriginalColors => 'Show original page colors';

  @override
  String get webPageDarkAdaptation => 'Enable dark page adaptation';

  @override
  String get chatSendFailedTapToRetry =>
      'Failed to send. Tap ! to retry or delete';

  @override
  String get chatRetrySend => 'Resend';

  @override
  String get chatDeleteFailedMessage => 'Delete unsent message';

  @override
  String get systemShareTitle => 'Share to flutterweibo';

  @override
  String get systemShareToNewPost => 'New post';

  @override
  String get systemShareToChat => 'Send in chat';

  @override
  String get systemShareOpenWeiboLink => 'Open Weibo link';

  @override
  String get iosUpdateInstallSideStore => 'Install with SideStore';

  @override
  String get iosUpdateInstallAltStore => 'Install with AltStore';

  @override
  String get iosUpdateDownloadIpa => 'Download IPA in browser';

  @override
  String get iosUpdateCopyIpaLink => 'Copy IPA download link';

  @override
  String get iosUpdateLinkCopied => 'Copied IPA download link';

  @override
  String get tabletSelectChatPrompt =>
      'Select a conversation to start chatting';

  @override
  String get tabletCloseDetailPane => 'Close detail pane';

  @override
  String get detailWriteCommentPlaceholder => 'Write a comment...';
}
