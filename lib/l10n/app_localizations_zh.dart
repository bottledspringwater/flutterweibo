// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appUpdateCheck => '检查更新';

  @override
  String appUpdateAvailable(String version) {
    return '发现新版本 v$version';
  }

  @override
  String get appUpdateCurrent => '当前版本';

  @override
  String get appUpdateLatest => '最新版本';

  @override
  String get appUpdateChecking => '正在检查更新…';

  @override
  String get appUpdateUpToDate => '已是最新版本';

  @override
  String get appUpdateDownload => '下载并安装';

  @override
  String get appUpdateCancel => '取消下载';

  @override
  String get appUpdatePermission => '前往开启安装权限';

  @override
  String get appUpdateInstall => '立即安装';

  @override
  String get appUpdateInstalling => '正在打开安装程序…';

  @override
  String get appUpdateLaunched => '已打开系统安装程序';

  @override
  String get appUpdateMirror => '下载加速镜像（可选）';

  @override
  String get appUpdateApply => '应用';

  @override
  String get appUpdateMirrorInvalid => '请输入 HTTPS 地址，不要包含空格或登录信息。';

  @override
  String get appUpdateMirrorFailed => '镜像保存失败，请重试。';

  @override
  String get appUpdateMirrorSaved => '下载设置已保存';

  @override
  String get appUpdateMissingHash => '此版本缺少 SHA-256 校验值，请清除镜像后从 GitHub 下载。';

  @override
  String get appUpdateMismatch => '安装包校验失败，请重新下载。';

  @override
  String get appUpdateCheckFailed => '检查更新失败，请重试。';

  @override
  String get appUpdateDownloadFailed => '下载失败，请重试。';

  @override
  String get appUpdateInstallFailed => '无法打开安装程序，请重试。';

  @override
  String get appUpdateBrowser => '在浏览器打开 GitHub Release';

  @override
  String get appUpdateBrowserFailed => '无法打开浏览器。';

  @override
  String get chatRecallConfirmTitle => '撤回消息？';

  @override
  String get chatRecallConfirmMessage => '对方可能已看到这条消息。以后撤回将不再询问。';

  @override
  String get offlineClearCacheMessage => '将清除缓存，保留离线保存的内容。';

  @override
  String get offlineCacheCleared => '缓存已清除';

  @override
  String get settingsLocalSearchCleared => '搜索记录已清除';

  @override
  String get draftDeleteMessage => '将永久删除这条草稿及其照片。';

  @override
  String get draftDeleted => '草稿已删除';

  @override
  String get draftsCleared => '草稿已清空';

  @override
  String get backupDeleted => '备份已删除';

  @override
  String get userUnblocked => '已解除拉黑';

  @override
  String get userBlocked => '已拉黑该用户';

  @override
  String get retryVerifyLogin => '重试验证';

  @override
  String get signInOnWeb => '通过网页登录';

  @override
  String get notificationsMarkAllRead => '一键已读';

  @override
  String get notificationsMarkedRead => '已全部标为已读';

  @override
  String get notificationsMarkReadFailed => '未能全部标为已读，请重试。';

  @override
  String get profileAllPosts => '全部微博';

  @override
  String get profileOriginalPosts => '原创微博';

  @override
  String get profileLikedPosts => '赞过的微博';

  @override
  String get profileSearchReposts => '转发';

  @override
  String get profileSearchTextOnly => '纯文字';

  @override
  String get profileSearchImages => '含图片';

  @override
  String get profileSearchVideos => '含视频';

  @override
  String get profileSearchMusic => '含音乐';

  @override
  String get profileAdvancedSearch => '高级搜索';

  @override
  String get profileSearchStart => '开始日期';

  @override
  String get profileSearchEnd => '结束日期';

  @override
  String get profileSearchReset => '重置';

  @override
  String get postPinned => '置顶';

  @override
  String get postRecommendedTip => '推荐';

  @override
  String get postUnfollowedRecommendedTip => '未关注 · 系统推荐';

  @override
  String get postVisibilityOnlyMe => '仅自己可见';

  @override
  String get postVisibilityFriendsOnly => '仅好友圈可见';

  @override
  String get postVisibilityFollowersOnly => '仅粉丝可见';

  @override
  String get postVisibilityPaidMembersOnly => '仅付费会员可见';

  @override
  String get mediaDownload => '下载';

  @override
  String get mediaSaving => '正在保存';

  @override
  String get detailSaveVideo => '保存视频';

  @override
  String detailSaveAllVideos(int count) {
    return '保存全部视频（$count 个）';
  }

  @override
  String detailSaveAllMedia(int count) {
    return '保存全部媒体（$count 项）';
  }

  @override
  String get detailAllMediaSaved => '已保存全部媒体';

  @override
  String detailAllMediaSavedMessage(int count) {
    return '这 $count 项媒体之前都已保存过，要重新保存吗？';
  }

  @override
  String get detailSomeMediaSaved => '部分媒体已保存';

  @override
  String detailSaveUnsavedMedia(int count) {
    return '仅保存未保存的媒体（$count 项）';
  }

  @override
  String detailMediaSavePartial(int saved, int failed) {
    return '已保存 $saved 项，$failed 项保存失败';
  }

  @override
  String get detailSaveOriginalImage => '保存原图';

  @override
  String detailSaveAllOriginalImages(int count) {
    return '保存全部原图（$count 张）';
  }

  @override
  String get mediaAlreadySaved => '图片已保存';

  @override
  String get mediaAlreadySavedMessage => '这张图片已保存到相册，要再保存一份吗？';

  @override
  String get mediaSaveAgain => '再次保存';

  @override
  String get detailAllImagesSaved => '图片均已保存';

  @override
  String detailAllImagesSavedMessage(int count) {
    return '这 $count 张图片都已保存到相册，要再次保存吗？';
  }

  @override
  String get detailSomeImagesSaved => '部分图片已保存到相册';

  @override
  String detailSaveUnsavedImages(int count) {
    return '仅保存未保存的图片（$count 张）';
  }

  @override
  String detailSaveAllAgain(int count) {
    return '重新保存全部（$count）';
  }

  @override
  String detailImagesSavePartial(int saved, int failed) {
    return '已保存 $saved 张，$failed 张失败';
  }

  @override
  String get mediaSavedToPhotos => '已保存到相册';

  @override
  String get mediaSaveFailed => '保存失败，请重试';

  @override
  String get searchFollowingPosts => '关注内';

  @override
  String get searchProfilePosts => '搜索此用户的微博';

  @override
  String get detailFromNotification => '来自通知';

  @override
  String get composerPhotoTooLarge => '每张图片不能超过 25 MB。';

  @override
  String get composerOriginalPhoto => '原图';

  @override
  String composerOriginalPhotoWithSize(String size) {
    return '原图（$size）';
  }

  @override
  String get composerUnsupportedPhoto =>
      '不支持这个图片格式。请选择 JPG、PNG、GIF、WebP 或 BMP。';

  @override
  String get composerPhotoUploadFailed => '图片上传失败，请检查网络后重试';

  @override
  String get composerPhotoPickFailed => '无法读取图片，请重新选择';

  @override
  String get composerPhotoMembersOnly => '只有微博会员可以上传图片，仍可发送文字。';

  @override
  String get composerPhotoAccessUnknown => '无法确认上传权限，请重试或发送文字';

  @override
  String get composerRemovePhoto => '移除图片';

  @override
  String get composerMention => '@';

  @override
  String get composerTopic => '话题';

  @override
  String get composerMentionSearch => '搜索昵称';

  @override
  String get composerTopicSearch => '搜索话题';

  @override
  String composerInsertTyped(String token) {
    return '插入 $token';
  }

  @override
  String get composerAddPhotos => '添加图片';

  @override
  String get composerVisibility => '可见范围';

  @override
  String get composerVisibilityFollowers => '粉丝';

  @override
  String get postVisibilityUnavailable => '暂时无法修改这条微博的可见范围';

  @override
  String get postVisibilityChanged => '微博状态已变化，请重新选择';

  @override
  String get postVisibilityUnconfirmed => '结果未确认，请先刷新查看';

  @override
  String postVisibilityConfirm(String audience) {
    return '改为$audience？';
  }

  @override
  String get postVisibilityPublicWarning => '微博及其评论、点赞等互动将公开。';

  @override
  String get postVisibilityApply => '修改';

  @override
  String get postVisibilitySaved => '已保存';

  @override
  String get composerVisibilityPublic => '公开';

  @override
  String get composerVisibilityFriends => '好友圈';

  @override
  String get composerVisibilityPrivate => '仅自己';

  @override
  String get readingTextSize => '阅读字号';

  @override
  String get readingTextPreview => '预览';

  @override
  String get readingTextSample => '今天风很轻，读到一句喜欢的话。[微笑]';

  @override
  String get readingTextSmall => '小';

  @override
  String get readingTextStandard => '标准';

  @override
  String get readingTextLarge => '大';

  @override
  String get readingTextExtraLarge => '特大';

  @override
  String get readingTextSaveFailed => '无法保存阅读字号';

  @override
  String get filterSelectedText => '过滤所选文字';

  @override
  String get keywordFilterAdded => '已添加关键词过滤';

  @override
  String get keywordFilterFailed => '无法保存关键词过滤设置';

  @override
  String get removeKeywordFilter => '移除关键词';

  @override
  String get blockOnWeibo => '加入微博黑名单';

  @override
  String get blockOnWeiboConfirm => '拉黑会同步到微博，并解除你对对方的关注。';

  @override
  String get weiboBlockUnavailable => '无法加入微博黑名单，请稍后重试';

  @override
  String get cannotBlockYourOwnAccount => '不能拉黑自己的微博账号';

  @override
  String get weiboBlockNeedsMatchingDesktopLogin => '请先用当前账号登录网页版微博';

  @override
  String get timelineImageLayoutSaveFailed => '无法保存图片布局设置。';

  @override
  String get timelineImagePreferenceFailed => '无法保存图片清晰度设置。';

  @override
  String get unableToLoadPleaseTryAgainLater => '加载失败，请重试';

  @override
  String get messageRequests => '陌生人私信';

  @override
  String get retry => '重试';

  @override
  String get pressBackAgainToExit => '再按一次退出';

  @override
  String get noConversationsOnThisPage => '本页没有会话';

  @override
  String get subscriptions => '订阅';

  @override
  String get subscriptionsEmpty => '暂无关注账号';

  @override
  String get subscriptionAdd => '订阅';

  @override
  String get subscriptionRemove => '取消订阅';

  @override
  String get chatSearchContactsAndGroups => '搜索联系人、群聊';

  @override
  String get chatDraftSaveFailed => '草稿未保存，请重试';

  @override
  String get chatDraftCleanupFailed => '已发送，草稿未清除';

  @override
  String get chatAttachment => '附件';

  @override
  String get chatPlay => '播放';

  @override
  String get chatPause => '暂停';

  @override
  String get chatPlaybackUnavailable => '无法播放';

  @override
  String get chatRemoveFile => '移除文件';

  @override
  String get chatCreateGroup => '新建群聊';

  @override
  String get chatInviteMembers => '邀请成员';

  @override
  String get chatInvitePending => '邀请待审核';

  @override
  String get chatOnlineResults => '联网结果';

  @override
  String get chatSearchOnlineFailed => '联网搜索失败，请重试';

  @override
  String get chatGroupInfo => '群资料';

  @override
  String get chatGroupMembers => '群成员';

  @override
  String get chatGroupRename => '修改群名';

  @override
  String get chatGroupLeave => '退出群聊';

  @override
  String get chatGroupLeaveConfirm => '退出后将不再接收群消息。';

  @override
  String get chatGroupRemoveMember => '移出群聊';

  @override
  String get chatGroupMakeAdmin => '设为管理员';

  @override
  String get chatGroupRemoveAdmin => '取消管理员';

  @override
  String get chatGroupOwner => '群主';

  @override
  String get chatGroupAdmin => '管理员';

  @override
  String get chatGroupName => '群名';

  @override
  String get chatGroupNameInvalid => '最多 15 个汉字或 30 个字母';

  @override
  String get chatSearchContacts => '搜索联系人';

  @override
  String get chatClearSearch => '清空搜索';

  @override
  String get chatSearchNoLoadedMatches => '已加载的会话中没有匹配结果';

  @override
  String get chatSearchNoMatches => '没有找到匹配的会话';

  @override
  String get chatThreadSearch => '搜索聊天记录';

  @override
  String get chatThreadSearchNoLoadedMatches => '已加载的消息中没有匹配结果';

  @override
  String get chatThreadSearchNoMatches => '没有找到匹配的消息';

  @override
  String get noConversationsYet => '暂无会话';

  @override
  String get loadMoreConversations => '加载更多会话';

  @override
  String get deliveryCouldNotBeConfirmedRefreshThe => '发送未确认，请刷新聊天记录后再试';

  @override
  String get unableToOpenLink => '无法打开网页链接';

  @override
  String get webLink => '网页链接';

  @override
  String get thisMessageTypeIsNotSupportedYet => '此消息类型暂不支持显示';

  @override
  String get refreshMessages => '刷新消息';

  @override
  String get chatHistoryRefreshWarning => '联网更新可能触发客服自动回复。';

  @override
  String get chatCachedHistory => '本地记录';

  @override
  String get chatNoCachedHistory => '暂无本地记录';

  @override
  String get retry2 => '重试';

  @override
  String get noMessagesYet => '暂无聊天记录';

  @override
  String get loadEarlierMessages => '加载更早消息';

  @override
  String get message => '输入消息';

  @override
  String get sendMessage => '发送消息';

  @override
  String get unableToLoadNotificationsTryAgain => '消息加载失败，请重试。';

  @override
  String reply0(String value0) {
    return '回复：$value0';
  }

  @override
  String get originalPostUnavailable => '原微博暂不可用';

  @override
  String get logInOrVerifyAccount => '登录或验证';

  @override
  String get noNotificationsYet => '暂无消息';

  @override
  String get loadMore => '加载更多';

  @override
  String get noMoreNotifications => '没有更多消息';

  @override
  String get mentions => '@我的';

  @override
  String get unableToVerifyWhichAccountTheseNotifications => '无法确认未读消息所属账号。';

  @override
  String get unableToLoadConversations => '私信列表加载失败，请重试';

  @override
  String get groupChat => '群聊';

  @override
  String get weiboUser => '微博用户';

  @override
  String get unableToLoadMessageHistory => '聊天记录加载失败，请重试';

  @override
  String get thisMessageFormatIsNotSupportedYet => '聊天记录格式暂不支持。';

  @override
  String get postsMentioningMe => '@我的微博';

  @override
  String get postsFromPeopleIFollow => '关注人的微博';

  @override
  String get originalPosts => '原创微博';

  @override
  String get commentsMentioningMe => '@我的评论';

  @override
  String get commentsFromPeopleIFollow => '关注人的评论';

  @override
  String get received => '收到的评论';

  @override
  String get sent => '发出的评论';

  @override
  String get repost => '转发';

  @override
  String get comment => '评论';

  @override
  String get like => '点赞';

  @override
  String get unableToLoadTheNextPageOf => '无法加载更多赞，请刷新';

  @override
  String get yourAccountHasChangedRefreshNotifications => '账号已变化，请刷新消息。';

  @override
  String get unableToLoadLikesRefreshToTry => '点赞加载失败，请刷新。';

  @override
  String get unableToLoadTheNextPageRefresh => '无法加载更多消息，请刷新';

  @override
  String get yourWebSessionHasExpiredPleaseLog => '登录已过期，请重新登录';

  @override
  String get theWebSessionsBelongToDifferentAccounts => '账号不一致，请重新登录';

  @override
  String get noUsableNotificationDataWasReturned => '加载失败，请重试';

  @override
  String get unableToReadNotificationsPleaseTryAgain => '消息加载失败，请重试';

  @override
  String get unableToReadThisNotification => '暂不支持显示此条消息';

  @override
  String get thisNotificationIsMissingRequiredInformation => '此条消息内容不完整，无法显示';

  @override
  String get likedYourComment => '赞了你的评论';

  @override
  String get likedYourPost => '赞了你的微博';

  @override
  String get mentionedYouInAComment => '在评论中提及了你';

  @override
  String get mentionedYouInAPost => '在微博中提及了你';

  @override
  String get commentedOnYourPost => '发来一条评论';

  @override
  String get unableToLoadTheNextPageTry => '无法加载更多消息，请重试';

  @override
  String get showHotSearchFeed => '在搜索页显示热搜';

  @override
  String get searchScope => '搜索范围';

  @override
  String get searchHotSwitch => '切换热搜榜';

  @override
  String get searchHotRealtime => '微博热搜';

  @override
  String get searchHotEntertainment => '文娱榜';

  @override
  String get searchHotSocial => '社会榜';

  @override
  String get searchHotTechnology => '科技榜';

  @override
  String get searchHotLife => '生活榜';

  @override
  String get searchHotSports => '体育榜';

  @override
  String get searchHotAcg => 'ACG 榜';

  @override
  String get hideNavigationWhileScrolling => '滚动时隐藏导航栏';

  @override
  String get tapTheHeaderToScrollToTop => '轻点顶部空白处回到顶部';

  @override
  String get tapTheCurrentTabToScrollTo => '轻点当前导航图标回到顶部';

  @override
  String get doubleTapTheCurrentTabToRefresh => '双击当前导航图标刷新';

  @override
  String get couldNotSaveSettingsChangesApplyUntil => '设置未保存，本次仍生效';

  @override
  String get unableToRefreshTryAgain => '刷新失败，请重试';

  @override
  String get couldNotSaveYourHomeFeedPreferences => '首页板块设置未能保存。';

  @override
  String get keepAtLeastOneBuiltInFeed => '请至少保留一个内置信息流。';

  @override
  String get manageHomeFeeds => '管理首页板块';

  @override
  String get homeBoardsTitle => '首页板块';

  @override
  String get homeBoardsDefault => '内置板块';

  @override
  String get homeBoardsPinned => '已固定';

  @override
  String get homeBoardsEdit => '编辑';

  @override
  String get homeBoardsDone => '完成';

  @override
  String get homeBoardsUnpin => '取消固定';

  @override
  String get homeBoardsKeepOne => '请至少固定一个板块。';

  @override
  String get dragToReorderEnableAFeedTo => '拖动排序，开启后显示在首页菜单';

  @override
  String get weiboWebsite => '微博网页版';

  @override
  String get dragToReorder => '拖动排序';

  @override
  String get switchFeed => '切换信息流';

  @override
  String get navigation => '页面导航';

  @override
  String get home => '首页';

  @override
  String get search => '搜索';

  @override
  String get notifications => '消息';

  @override
  String get me => '我的';

  @override
  String get settings => '设置';

  @override
  String get comingSoon => '规划中';

  @override
  String get showMembershipBadges => '显示会员标识';

  @override
  String get appearance => '外观';

  @override
  String get couldNotSaveThemePreferencePleaseTry => '主题设置未能保存，请重试';

  @override
  String get systemDefault => '跟随系统';

  @override
  String get light => '浅色';

  @override
  String get dark => '深色';

  @override
  String get useTheTopLeftMenuWhenDisabled => '关闭后使用左上角菜单';

  @override
  String get navigationGestures => '导航手势';

  @override
  String get hideNavigationAsYouScrollDownThe => '下滑收起导航栏，上滑恢复';

  @override
  String get longPressTheHeartOnAPost => '长按爱心点赞或取消赞';

  @override
  String get readingAndMedia => '阅读与媒体';

  @override
  String get adjustTextSizeFeedDensityImageQuality => '调整字号、列表密度、图片清晰度和视频播放偏好。';

  @override
  String get muteAndFilter => '屏蔽与过滤';

  @override
  String get manageMutedKeywordsAccountsAndContentFilters =>
      '管理关键词过滤、屏蔽用户和内容显示规则。';

  @override
  String get notificationSettings => '通知设置';

  @override
  String get storageAndOfflineAccess => '存储与离线';

  @override
  String get reportAProblem => '问题反馈';

  @override
  String get previewAndCopyADiagnosticReport => '预览和复制诊断报告';

  @override
  String get logOut => '退出登录';

  @override
  String get logOutOfWeibo => '退出当前微博账号？';

  @override
  String get thisRemovesSavedLoginsForBothWeibo => '退出会清除本机登录信息和离线消息，下次需重新登录。';

  @override
  String get cancel => '取消';

  @override
  String get clear => '清除';

  @override
  String get messagesAndGroups => '私信与群聊';

  @override
  String get chatTab => '私信';

  @override
  String get likes => '赞';

  @override
  String get myPosts => '我的微博';

  @override
  String get weiboAccount => '微博账号';

  @override
  String get logInToWeibo => '登录微博';

  @override
  String get followingAndFollowers => '关注与粉丝';

  @override
  String get bookmarksAndLikes => '收藏和我的点赞';

  @override
  String get drafts => '草稿箱';

  @override
  String get accountAndLogin => '登录与账号';

  @override
  String get seeWhoRecentlyFollowedYou => '查看新关注你的用户。';

  @override
  String get openNavigationMenu => '打开导航菜单';

  @override
  String get searchPostsAndPeople => '搜索微博、用户';

  @override
  String get openMessagesAndGroups => '打开私信与群聊';

  @override
  String get search2 => '提交搜索';

  @override
  String get closeSearch => '关闭搜索';

  @override
  String get newPost => '写微博';

  @override
  String get notAvailableYet => '尚未开放';

  @override
  String get back => '返回';

  @override
  String upTo0Characters(int value0) {
    return '最多输入 $value0 个字符';
  }

  @override
  String get weiboEmoji => '微博表情';

  @override
  String get recent => '最近使用';

  @override
  String get noEmojiAvailable => '暂无可选表情';

  @override
  String get emojiYouUseWillAppearHere => '选过的表情会显示在这里';

  @override
  String get frequentlyUsed => '常用';

  @override
  String get other => '其他';

  @override
  String get filmAndTv => '影视';

  @override
  String get doraemon => '哆啦A梦';

  @override
  String get luoXiaohei => '罗小黑';

  @override
  String get weibo => '微博';

  @override
  String get thisHomeFeedIsNoLongerAvailable => '此首页板块已下架。';

  @override
  String get unableToOpenTheWeiboWebsite => '无法打开微博网页。';

  @override
  String get restoringYourLoginPleaseWait => '正在恢复登录…';

  @override
  String get updatingYourLoginPleaseWait => '正在更新登录…';

  @override
  String get couldNotClearThePreviousSessionTry => '旧登录未清除，请重试后再登录';

  @override
  String get noDraftsYet => '暂无微博草稿';

  @override
  String get yourLoginHasChangedReopenTheComposer => '登录状态已变化，请重新打开编辑器。';

  @override
  String get postPublishedButTheDraftCouldNot => '微博已发布，但未能清除草稿。';

  @override
  String get couldNotSaveDraft => '草稿未能保存。';

  @override
  String get postPublished => '微博已发布';

  @override
  String get unableToOpenDraftsTryAgainLater => '无法打开草稿，请稍后重试。';

  @override
  String get yourLoginHasChangedGoBackAnd => '登录状态已变，请返回重试';

  @override
  String get logInToViewMessages => '登录后查看私信';

  @override
  String get yourAccountHasChangedReturnToNotifications => '账号已变更，请返回消息页重新打开。';

  @override
  String get connectToTheInternetToVerifyYour => '请联网确认登录后发送。';

  @override
  String get connectToTheInternetToVerifyYour2 => '请联网确认登录后同步消息。';

  @override
  String get yourAccountHasChanged => '账号已变更。';

  @override
  String get youHaveBeenLoggedOutLocalFeed => '已退出，登录信息和离线内容已清除';

  @override
  String get unableToClearYourLoginPleaseTry => '退出失败，请重试';

  @override
  String get restoringLogin => '正在恢复登录状态…';

  @override
  String get loggedIn => '已登录';

  @override
  String get loginHasExpired => '登录已过期，请重新登录';

  @override
  String get logInToSeePostsFromPeople => '登录后查看关注动态';

  @override
  String get unableToVerifyLoginYourSavedLogin => '登录待确认，已保留凭证';

  @override
  String get searchFailedCheckYourConnectionAndTry => '搜索失败，请检查网络后重试';

  @override
  String get enterASearchTerm => '请输入搜索内容。';

  @override
  String get unableToReadSearchResultsTryAgain => '搜索结果加载失败，请重试';

  @override
  String get searchWeibo => '搜索微博';

  @override
  String get keywordsNameOrUserId => '关键词、昵称或 UID';

  @override
  String get people => '用户';

  @override
  String searchResultsFor0(String value0) {
    return '“$value0”的搜索结果';
  }

  @override
  String get logInOrVerify => '登录或验证';

  @override
  String get searchForPostsOrSwitchToPeople => '输入关键词，搜索微博或用户';

  @override
  String get noResultsFound => '未找到匹配结果';

  @override
  String get noMoreResults => '没有更多搜索结果';

  @override
  String get unableToLoadThisPostTryAgain => '正文加载失败，请重试。';

  @override
  String get unableToLoadTheListTryAgain => '列表加载失败，请重试。';

  @override
  String get reposted => '已转发';

  @override
  String get commentSent => '评论已发送';

  @override
  String get actionFailedCheckTheResultBeforeTrying => '操作未确认，请先刷新查看';

  @override
  String get bookmarked => '已收藏';

  @override
  String get bookmarkRemoved => '已取消收藏';

  @override
  String get unableToUpdateBookmarkTryAgain => '收藏操作失败，请重试。';

  @override
  String get moreOptions => '更多操作';

  @override
  String get removeBookmark => '取消收藏';

  @override
  String get bookmark => '收藏';

  @override
  String get repostingIsUnavailableForThisPost => '此微博不允许转发';

  @override
  String get sort => '排序';

  @override
  String get latest => '按时间';

  @override
  String get top => '按热度';

  @override
  String get defaultOrder => '默认排序';

  @override
  String emptyCategory(String value0) {
    return '暂无$value0';
  }

  @override
  String get youReAllCaughtUp => '没有更多内容';

  @override
  String get hideReplies => '收起回复';

  @override
  String viewRepliesCount(int count) {
    return '查看 $count 条回复';
  }

  @override
  String get retryLoadingReplies => '重试加载回复';

  @override
  String get noRepliesAvailable => '暂无可见回复';

  @override
  String get invalidCommentId => '评论不存在或链接无效';

  @override
  String get repost2 => '转发微博';

  @override
  String get writeACommentFirst => '请输入评论内容。';

  @override
  String get invalidPostId => '微博链接或 ID 无效';

  @override
  String get pleaseWaitForThePreviousActionTo => '上一操作处理中，请稍候';

  @override
  String get logInToContinue => '请先登录';

  @override
  String get yourLoginHasChangedTryAgain => '登录状态已变化，请重新操作。';

  @override
  String get yourLoginHasChangedRefreshToCheck => '登录状态已变化，请刷新确认操作结果。';

  @override
  String get actionFailedCheckYourLoginOrComplete => '操作未成功，请检查登录状态或在网页完成验证。';

  @override
  String get logIn => '登录';

  @override
  String get unableToLoadTheRequestedPostTry => '无法加载这条微博，请重试';

  @override
  String get viewFullText => '查看全文';

  @override
  String get fullTextUnavailable => '暂时无法展开全文';

  @override
  String get couldNotLoadTheFullPostShowing => '正文未加载完整，下拉重试';

  @override
  String get unableToSortCommentsByTimeWithout => '缺少作者信息，暂时无法按时间读取评论。';

  @override
  String get time => '时间';

  @override
  String get timeSortingIsUnavailableForThisPost => '微博未提供此帖的评论时间排序。';

  @override
  String get unableToReadTheListPleaseTry => '暂无法读取列表';

  @override
  String get theResponseIsMissingRequiredInformationTry => '内容加载不完整，请稍后重试';

  @override
  String replyTo(String username) {
    return '回复 $username';
  }

  @override
  String get replySent => '回复已发送';

  @override
  String get reply => '回复';

  @override
  String get loadMoreReplies => '继续加载更多回复';

  @override
  String get liked => '已点赞';

  @override
  String get detailActionLike => '赞';

  @override
  String get detailActionLiked => '已赞';

  @override
  String get longPressToInteract => '长按操作';

  @override
  String get sendingFailedCheckTheResultBeforeTrying => '发送失败，请确认后重试。';

  @override
  String get sending => '发送中…';

  @override
  String get send => '发送';

  @override
  String get addACommentOptional => '添加转发附言（选填）';

  @override
  String writeA0(String value0) {
    return '写下$value0内容';
  }

  @override
  String get following => '关注';

  @override
  String get followers => '粉丝';

  @override
  String get unableToLoadUsers => '用户列表加载失败，请重试';

  @override
  String get unableToReadUserDetails => '无法加载用户资料，请重试';

  @override
  String get unableToLoadTryAgain => '加载失败，请重试。';

  @override
  String get invalidUserId => '用户不存在或 UID 无效';

  @override
  String get unableToLoadThisProfileTryAgain => '资料加载失败，请重试';

  @override
  String get theReturnedProfileDoesNotMatchThis => '无法确认该主页信息，请重试';

  @override
  String get postsAreUnavailableForThisUser => '暂无法查看此用户的微博';

  @override
  String get unableToLoadThisProfileTryAgain2 => '个人资料加载失败，请重试。';

  @override
  String get postsAreUnavailableForThisUser2 => '暂无法查看此用户的微博';

  @override
  String get noPostsAvailable => '暂无微博';

  @override
  String get noMorePosts => '没有更多微博';

  @override
  String verified0(String value0) {
    return '认证：$value0';
  }

  @override
  String followers0(String value0) {
    return '粉丝 $value0';
  }

  @override
  String following0(String value0) {
    return '关注 $value0';
  }

  @override
  String interactions0(String value0) {
    return '转评赞 $value0';
  }

  @override
  String posts0(String value0) {
    return '微博 $value0';
  }

  @override
  String get thisVideoCanOnlyBeViewedOn => '请在原网页观看视频';

  @override
  String get unableToPlayThisVideoTryAgain => '播放失败，请重试或打开原网页';

  @override
  String get unableToOpenTheVideoPageTry => '无法打开原视频页面，请稍后重试。';

  @override
  String get openOriginalVideo => '打开原视频页面';

  @override
  String get pause => '暂停';

  @override
  String get play => '播放';

  @override
  String get noBookmarksYet => '暂无收藏';

  @override
  String get noLikedPostsYet => '暂无点赞';

  @override
  String get unableToLoadChannelsCheckYourLogin => '频道加载失败，请检查登录后重试';

  @override
  String get popular => '热门';

  @override
  String get rankings => '榜单';

  @override
  String get thisChannelIsCurrentlyUnavailable => '此频道暂不可用';

  @override
  String get thisChannelIsMissingTheInformationNeeded => '暂无法读取此频道';

  @override
  String get unableToLoadCheckYourConnectionAnd => '加载失败，请检查网络后重试。';

  @override
  String get noPostsYet => '暂无微博';

  @override
  String get logInToViewPosts => '登录并查看微博';

  @override
  String get logInToSeeYourFollowingFeed => '登录查看关注动态，或在首页菜单选择热点';

  @override
  String get retry3 => '重试';

  @override
  String get unableToLoad => '暂时无法加载';

  @override
  String get readyToBrowse => '准备好了';

  @override
  String get noContentReturnedPullDownToRefresh => '暂无内容，下拉刷新';

  @override
  String get pullDownToLoadNewPosts => '下拉刷新，查看最新内容。';

  @override
  String get refresh => '刷新';

  @override
  String get noMorePosts2 => '没有更多微博';

  @override
  String get logInToViewYourFollowingFeed => '请登录后读取全部关注。';

  @override
  String get unableToLoadYourFollowingFeedCheck => '关注列表加载失败，请重试';

  @override
  String get playVideo => '播放视频';

  @override
  String get unableToVerifyLikeStatusLogIn => '无法确认点赞状态，请登录微博或打开正文刷新后重试。';

  @override
  String get repostingIsUnavailableForThisPost2 => '此微博不允许转发。';

  @override
  String get yourLoginHasChangedReopenTheComposer2 => '登录状态已变，请重新打开编辑页';

  @override
  String get w => '微';

  @override
  String get longImage => '长图';

  @override
  String get weiboVideo => '微博视频';

  @override
  String get unableToFindPostsInTheResponse => '暂时无法加载微博，请稍后重试';

  @override
  String get pleaseLogInAgainOrCompleteVerification => '请重新登录或完成网页验证后重试。';

  @override
  String get noUsableContentReturnedTryAgainLater => '暂时无法加载，请稍后重试或检查登录状态';

  @override
  String todayAt(String time) {
    return '今天 $time';
  }

  @override
  String get myLikes => '我的点赞';

  @override
  String get unableToVerifyTheDesktopLoginFor => '请使用当前账号重新登录';

  @override
  String unableToLoad0(String value0) {
    return '微博未返回有效的$value0列表。';
  }

  @override
  String unableToRead0(String value0) {
    return '微博返回的$value0内容无法读取。';
  }

  @override
  String get imageFailedToLoadTapToRetry => '图片加载失败，轻点重试';

  @override
  String get viewOriginal => '查看原图';

  @override
  String get latest2 => '最新微博';

  @override
  String get following2 => '全部关注';

  @override
  String get forYou => '推荐';

  @override
  String get trending => '热点';

  @override
  String get favorites => '特别关注';

  @override
  String get friends => '好友圈';

  @override
  String get privateFollows => '悄悄关注';

  @override
  String get originalPosts2 => '原创';

  @override
  String get followingVideos => '关注视频';

  @override
  String get nearby => '同城';

  @override
  String get society => '社会';

  @override
  String get technology => '科技';

  @override
  String get celebrities => '明星';

  @override
  String get movies => '电影';

  @override
  String get music => '音乐';

  @override
  String get gadgets => '数码';

  @override
  String get cars => '汽车';

  @override
  String get gaming => '游戏';

  @override
  String get nearbyDesktop => '同城（网页版）';

  @override
  String get superTopics => '超话社区';

  @override
  String get vPosts => 'V+微博';

  @override
  String get groupPosts => '群微博';

  @override
  String get popularDesktop => '热门推荐（网页版）';

  @override
  String get topPostsDesktop => '热门榜单（网页版）';

  @override
  String get yesterday => '昨日榜';

  @override
  String get twoDaysAgo => '前日榜';

  @override
  String get thisWeek => '周榜';

  @override
  String get men => '男榜';

  @override
  String get women => '女榜';

  @override
  String get mutualFollows => '互相关注';

  @override
  String get video => '视频';

  @override
  String get defaultGroup => '默认分组';

  @override
  String get myGroups => '我的分组';

  @override
  String get myChannels => '我的频道';

  @override
  String get suggestedChannels => '频道推荐';

  @override
  String message0desktop(String value0) {
    return '$value0（网页版）';
  }

  @override
  String get thisChannelIsCurrentlyUnavailable2 => '微博当前未提供此频道。';

  @override
  String get yourFavoritesGroupIsCurrentlyUnavailable => '特别关注分组暂不可用';

  @override
  String get logInToViewFollowingGroups => '请登录微博后查看关注分组。';

  @override
  String get yourDesktopLoginBelongsToADifferent => '登录账号不一致';

  @override
  String get thisFollowingFeedIsCurrentlyUnavailable => '微博当前未提供此关注板块。';

  @override
  String get thisFeedOpensOnTheWeiboWebsite => '此板块由微博网页提供。';

  @override
  String get trendingSearches => '热搜';

  @override
  String get ranking => '排行';

  @override
  String get rank => '榜';

  @override
  String get unknown => '未知';

  @override
  String get notProvided => '未填写';

  @override
  String get weiboClientDiagnosticReport => '微博客户端问题报告';

  @override
  String get reportFormat1 => '诊断格式：1';

  @override
  String get reportFormat2 => '诊断格式：2';

  @override
  String nativeDiagnosticEvents(int count) {
    return '原生与运行时记录（$count 条）：';
  }

  @override
  String appVersion0(String value0) {
    return 'App 版本：$value0';
  }

  @override
  String system01(String value0, String value1) {
    return '系统：$value0 $value1';
  }

  @override
  String generated0(String value0) {
    return '生成时间：$value0';
  }

  @override
  String stepsToReproduce0(String value0) {
    return '复现步骤：$value0';
  }

  @override
  String expectedResult0(String value0) {
    return '预期结果：$value0';
  }

  @override
  String actualResult0(String value0) {
    return '实际结果：$value0';
  }

  @override
  String recentDiagnosticEvents0(String value0) {
    return '最近诊断事件（$value0 条）：';
  }

  @override
  String get noRecordsYet => '暂无记录';

  @override
  String get reportPreview => '报告预览';

  @override
  String get backToEdit => '返回修改';

  @override
  String get copyDiagnosticReport => '复制诊断报告';

  @override
  String get reportCopied => '已复制';

  @override
  String get unableToCreateOrCopyTheReport => '无法生成或复制报告，请重试';

  @override
  String get theReportIncludesRecentDiagnosticsWithSensitive =>
      '报告附有脱敏诊断。请勿填写账号、密码或个人信息。';

  @override
  String get stepsToReproduce => '复现步骤';

  @override
  String get expectedResult => '预期结果';

  @override
  String get actualResult => '实际结果';

  @override
  String get previewReport => '预览报告';

  @override
  String get loginDetectionIsUnavailableGoBackAnd => '登录检测暂不可用，请返回后重新打开登录页。';

  @override
  String get diagnosticsCouldNotLoadRestartTheApp => '诊断加载失败，请重启应用';

  @override
  String get unableToConfirmDiagnosticSettingsCloseAnd => '设置待确认，请重新打开登录页';

  @override
  String get unableToEnableDiagnosticsCollectionHasBeen => '诊断开启失败，请重试';

  @override
  String loginRequests0(String value0) {
    return '登录请求次数：$value0\n';
  }

  @override
  String loginHttpStatus0(String value0) {
    return '登录请求 HTTP 状态：$value0\n';
  }

  @override
  String get notRecorded => '未捕获';

  @override
  String weiboResponseCode0(String value0) {
    return '微博数值返回码：$value0\n';
  }

  @override
  String verificationStage0(String value0) {
    return '验证阶段：$value0\n';
  }

  @override
  String pageRedirect0(String value0) {
    return '网页跳转：$value0';
  }

  @override
  String get noFailureRecorded => '未捕获失败';

  @override
  String get desktopLoginSavedMobileLoginHasNot => '网页版已登录，请继续验证';

  @override
  String get completeLoginOnTheDesktopWeiboWebsite => '请在网页中登录';

  @override
  String get logInOnTheWebsiteThisPage => '请在网页中完成登录，成功后将自动返回。';

  @override
  String get verifyingLogin => '正在确认登录状态…';

  @override
  String get loggedInSavingYourSession => '正在保存登录信息…';

  @override
  String get loginVerifiedButItCouldNotBe => '登录已确认，但暂时无法安全保存。正在重试…';

  @override
  String get unableToVerifyLoginCheckYourConnection => '暂时无法确认登录状态，请检查网络。';

  @override
  String get loggedInSuccessfully => '登录成功';

  @override
  String get unableToLoadTheLoginPageReturn => '登录页加载失败，请重试';

  @override
  String unableToLoadTheLoginPageHttp(String statusCode) {
    return '登录网页未能加载（HTTP $statusCode）。请从微博入口重试。';
  }

  @override
  String get logInToWeibo2 => '微博登录';

  @override
  String get desktopWeiboLogin => '网页版登录';

  @override
  String get reloadPage => '重新加载网页';

  @override
  String get useTheSameAccountAsYourMobile => '请使用同一微博账号登录';

  @override
  String loginDiagnostics0(String value0) {
    return '登录诊断（$value0）';
  }

  @override
  String get offByDefault => '默认关闭';

  @override
  String get messageOn => '已开启';

  @override
  String get unconfirmed => '状态待确认';

  @override
  String get recordLoginDiagnosticsTemporarily => '临时捕获登录结果';

  @override
  String get alsoWritesToTheFlutterDebugConsole =>
      '开启后同时输出到 Flutter 调试控制台。仅记录状态码和验证阶段，不记录账号、密码、Cookie 或响应正文。';

  @override
  String get closeAndReopenTheLoginPageTo => '请重新打开登录页，确认采集已停止';

  @override
  String get loginDiagnosticsCopiedWithoutAccountInformation => '已复制';

  @override
  String get copyDiagnostics => '复制诊断信息';

  @override
  String get verifyMobileLogin => '继续验证';

  @override
  String desktopLoginSaved0(String value0) {
    return '网页版已登录。$value0';
  }

  @override
  String get verifyMobileSession => '验证登录';

  @override
  String get returnToWeiboAndRetry => '返回微博入口重试';

  @override
  String get useDesktopLogin => '改用网页版登录';

  @override
  String get mobileWeibo => '移动微博';

  @override
  String get desktopWeibo => '桌面微博';

  @override
  String get unableToRestoreWebviewCookiesYourSaved => '登录恢复失败，已保留登录信息';

  @override
  String get readingTheAppSSavedWebSession => '正在读取登录信息…';

  @override
  String get preparingWebSession => '正在打开登录页…';

  @override
  String get sessionLoadedButCouldNotBeSaved => '登录信息保存失败，请重试';

  @override
  String get sessionSavedSecurelyLoginStillNeedsTo => '登录信息已安全保存，待验证';

  @override
  String get noSavedSessionPleaseLogInFirst => '请先登录';

  @override
  String get unableToReadYourSavedLoginIt => '登录信息读取失败，已保留，请重试';

  @override
  String get updatingTheWebSessionReturnToThe => '正在更新登录状态，请稍后重试';

  @override
  String noSaved0SessionOpenTheLogin(String value0) {
    return '尚未保存$value0会话，请先打开登录页。';
  }

  @override
  String get clearingWebSession => '正在清除登录信息…';

  @override
  String get unableToClearWebSessionTryAgain => '清除失败，请重试';

  @override
  String get unableToFullyClearTheSessionTry => '登录信息未完全清除，请重试';

  @override
  String get sessionClearedReopenTheWeiboWebsite => '登录信息已清除，请重新打开微博';

  @override
  String get unableToClearWebSessionTryAgain2 => '清除失败，请重试';

  @override
  String get unableToStartAGuestSessionTry => '访客模式暂不可用，请重试或登录';

  @override
  String get thisAddressIsOutsideTheCurrentWeibo => '暂无法打开此链接';

  @override
  String get unableToReadYourSavedLoginTry => '读取登录信息失败，请重试';

  @override
  String get requestTimedOutCheckYourConnectionAnd => '请求超时，请检查网络后重试。';

  @override
  String get unableToConnectToWeiboCheckYour => '无法连接微博，请检查网络后重试。';

  @override
  String get networkRequestFailedTryAgainOrCheck => '网络异常，请重试';

  @override
  String get actionsCannotBeSubmittedToThisAddress => '暂不支持在此页面执行该操作';

  @override
  String get yourLoginHasChangedTryAgain2 => '登录状态已变，请重试';

  @override
  String get yourLoginHasChangedRefreshToCheck2 => '登录状态已变，请刷新确认结果';

  @override
  String get unableToConfirmTheResultRefreshBefore => '未能确认操作结果，请先刷新查看，避免重复发送。';

  @override
  String get unableToConnectToWeiboTheAction => '未能连接微博，操作尚未发送。';

  @override
  String http0NoContentReturnedCheckYour(String statusCode) {
    return 'HTTP $statusCode：微博没有返回内容。请检查会话，或稍后重试。';
  }

  @override
  String get unexpectedResponseFormatExpectedAJsonObject => '暂无法读取，请重试';

  @override
  String get aWebpageWasReturnedOpenTheLogin => '请重新登录或完成验证';

  @override
  String get noLoginRequestRecorded => '尚未捕获登录请求。';

  @override
  String get loginRequestSentWaitingForWeibo => '登录请求已发出，等待微博响应。';

  @override
  String get readingWeiboLoginConfiguration => '正在读取微博登录配置。';

  @override
  String get noValidResponseReceivedTheRequestMay => '连接失败，请重试';

  @override
  String get weiboLoginConfigurationReceived => '微博登录配置已返回。';

  @override
  String get unableToConfirmWeiboLoginConfiguration => '微博登录配置未确认成功。';

  @override
  String get weiboRequiresAdditionalVerificationLoginIsNot =>
      '微博要求进一步验证，登录尚未完成。';

  @override
  String get redirectReceivedWaitingToReturnToWeibo => '正在验证登录…';

  @override
  String get loginIsNotCompleteCheckTheResponse => '登录未完成，请重试';

  @override
  String get unableToRestoreLogin => '无法恢复登录';

  @override
  String get loginIdentityNotVerified => '登录身份未确认。';

  @override
  String get unexpectedLoginResponseFormat => '暂无法确认登录，请重试';

  @override
  String get language => '语言';

  @override
  String get appLanguage => '应用语言';

  @override
  String get languageChinese => '简体中文';

  @override
  String get languageEnglish => 'English';

  @override
  String get couldNotSaveLanguagePreferencePleaseTry => '语言设置未能保存，请重试。';

  @override
  String labelWithValue(String value0, String value1) {
    return '$value0 $value1';
  }

  @override
  String get deleted => '已被删除';

  @override
  String get noCommentsYet => '暂无评论';

  @override
  String get noRepostsYet => '暂无转发';

  @override
  String get noLikesYet => '暂无赞';

  @override
  String get viewHighResolutionImage => '查看高清图';

  @override
  String get justNow => '刚刚';

  @override
  String message0minago(int value0) {
    return '$value0分钟前';
  }

  @override
  String message0hrago(int value0) {
    return '$value0小时前';
  }

  @override
  String message0daysago(int value0) {
    return '$value0天前';
  }

  @override
  String get writeSomething => '写点什么…';

  @override
  String yesterday0(String value0) {
    return '昨天 $value0';
  }

  @override
  String twoDaysAgo0(String value0) {
    return '前天 $value0';
  }

  @override
  String get readingHistory => '浏览历史';

  @override
  String get noReadingHistory => '暂无浏览历史';

  @override
  String get clearReadingHistoryQuestion => '清空浏览历史？';

  @override
  String get continueTimelineGap => '继续加载';

  @override
  String get timelineGapUnavailable => '这段微博暂不可用';

  @override
  String get timelineRefreshPageLimit => '每次刷新加载页数';

  @override
  String get offlineStorageLimit => '离线存储上限';

  @override
  String offlineStorageUsage(String size) {
    return '已用 $size MB';
  }

  @override
  String offlineStorageMb(int size) {
    return '$size MB';
  }

  @override
  String get offlineStorageOneGb => '1 GB';

  @override
  String get editPost => '编辑微博';

  @override
  String get deletePost => '删除微博';

  @override
  String get deletePostQuestion => '删除这条微博？';

  @override
  String get deletePostWarning => '删除后无法恢复。';

  @override
  String get postDeleted => '已删除';

  @override
  String get postSaved => '已保存';

  @override
  String get ownPostOnly => '只能操作自己的微博';

  @override
  String get postEditUnavailable => '暂不支持编辑这条微博，请在微博网页中编辑';

  @override
  String get postChangedReopenEditor => '微博已发生变化，请重新打开编辑';

  @override
  String get postEditNeedsDesktopSession => '请先完成网页版登录';

  @override
  String get commentOptions => '评论操作';

  @override
  String get saveChanges => '保存';

  @override
  String get unlike => '取消赞';

  @override
  String get followUser => '关注';

  @override
  String get unfollowUser => '取消关注';

  @override
  String get unfollowUserQuestion => '确定不再关注？';

  @override
  String get followingUser => '已关注';

  @override
  String get followStateUnavailable => '无法确认关注状态，请刷新后重试';

  @override
  String get followStateChanged => '关注状态已改变，请刷新后重试';

  @override
  String get followResultUnconfirmed => '无法确认关注结果，请刷新后查看';

  @override
  String get cannotFollowYourself => '不能关注自己的账号';

  @override
  String get newFollowers => '新粉丝';

  @override
  String get noNewFollowers => '暂无新增关注';

  @override
  String get unableToLoadNewFollowers => '无法加载新增关注，请重试';

  @override
  String get superTopicDiscover => '发现';

  @override
  String get superTopicFollowing => '已关注';

  @override
  String get superTopicSearchHint => '搜索超话';

  @override
  String get superTopicEmpty => '暂无超话';

  @override
  String get superTopicUnavailable => '超话暂不可用';

  @override
  String get unableToLoadSuperTopic => '超话加载失败，请重试';

  @override
  String get superTopicNotice => '公告';

  @override
  String get superTopicRules => '超话规则';

  @override
  String get superTopicOffline => '离线副本 · 刷新获取最新内容';

  @override
  String get superTopicCheckIn => '签到';

  @override
  String get superTopicCheckedIn => '今日已签到';

  @override
  String get superTopicPublish => '发超话微博';

  @override
  String get superTopicActionUnavailable => '此操作暂不可用，请刷新确认当前权限';

  @override
  String get superTopicSyncToProfile => '同步到我的微博';

  @override
  String get superTopicUnfollowQuestion => '取消关注此超话？';

  @override
  String get superTopicUnfollowed => '已取消关注';

  @override
  String get filterPlaceholder => '保留过滤提示';

  @override
  String get filterPlaceholderHelp => '开启后可临时查看被过滤内容';

  @override
  String get filterReposts => '转发微博';

  @override
  String get filterImages => '含图片';

  @override
  String get filterVideos => '含视频';

  @override
  String get filterTextOnly => '纯文字';

  @override
  String get filterAccounts => '本地屏蔽的账号';

  @override
  String get filterAccountsHelp => '在用户主页菜单中添加，仅本应用生效';

  @override
  String get filterMuteAccount => '屏蔽此账号';

  @override
  String get filterUnmuteAccount => '取消本地屏蔽';

  @override
  String get filterAccountMuted => '已屏蔽此账号';

  @override
  String get filterAccountUnmuted => '已取消本地屏蔽';

  @override
  String get filterViewOnce => '查看一次';

  @override
  String get filterAddKeyword => '添加关键词';

  @override
  String get filterKeywordHint => '输入要过滤的文字';

  @override
  String get filterSaving => '保存中…';

  @override
  String get filterSaveFailed => '保存失败，请重试。';

  @override
  String get weiboBlockedUsers => '微博黑名单';

  @override
  String get unblockUser => '解除拉黑';

  @override
  String get noBlockedUsers => '黑名单为空';

  @override
  String get profileBlocked => '你已拉黑此用户';

  @override
  String get profileBlockedBy => '此用户限制了与你的互动';

  @override
  String filteredKeyword(String value) {
    return '已过滤 · $value';
  }

  @override
  String filteredAccount(String value) {
    return '已屏蔽 · $value';
  }

  @override
  String filteredContentType(String value) {
    return '已过滤 · $value';
  }

  @override
  String unblockUserConfirm(String value) {
    return '解除对“$value”的拉黑？';
  }

  @override
  String get profileSectionMore => '查看更多';

  @override
  String get profileSectionOpenWeb => '在微博中打开';

  @override
  String get profileSectionUnsupported => '此栏目暂用微博网页版打开';

  @override
  String get profileLikedVideos => '赞过的视频';

  @override
  String get livePhotoLabel => 'Live Photo';

  @override
  String get livePhotoPlaybackHint => '长按播放';

  @override
  String get mediaLivePhotoSaved => '实况照片已保存';

  @override
  String get mediaMotionPhotoSaved => '动态照片已保存';

  @override
  String get mediaPhotoPermission => '请允许访问相册';

  @override
  String get mediaFormatUnsupported => '暂不支持保存此格式';

  @override
  String get mediaTooLarge => '文件过大，无法保存';

  @override
  String get mediaDownloadFailed => '下载失败，请重试';

  @override
  String get subscriptionManage => '管理订阅';

  @override
  String get subscriptionSearchHint => '搜索账号';

  @override
  String get subscriptionIncludeSpecial => '同时看特别关注';

  @override
  String get subscriptionSaveFailed => '未能保存，请重试';

  @override
  String get profileViewCover => '查看头图';

  @override
  String get offlineLibrary => '离线保存';

  @override
  String get offlineAndHistory => '离线保存与历史';

  @override
  String get offlineDownload => '离线保存';

  @override
  String get offlineDownloaded => '已离线保存';

  @override
  String get offlineDownloading => '正在离线保存';

  @override
  String get offlineDownloadPaused => '已暂停';

  @override
  String get offlineDownloadFailed => '离线保存失败';

  @override
  String get offlineEmpty => '还没有离线保存的微博';

  @override
  String get offlineSearch => '搜索离线保存的微博';

  @override
  String get offlineStorageFull => '空间不足，请移除部分离线内容或提高存储上限';

  @override
  String get offlineUnsupported => '暂不支持离线保存此媒体';

  @override
  String get offlineClearCache => '清理缓存';

  @override
  String get offlineKeepSaved => '保留离线保存的微博和媒体';

  @override
  String get offlineStorageReading => '正文与资料';

  @override
  String get offlineStorageMedia => '图片和视频';

  @override
  String get offlineStorageMessages => '消息';

  @override
  String get offlineStorageDownloads => '离线保存的媒体';

  @override
  String get offlineRemoveDownload => '移出离线保存';

  @override
  String get offlineSaveFailed => '保存失败，请重试';

  @override
  String offlineSizeMb(String size) {
    return '$size MB';
  }

  @override
  String get offlineDownloadChanged => '需要更新';

  @override
  String get notificationEnable => '接收系统通知';

  @override
  String get notificationInAppBadges => '应用内红点提示';

  @override
  String get notificationInAppBadgesSubtitle => '控制底栏、消息页与个人主页的未读红点及数字角标';

  @override
  String get notificationMutedChatBadge => '免打扰与关闭提醒的会话角标';

  @override
  String get notificationMutedChatBadgeGray => '弱化灰色数字';

  @override
  String get notificationMutedChatBadgeHidden => '隐藏行内角标';

  @override
  String get notificationComments => '评论';

  @override
  String get notificationLikes => '赞';

  @override
  String get notificationMentions => '@我的';

  @override
  String get notificationFollowers => '新粉丝';

  @override
  String get notificationDirect => '私信';

  @override
  String get notificationGroups => '群聊';

  @override
  String get notificationWifiOnly => '仅 Wi-Fi 检查';

  @override
  String get notificationPermissionOff => '系统通知未开启';

  @override
  String get notificationOpenSettings => '系统设置';

  @override
  String get notificationSaveFailed => '设置未保存，请重试';

  @override
  String get notificationSendTest => '发送测试通知';

  @override
  String get notificationTestTitle => '测试通知';

  @override
  String get notificationTestSent => '测试通知已发送';

  @override
  String get notificationTestFailed => '测试通知发送失败，请重试';

  @override
  String get notificationKeepAlive => '后台常驻检查';

  @override
  String get notificationKeepAliveSubtitle => '显示低优先级状态栏通知，按活动情况每 2–10 分钟检查一次';

  @override
  String get notificationQuietHours => '夜间免打扰（01:00–08:00）';

  @override
  String get notificationAutoStart => '自启动管理';

  @override
  String get notificationBackgroundNote => '后台检查可能延迟';

  @override
  String notificationUnreadCount(int count) {
    return '$count 条未读消息';
  }

  @override
  String notificationFollowerCount(int count) {
    return '新增 $count 位关注者';
  }

  @override
  String get chatPhotoUnsupported => '请选择 JPG、PNG 或 GIF 图片';

  @override
  String get chatPhotoTooLarge => '图片需小于 5 MB';

  @override
  String get notificationRemoteTitle => '微博提醒方式';

  @override
  String get notificationRemoteNote => '跟随微博设置';

  @override
  String get notificationRemoteNumber => '数字';

  @override
  String get notificationRemoteDot => '红点';

  @override
  String get notificationRemoteFollowing => '关注的人显示数字，其他人显示红点';

  @override
  String get notificationRemoteUnknown => '未获取';

  @override
  String get notificationRemoteCached => '已保存的设置 · 更新失败';

  @override
  String get notificationRemoteFailed => '无法获取微博设置';

  @override
  String get notificationRemoteRefresh => '刷新微博设置';

  @override
  String get notificationRemoteFollowingNote => '暂未获取关注人未读数，显示红点。';

  @override
  String get notificationRemoteUnfollow => '未关注人私信';

  @override
  String get notificationRemoteReceive => '接收';

  @override
  String get notificationRemoteReject => '不接收';

  @override
  String get notificationRemotePlacement => '私信位置';

  @override
  String get notificationRemoteInbox => '聊天列表';

  @override
  String get notificationRemoteSeparate => '未关注人消息';

  @override
  String get notificationRemoteDmDisplay => '未关注人私信提醒';

  @override
  String get notificationRemoteGroupReceive => '接收群通知';

  @override
  String get notificationRemoteGroupDisplay => '群通知提醒';

  @override
  String get notificationRemoteProtected => '由微博防护模式管理';

  @override
  String get notificationLocalTitle => '提醒方式';

  @override
  String get notificationRemoteLogin => '登录后查看';

  @override
  String get notificationRemoteSaved => '已保存的设置';

  @override
  String get identityVerified => '已认证';

  @override
  String get identityInactive => '认证已失效';

  @override
  String get identityMember => '会员';

  @override
  String identityVipLevel(int level) {
    return 'VIP $level';
  }

  @override
  String identitySvipLevel(int level) {
    return 'SVIP $level';
  }

  @override
  String get share => '分享';

  @override
  String get shareToChat => '发给微博好友';

  @override
  String get shareCopyText => '复制文字';

  @override
  String get feedNotInterested => '不感兴趣';

  @override
  String get feedNotInterestedSaved => '已反馈';

  @override
  String get feedBlock => '屏蔽';

  @override
  String get feedBlockLocalHelp => '仅在本应用生效';

  @override
  String get shareCopyPostBody => '复制正文';

  @override
  String get shareCopyLink => '复制链接';

  @override
  String get shareMore => '更多分享';

  @override
  String get shareCopied => '已复制';

  @override
  String get shareFailed => '无法分享，请重试';

  @override
  String get shareChooseChat => '选择会话';

  @override
  String shareSendTo(String name) {
    return '发送给 $name';
  }

  @override
  String get shareSendFailed => '发送未确认，请先查看会话';

  @override
  String get shareImage => '分享图片';

  @override
  String get shareVideo => '分享视频';

  @override
  String get shareAccountChanged => '账号已切换，请重新选择会话';

  @override
  String get shareSent => '已发送';

  @override
  String get chatAddAttachment => '添加附件';

  @override
  String get chatAttachPhoto => '照片';

  @override
  String get chatAttachFile => '文件';

  @override
  String get pinPost => '置顶';

  @override
  String get unpinPost => '取消置顶';

  @override
  String get postPinSaved => '已置顶';

  @override
  String get postPinRemoved => '已取消置顶';

  @override
  String get postPinUnavailable => '暂时无法更改置顶';

  @override
  String get postPinPublicOnly => '仅公开微博可置顶';

  @override
  String get postPinNeedsDesktop => '请重新登录后再更改置顶';

  @override
  String get postPinUnconfirmed => '置顶更改未确认，请刷新查看';

  @override
  String get backgroundCheckLatest => '最近后台检查';

  @override
  String get backgroundCheckLoading => '正在读取…';

  @override
  String get backgroundCheckEmpty => '尚无记录';

  @override
  String get backgroundCheckUnavailable => '记录暂不可用';

  @override
  String get backgroundCheckRunning => '正在检查';

  @override
  String get backgroundCheckIncomplete => '未完成';

  @override
  String get backgroundCheckChecked => '已检查';

  @override
  String get backgroundCheckSkipped => '已跳过';

  @override
  String get backgroundCheckFailed => '检查失败';

  @override
  String get backgroundCheckTimedOut => '检查超时';

  @override
  String get backgroundCheckCancelled => '已停止';

  @override
  String get backgroundCheckDisabled => '通知已关闭';

  @override
  String get backgroundCheckSignedOut => '未登录';

  @override
  String get backgroundCheckNoCategories => '未选择通知类型';

  @override
  String get backgroundCheckWifiRequired => '等待 Wi-Fi';

  @override
  String get backgroundCheckBusy => '已有检查进行中';

  @override
  String get backgroundCheckForeground => '应用正在使用';

  @override
  String get backgroundCheckSessionChanged => '账号或设置已更改';

  @override
  String get backgroundCheckSessionExpired => '请重新登录';

  @override
  String get backgroundCheckNoData => '暂无可用数据';

  @override
  String get backgroundCheckNetwork => '网络异常';

  @override
  String get backgroundCheckServiceUnavailable => '服务暂不可用';

  @override
  String get backgroundCheckPermissionOff => '系统通知已关闭';

  @override
  String get backgroundCheckDeliveryFailed => '通知发送失败';

  @override
  String get backgroundCheckQuietHours => '夜间免打扰';

  @override
  String get backgroundCheckRateLimited => '请求过于频繁';

  @override
  String get backgroundCheckSkippedQuietHours => '夜间免打扰，已跳过';

  @override
  String get backgroundCheckSkippedRateLimited => '请求受限，已暂停';

  @override
  String get backgroundCheckDiagnostics => '后台检查诊断';

  @override
  String get backgroundCheckKeepAliveRunning => '运行中';

  @override
  String backgroundCheckNextAt(String time) {
    return '下次检查：$time';
  }

  @override
  String backgroundCheckLastAt(String time) {
    return '上次检查：$time';
  }

  @override
  String backgroundCheckLastTrigger(String trigger) {
    return '上次触发：$trigger';
  }

  @override
  String get backgroundCheckTriggerAlarm => '定时检查';

  @override
  String get backgroundCheckTriggerUnlock => '屏幕解锁';

  @override
  String get backgroundCheckTriggerNetwork => '网络重连';

  @override
  String backgroundCheckRateLimitUntil(String time) {
    return '请求过于频繁，将于 $time 恢复检查';
  }

  @override
  String backgroundCheckNetworkRetryAt(String time) {
    return '网络异常，$time 恢复检查。';
  }

  @override
  String get backgroundCheckNotificationTip => '可将「后台通知检查」通知渠道设为折叠或静默隐藏';

  @override
  String get backgroundCheckNow => '立即检查一次';

  @override
  String get backgroundCheckManualFailed => '检查未完成，请重试';

  @override
  String get backgroundCheckRecentHistory => '最近记录';

  @override
  String backgroundCheckSubmitted(int count) {
    return '已发送 $count 条通知';
  }

  @override
  String backgroundCheckReport(int count) {
    return '后台检查（$count 条）：';
  }

  @override
  String get manageFavoriteTags => '管理标签';

  @override
  String get editFavoriteTags => '编辑标签';

  @override
  String get favoriteTagCreate => '新建标签';

  @override
  String get favoriteTagChooseBookmark => '选择一条收藏来添加新标签';

  @override
  String get favoriteTagRename => '重命名标签';

  @override
  String get favoriteTagDelete => '删除标签';

  @override
  String get favoriteTagDeleteEffect => '删除后，使用此标签的微博会移除该标签，收藏会保留。';

  @override
  String get favoriteTagName => '标签名称';

  @override
  String get favoriteTagNameRequired => '请输入标签名称。';

  @override
  String get favoriteTagNameTooLong => '最多 12 个汉字或 24 个字母/数字';

  @override
  String get favoriteTagNameCharacters => '可用汉字、英文字母、数字、下划线或冒号。';

  @override
  String get favoriteTagDuplicate => '该标签已存在。';

  @override
  String get favoriteTagLimit => '每条收藏最多两个标签。';

  @override
  String get favoriteTagWriteFailed => '标签保存失败，请重试。';

  @override
  String get favoriteTagAssignmentUnavailable => '无法读取这条微博的标签，请刷新后重试。';

  @override
  String get favoriteTags => '收藏标签';

  @override
  String get allFavorites => '全部收藏';

  @override
  String get untaggedFavorites => '未加标签';

  @override
  String get favoriteTagsUnavailable => '标签加载失败';

  @override
  String get emptyFavoriteTag => '暂无收藏';

  @override
  String get returnToReading => '回到刚才';

  @override
  String get profileContinueReading => '继续浏览';

  @override
  String get profileRecordReading => '记录浏览位置';

  @override
  String get profileShowReading => '显示续读入口';

  @override
  String get readingPositionSaveFailed => '位置保存失败';

  @override
  String get mediaLivePhotoShareHint => '接收应用需支持实况照片';

  @override
  String get composerMotionPhotoAddedAsStill => '已按静态图片添加';

  @override
  String get composerLivePhotoEditWarning => '编辑可能影响实况照片效果';

  @override
  String get composerDiscardTitle => '放弃当前输入？';

  @override
  String get composerKeepEditing => '继续编辑';

  @override
  String get composerDiscard => '放弃';

  @override
  String get composerPublicWarning => '发布后，所有人都能看到这条微博。';

  @override
  String get settingsBackgroundBlur => '后台多任务模糊';

  @override
  String get pureBlackAppearance => 'AMOLED 纯黑暗色';

  @override
  String get signInAgain => '重新登录';

  @override
  String imageViewerPage(int index, int total) {
    return '$index / $total';
  }

  @override
  String get shareLongImage => '生成长图';

  @override
  String get posterBackground => '底色';

  @override
  String get posterWhite => '纯白';

  @override
  String get posterPaper => '暖纸';

  @override
  String get posterGray => '柔灰';

  @override
  String get posterDark => '深色';

  @override
  String get posterStackImages => '多图竖排展开';

  @override
  String get posterShowImages => '显示配图';

  @override
  String get posterCounts => '转评赞计数';

  @override
  String get posterIncludeHotComments => '附带热评';

  @override
  String get posterHotComments => '热评精选';

  @override
  String get posterHotCommentsEmpty => '暂无热评';

  @override
  String get posterHotCommentsFailed => '热评加载失败';

  @override
  String get posterQr => '原帖二维码';

  @override
  String get posterScan => '扫码看原帖';

  @override
  String get posterSave => '保存到相册';

  @override
  String get posterSaved => '已保存';

  @override
  String get posterShareFailed => '分享失败，请重试';

  @override
  String get posterClose => '关闭';

  @override
  String get shareLivePhoto => '分享实况照片';

  @override
  String get shareStillImageOnly => '仅分享静态图片';

  @override
  String get shareLivePhotoFailed => '实况照片分享失败';

  @override
  String get postActionInProgress => '处理中…';

  @override
  String get notificationBatteryRestrictions => '后台省电限制';

  @override
  String get notificationBatteryUnrestricted => '不受限制';

  @override
  String get notificationBatteryRestricted => '受省电限制';

  @override
  String get backgroundCheckNoNewAlerts => '暂无新提醒';

  @override
  String get backgroundCheckSkippedWifi => '已跳过，未连接 Wi-Fi';

  @override
  String get backgroundCheckSkippedForeground => '已跳过，应用正在使用';

  @override
  String get officialSettingsTitle => '官方账号与隐私';

  @override
  String get officialSettingsReadOnly => '与微博官网同步，仅供查看。';

  @override
  String get officialSettingsSignIn => '登录后可查看。';

  @override
  String get officialSettingsUnavailable => '暂时无法同步，请重试。';

  @override
  String get officialSettingsCached => '暂时无法同步，显示上次保存的设置。';

  @override
  String get officialSettingsSaved => '已保存的设置';

  @override
  String get officialSettingsLastSync => '上次同步';

  @override
  String officialSettingsSyncTime(String date, String time) {
    return '$date $time';
  }

  @override
  String get officialSettingsProfile => '基础资料';

  @override
  String get officialSettingsPrivacy => '隐私与评论';

  @override
  String get officialSettingsWatermarks => '发布水印';

  @override
  String get officialSettingsNickname => '昵称';

  @override
  String get officialSettingsBio => '简介';

  @override
  String get officialSettingsGender => '性别';

  @override
  String get officialSettingsLocation => '所在地';

  @override
  String get officialSettingsHistory => '微博可见时间';

  @override
  String get officialSettingsLocalRestriction => '不在同城展示我的微博';

  @override
  String get officialSettingsProfileLikes => '主页点赞可见范围';

  @override
  String get officialSettingsProfileComments => '主页评论可见范围';

  @override
  String get officialSettingsAllowedCommenters => '谁能评论我的微博';

  @override
  String get officialSettingsFirewall => '评论防火墙';

  @override
  String get officialSettingsCommentImages => '允许评论带图';

  @override
  String get officialSettingsImageWatermark => '图片水印';

  @override
  String get officialSettingsVideoWatermark => '视频水印';

  @override
  String get officialSettingsWatermarkPosition => '图片水印位置';

  @override
  String get officialSettingsAll => '全部';

  @override
  String get officialSettingsHalfYear => '最近半年';

  @override
  String get officialSettingsOneYear => '最近一年';

  @override
  String get officialSettingsThreeYears => '最近三年';

  @override
  String get officialSettingsCustom => '自定义时间';

  @override
  String get officialSettingsEveryone => '所有人';

  @override
  String get officialSettingsFollowers => '我的粉丝';

  @override
  String get officialSettingsFriends => '好友圈';

  @override
  String get officialSettingsOnlyMe => '仅我自己';

  @override
  String get officialSettingsFollowing => '我关注的人';

  @override
  String get officialSettingsOn => '开启';

  @override
  String get officialSettingsOff => '关闭';

  @override
  String get officialSettingsBottomRight => '底部居右';

  @override
  String get officialSettingsBottomCenter => '底部居中';

  @override
  String get officialSettingsCenter => '图片中心';

  @override
  String get officialSettingsMale => '男';

  @override
  String get officialSettingsFemale => '女';

  @override
  String get officialSettingsUnknown => '暂无信息';

  @override
  String get localFilterRules => '本地关键词 · 永久有效';

  @override
  String get filterEditKeyword => '编辑关键词';

  @override
  String get officialFilterRules => '微博官方屏蔽 · 只读';

  @override
  String get officialFiltersCached => '刷新失败，显示上次同步的规则';

  @override
  String get officialFilterUnknownExpiry => '正文 · 有效期未知';

  @override
  String officialFilterActive(String date) {
    return '正文 · 有效至 $date';
  }

  @override
  String get officialFilterExpired => '正文 · 已过期';

  @override
  String get officialFilterInteraction => '互动';

  @override
  String get officialFilterUnknownScope => '范围未知';

  @override
  String get officialFilterNoWords => '没有屏蔽词';

  @override
  String officialBlockedPosts(int count) {
    return '已屏蔽的微博（$count）';
  }

  @override
  String get officialFilterPartial => '仅显示已同步的部分';

  @override
  String get officialFilterAssistant => '屏蔽小助理';

  @override
  String get officialFilterUnknownAssistant => '未知规则';

  @override
  String get officialFilterNoAssistants => '没有屏蔽规则';

  @override
  String get officialFilterAssistantFirstPage => '仅显示首批规则';

  @override
  String get officialFilterNoPosts => '没有已屏蔽的微博';

  @override
  String get officialFilterUnknownPost => '已屏蔽的微博';

  @override
  String filteredOfficialKeyword(String word) {
    return '微博屏蔽词：$word';
  }

  @override
  String get filteredOfficialPost => '此微博已屏蔽';

  @override
  String get searchRecent => '最近搜索';

  @override
  String get searchClearRecentQuestion => '清空最近搜索？';

  @override
  String searchRemoveRecent(String query) {
    return '移除$query';
  }

  @override
  String get searchHistoryUpdateFailed => '更新失败，请重试';

  @override
  String get searchExpandRecent => '展开';

  @override
  String get searchCollapseRecent => '收起';

  @override
  String get articleCardLabel => '头条文章';

  @override
  String get articleOpenWeb => '网页打开';

  @override
  String get articleRetryLoad => '重试加载';

  @override
  String get articleLockedNotice => '全文需会员或付费阅读，请在网页中解锁后重试';

  @override
  String get articleBodyUnavailable => '暂时无法加载全文，请重试或在网页中查看';

  @override
  String get articleReadOnWeb => '在网页中阅读全文';

  @override
  String get pollCardLabel => '投票';

  @override
  String get pollOpenWeb => '查看投票';

  @override
  String get pollOngoing => '进行中';

  @override
  String get pollEnded => '已结束';

  @override
  String get pollSingle => '单选';

  @override
  String get pollMultiple => '多选';

  @override
  String pollParticipants(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString 人参与';
  }

  @override
  String pollVotes(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString 票';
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

    return '剩余 $countString 天';
  }

  @override
  String pollHoursLeft(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '剩余 $countString 小时';
  }

  @override
  String pollMinutesLeft(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '剩余 $countString 分钟';
  }

  @override
  String get followGroupsTitle => '关注分组';

  @override
  String get followGroupsDefault => '默认分组';

  @override
  String get followGroupsCustom => '自定义分组';

  @override
  String get followGroupsEmpty => '暂无关注分组';

  @override
  String get followGroupsViewMembers => '查看成员';

  @override
  String get followGroupsMembersTitle => '分组成员';

  @override
  String get followGroupsEmptyMembers => '暂无成员';

  @override
  String get followGroupsMembersUnavailable => '暂时无法查看成员，请重试。';

  @override
  String get followGroupsAccountChanged => '登录状态已变化，请返回后重新打开。';

  @override
  String get readingLocalSearch => '搜索本地微博';

  @override
  String get readingFilterAll => '全部';

  @override
  String get readingFilterMedia => '含媒体';

  @override
  String get readingNoMatches => '没有匹配的微博';

  @override
  String get readingResetSearch => '清除搜索和筛选';

  @override
  String get readingSelect => '选择';

  @override
  String get readingSelectAll => '全选';

  @override
  String get readingDeselectAll => '取消全选';

  @override
  String readingSelectedCount(int count) {
    return '已选 $count 项';
  }

  @override
  String get readingSelectPost => '选择微博';

  @override
  String get readingRemoveSelected => '移除所选';

  @override
  String get readingRemoveSelectedQuestion => '移除所选微博？';

  @override
  String get readingRemove => '移除';

  @override
  String get readingRemoved => '已移除';

  @override
  String get readingRemoveFailed => '移除失败，请重试';

  @override
  String get readingRemoveDownloadImpact => '将移除微博的离线副本及其离线媒体。';

  @override
  String get readingRemoveHistoryImpact => '只移除本机浏览记录。';

  @override
  String get readingRemoveHistoryPost => '移除这条浏览记录';

  @override
  String get readingClearHistoryImpact => '清空当前账号在本机的全部浏览历史。';

  @override
  String get chatContactsLoadFailed => '好友加载失败，请重试';

  @override
  String get chatInviteFailed => '无法邀请这些好友';

  @override
  String get chatChooseMutualFriends => '请选择互相关注的好友';

  @override
  String get chatRemoteSearchFailed => '搜索失败，请重试';

  @override
  String get chatGroupLoadFailed => '群资料加载失败，请重试';

  @override
  String get chatGroupNotMember => '你已不在此群';

  @override
  String get chatGroupLeaveUnconfirmed => '退出未确认，请先查看群列表';

  @override
  String get chatGroupRemoveFailed => '无法移除此成员';

  @override
  String get chatGroupAdminChangeFailed => '无法更改此成员的权限';

  @override
  String get chatGroupActionUnconfirmed => '操作未确认，请先查看群资料';

  @override
  String get chatRemoteAccountChanged => '账号或会话已切换';

  @override
  String get chatGroupManageDenied => '你没有群管理权限';

  @override
  String get chatGroupActionFailed => '操作失败，请重试';

  @override
  String get bottomCompose => '新微博';

  @override
  String get bottomNotifications => '消息';

  @override
  String get composerPublish => '发布';

  @override
  String get searchOpenSharedPost => '打开微博正文';

  @override
  String groupedRepostCount(int count) {
    return '$count 人连续转发了同一条微博';
  }

  @override
  String get groupedRepostCollapse => '合并';

  @override
  String get groupedRepostExpand => '展开单看';

  @override
  String get followedTopicsAll => '全部';

  @override
  String followedTopicNotCheckedIn(String name) {
    return '$name，尚未签到';
  }

  @override
  String get settingsEditProfile => '编辑个人资料';

  @override
  String get settingsEditProfileShort => '编辑资料';

  @override
  String get settingsPrivacyWatermark => '官方隐私与水印';

  @override
  String get settingsAppearanceDisplay => '外观与显示';

  @override
  String get settingsAppearanceMode => '外观模式';

  @override
  String get settingsHaptics => '触感反馈';

  @override
  String get settingsBodyTextSize => '正文字号';

  @override
  String get settingsInterfaceLanguage => '界面语言';

  @override
  String get settingsShowFeedActions => '信息流显示转评赞按钮';

  @override
  String get settingsShowIpLocation => '显示 IP 属地';

  @override
  String profileIpLocation(String region) {
    return 'IP 属地：$region';
  }

  @override
  String get settingsGroupReposts => '合并连续重复转发';

  @override
  String get settingsSquareSingleImage => '单图方形裁切';

  @override
  String get settingsShowTrending => '搜索页显示热搜';

  @override
  String get settingsReadingPosition => '阅读位置记忆';

  @override
  String get settingsHomeReadingPosition => '记住首页阅读位置';

  @override
  String get settingsProfileRecording => '记住个人主页阅读位置';

  @override
  String get settingsProfilePrompt => '显示个人主页续读提示';

  @override
  String get settingsImageLoading => '自动加载高清大图';

  @override
  String get settingsImagesAlways => '始终加载';

  @override
  String get settingsImagesWifi => '仅 Wi-Fi';

  @override
  String get settingsOff => '关闭';

  @override
  String get settingsRefreshPages => '每次刷新加载页数';

  @override
  String get settingsBlocking => '屏蔽与黑名单';

  @override
  String get settingsOfficialBlockedKeywords => '官方屏蔽关键词';

  @override
  String get settingsOfficialBlockedPosts => '官方屏蔽微博';

  @override
  String get settingsBackgroundNotifications => '后台提醒与通知偏好';

  @override
  String get settingsEnabled => '已开启';

  @override
  String get settingsDisabled => '已关闭';

  @override
  String get settingsStorageCache => '存储与缓存';

  @override
  String get settingsRuntimeDiagnostics => '问题反馈与诊断';

  @override
  String get settingsAboutLicenses => '关于与开源许可';

  @override
  String get settingsLogoutCurrent => '退出当前账号';

  @override
  String get settingsClearLocalSearch => '清空本地搜索历史';

  @override
  String get settingsClearLocalSearchMessage => '此设备上所有账号和访客的搜索记录都会被清除。';

  @override
  String get settingsSearchHint => '搜索设置';

  @override
  String get settingsSearchEmpty => '没有找到相关设置';

  @override
  String get settingsSaveFailed => '保存失败，请重试。';

  @override
  String get composerShowKeyboard => '切换到键盘';

  @override
  String get profileViewOriginalPost => '查看原微博';

  @override
  String get profileAlbumViewFull => '查看大图';

  @override
  String get profileAlbumSaveImage => '保存图片';

  @override
  String profileLastSeen(String post) {
    return '上次看到：$post';
  }

  @override
  String get profileLastSeenPost => '上次看到的微博';

  @override
  String get profileLastSeenJump => '跳转';

  @override
  String get profileLastSeenDismiss => '关闭上次看到提示';

  @override
  String get profileLastSeenMissing => '找不到上次看到的微博';

  @override
  String get homeDefaultBoard => '默认首页板块';

  @override
  String get homeDefaultBoardSet => '设为默认首页板块';

  @override
  String get longPressToCompose => '长按底栏加号发微博';

  @override
  String get tabHorizontalSwipe => '标签页左右滑动切换';

  @override
  String get composeAccidentalTap => '误点了发微博？可开启“长按底栏加号发微博”';

  @override
  String get composeGuardEnable => '开启';

  @override
  String get homeTopBarGlass => '顶栏毛玻璃效果';

  @override
  String get detailActionBarPosition => '详情页操作栏位置';

  @override
  String get detailActionBarBottomRight => '右下（默认）';

  @override
  String get detailActionBarBottomLeft => '左下';

  @override
  String get searchScopePosts => '综合';

  @override
  String get searchScopePeople => '用户';

  @override
  String get searchScopeTopics => '话题';

  @override
  String get searchScopeFollowing => '关注';

  @override
  String get searchScopeHistory => '本地';

  @override
  String get searchScopeRealtime => '实时';

  @override
  String get searchScopeImages => '图片';

  @override
  String get searchScopeVideos => '视频';

  @override
  String get searchScopeHot => '热门';

  @override
  String get searchScopeSuperTopics => '超话';

  @override
  String get searchFilter => '筛选';

  @override
  String get searchClearFilters => '清空';

  @override
  String get searchApplyFilters => '应用筛选';

  @override
  String get searchFilterType => '微博类型';

  @override
  String get searchFilterContent => '内容包含';

  @override
  String get searchFilterTime => '发布时间';

  @override
  String get searchFilterOriginal => '原创';

  @override
  String get searchFilterFollowing => '关注人';

  @override
  String get searchFilterVerified => '认证用户';

  @override
  String get searchFilterMedia => '媒体';

  @override
  String get searchFilterViewpoint => '观点';

  @override
  String get searchFilterShortLink => '含短链';

  @override
  String get searchFilterAnyTime => '不限';

  @override
  String get searchFilterHour1 => '近 1 小时';

  @override
  String get searchFilterHour24 => '近 24 小时';

  @override
  String get searchFilterDay7 => '近 7 天';

  @override
  String get searchFilterDay30 => '近 30 天';

  @override
  String get searchFilterCustomTime => '自定义';

  @override
  String get searchFilterStartHour => '开始小时';

  @override
  String get searchFilterEndHour => '结束小时';

  @override
  String get searchFilterInvalidRange => '结束时间不能早于开始时间。';

  @override
  String get accountSwitchFailed => '无法切换账号，请重试或重新登录。';

  @override
  String get addAccount => '添加账号';

  @override
  String get closeComposerDiscard => '不保存';

  @override
  String get closeComposerDraft => '要保存这份草稿吗？';

  @override
  String get currentAccount => '当前';

  @override
  String get draftClear => '清空';

  @override
  String get draftClearMessage => '此账号的所有草稿和其中的图片都会删除。';

  @override
  String get draftClearTitle => '清空草稿箱？';

  @override
  String get draftDelete => '删除草稿';

  @override
  String get draftDeleteFailed => '无法删除草稿，请重试。';

  @override
  String get draftKindPost => '原帖';

  @override
  String draftPhotoCount(int count) {
    return '$count 张图片';
  }

  @override
  String draftUpdatedDays(int count) {
    return '$count 天前';
  }

  @override
  String draftUpdatedHours(int count) {
    return '$count 小时前';
  }

  @override
  String draftUpdatedMinutes(int count) {
    return '$count 分钟前';
  }

  @override
  String get draftUpdatedNow => '刚刚';

  @override
  String get hapticAll => '增强（所有点按）';

  @override
  String get hapticMinimal => '轻柔（仅重要操作）';

  @override
  String get hapticOff => '关闭';

  @override
  String get hapticTiered => '标准';

  @override
  String get logoutSavedAccountMessage => '此账号的网页登录和本机缓存将被清除，之后可重新登录。';

  @override
  String get saveDraft => '保存草稿';

  @override
  String get switchAccount => '切换账号';

  @override
  String get translateText => '翻译';

  @override
  String get translationOnline => '用 Google 翻译';

  @override
  String get translationOnlineDisclosure => '所选文字会发送给 Google 翻译。';

  @override
  String get translationOpenFailed => '无法打开翻译，请重试。';

  @override
  String get translationUnavailable => '系统翻译不可用。你可以复制文字，或选择在线翻译。';

  @override
  String get videoBrightness => '亮度';

  @override
  String get videoPlaybackSpeed => '播放速度';

  @override
  String videoSeekBackwardSeconds(int seconds) {
    return '−$seconds 秒';
  }

  @override
  String videoSeekForwardSeconds(int seconds) {
    return '+$seconds 秒';
  }

  @override
  String get videoSpeedBoost => '2.0x 倍速播放中';

  @override
  String get videoSpeedBoostSlideUpToLock => '上滑锁定倍速';

  @override
  String get videoSpeedBoostReleaseToLock => '松手锁定 2.0x 倍速';

  @override
  String get videoSpeedBoostLocked => '已锁定 2.0x 倍速';

  @override
  String videoSpeedRestore(String speed) {
    return '恢复 $speed';
  }

  @override
  String videoSpeedValue(String speed) {
    return '${speed}x';
  }

  @override
  String get videoVolume => '音量';

  @override
  String get writeWeibo => '写微博';

  @override
  String get draftSentCleanupFailed => '已发送，但未能删除草稿。';

  @override
  String get notificationFilterTitle => '筛选通知';

  @override
  String get notificationFilterPosts => '微博';

  @override
  String get notificationFilterFollowing => '关注';

  @override
  String get notificationFilterOriginal => '原创';

  @override
  String get notificationFilterMentions => '提及评论';

  @override
  String get notificationFilterFollowingComments => '关注人评论';

  @override
  String get notificationFilterReceived => '收到';

  @override
  String get notificationFilterSent => '发出';

  @override
  String get backupSettings => '备份与恢复';

  @override
  String get backupFiles => '备份文件';

  @override
  String get backupContents => '备份包含设置和列表。离线保存的微博和媒体留在本机。';

  @override
  String get backupExport => '导出备份文件';

  @override
  String get backupImport => '从备份文件恢复';

  @override
  String get backupCreate => '创建备份';

  @override
  String get backupRefresh => '刷新备份';

  @override
  String get backupRestore => '恢复备份';

  @override
  String get backupMerge => '合并';

  @override
  String get backupMergeDescription => '保留现有列表项目，加入备份中的项目，并采用备份设置。';

  @override
  String get backupOverwrite => '覆盖';

  @override
  String get backupOverwriteDescription => '替换备份所含的设置和列表。备份列表中没有的本地项目将被移除。';

  @override
  String get backupDelete => '删除备份';

  @override
  String get backupDeleteDescription => '将永久删除此备份文件。';

  @override
  String get backupCloudUnavailable => '云备份不可用';

  @override
  String get backupCloudFiles => '导出或导入时，可在“文件”里选择 iCloud Drive。';

  @override
  String get backupSaved => '备份已保存';

  @override
  String get backupRestored => '备份已恢复';

  @override
  String get backupInvalid => '备份文件无效或版本不受支持。';

  @override
  String get backupFailed => '备份操作失败，请重试。';

  @override
  String get backupAccountChanged => '账号已切换，请重新打开备份与恢复。';

  @override
  String get backupLoginRequired => '请登录后恢复本地订阅。';

  @override
  String get backupRollbackFailed => '恢复失败，部分设置可能已更改。';

  @override
  String get imageVisionScan => '识别图中二维码';

  @override
  String get imageVisionText => '提取图中文字';

  @override
  String get imageVisionCodes => '识别结果';

  @override
  String get imageVisionScanning => '识别中…';

  @override
  String get imageVisionNoCodes => '未找到二维码或条形码。';

  @override
  String get imageVisionNoText => '未识别到文字。';

  @override
  String get imageVisionUnavailable => '此设备暂不支持图片识别。';

  @override
  String get imageVisionFailed => '无法识别这张图片，请重试。';

  @override
  String get imageVisionOpenPost => '打开微博正文';

  @override
  String get imageVisionOpenProfile => '打开微博主页';

  @override
  String get imageVisionCopyCode => '复制内容';

  @override
  String get imageVisionOpenExternal => '外部打开';

  @override
  String get imageVisionCopyAll => '复制全文';

  @override
  String get chatRecordVoice => '录制语音';

  @override
  String get chatStartRecording => '开始录音';

  @override
  String get chatRecording => '录音中';

  @override
  String get chatRecordingPermission => '请在系统设置中允许麦克风访问。';

  @override
  String get chatRecordingFailed => '录音失败，请重试。';

  @override
  String get chatRecordingTooShort => '录音时间太短。';

  @override
  String get chatVoiceMessage => '语音消息';

  @override
  String get chatVideoMessage => '视频消息';

  @override
  String get chatSaveAttachment => '保存文件';

  @override
  String get backupDownloading => 'iCloud 正在下载备份，请稍后重试。';

  @override
  String get postEdited => '已编辑';

  @override
  String get editHistoryTitle => '编辑记录';

  @override
  String get editHistoryEmpty => '暂无可查看的编辑记录';

  @override
  String get editHistoryCurrent => '当前版本';

  @override
  String get editHistoryOriginal => '原始版本';

  @override
  String editHistoryVersion(int number) {
    return '第 $number 次编辑';
  }

  @override
  String get longPressToComposeHint => '请长按底栏加号发微博';

  @override
  String get meTabPosts => '微博';

  @override
  String get meTabComments => '评论';

  @override
  String get meTabLikes => '赞';

  @override
  String get meTabFavorites => '收藏';

  @override
  String get meTabAlbum => '相册';

  @override
  String get meTabHistory => '历史';

  @override
  String get welcomeSkip => '跳过';

  @override
  String get welcomeTitle => '欢迎使用 FlutterWeibo';

  @override
  String get welcomeSubtitle => '完成以下设置，获得完整浏览与消息体验';

  @override
  String get welcomeLoginTitle => '登录微博账号';

  @override
  String get welcomeLoginDoneSubtitle => '已完成登录';

  @override
  String get welcomeLoginSubtitle => '查看关注动态、私信与互动，登录信息仅保存在本机';

  @override
  String get welcomeLoginDone => '已登录';

  @override
  String get welcomeLoginAction => '去登录';

  @override
  String get welcomeNotificationTitle => '开启消息通知';

  @override
  String get welcomeNotificationDoneSubtitle => '已允许系统通知，新消息可及时提醒';

  @override
  String get welcomeNotificationSubtitle => '允许发送通知，以便及时收到私信与特别关注提醒';

  @override
  String get welcomeBatteryTitle => '后台电量无限制';

  @override
  String get welcomeBatteryDoneSubtitle => '已设为无限制，后台消息提醒可及时送达';

  @override
  String get welcomeBatterySubtitle => '避免系统省电限制导致私信与通知延迟';

  @override
  String get welcomeAutoStartTitle => '允许后台自动启动';

  @override
  String get welcomeAutoStartDoneSubtitle => '已打开系统自启动设置';

  @override
  String get welcomeAutoStartSubtitle => '确保应用在后台被清理后仍能接收新消息提醒';

  @override
  String get welcomeActionEnabled => '已开启';

  @override
  String get welcomeActionConfigured => '已查看';

  @override
  String get welcomeActionGoSettings => '去设置';

  @override
  String get welcomeStart => '开始使用';

  @override
  String get settingsSetupWizard => '设置向导';

  @override
  String get settingsSetupWizardSubtitle => '重新打开启动引导，配置登录、通知与后台权限';

  @override
  String get settingsAutoPlayVideo => '点进视频自动播放';

  @override
  String get settingsMuteVideo => '视频默认静音播放';

  @override
  String get settingsMuteLivePhoto => '实况照片静音播放';

  @override
  String get settingsVideoGestures => '视频手势控制';

  @override
  String get videoMute => '静音';

  @override
  String get videoUnmute => '取消静音';

  @override
  String get videoGesturesEnabledToast => '已开启视频手势控制';

  @override
  String get videoGesturesDisabledToast => '已关闭视频手势控制';

  @override
  String get videoExpandFullscreen => '展开全屏';

  @override
  String get videoEnterFullscreen => '全屏';

  @override
  String get videoExitFullscreen => '退出全屏';

  @override
  String get videoRotateToFullscreen => '点击横屏';

  @override
  String get videoCloseFloating => '关闭悬浮窗';

  @override
  String get videoCollapseFloating => '收折悬浮窗';

  @override
  String get videoUnfoldFloating => '展开悬浮窗';

  @override
  String get profileViewAvatar => '查看头像';

  @override
  String get profileBackToTop => '回到顶部';

  @override
  String get settingsLoopVideo => '视频循环播放';

  @override
  String get videoLoopOn => '关闭循环播放';

  @override
  String get videoLoopOff => '开启循环播放';

  @override
  String get videoLoopEnabledToast => '已开启循环播放';

  @override
  String get videoLoopDisabledToast => '已关闭循环播放';

  @override
  String get liveCardLabel => '微博直播';

  @override
  String get liveStatusLive => '直播中';

  @override
  String get liveStatusReplay => '直播回放';

  @override
  String get liveOpenWebRoom => '网页直播间';

  @override
  String get liveLoading => '正在加载直播流…';

  @override
  String get liveEndedTitle => '直播已结束';

  @override
  String get liveEndedNoReplayMessage => '该直播已结束，暂无可播放的回放视频。';

  @override
  String get liveUnavailableTitle => '无法播放该直播';

  @override
  String get liveRestrictedMessage => '该直播受观看权限或付费限制，暂不支持应用内播放。';

  @override
  String get unrecognizedLinkTitle => '无法打开该链接';

  @override
  String get liveUnavailableMessage => '未能识别或解析该直播链接，可能已失效、无回放或暂不支持应用内打开。';

  @override
  String get unrecognizedLinkMessage => '未能识别该链接内容，暂不支持在应用内直接打开。';

  @override
  String get openInSystemBrowser => '在系统浏览器中打开';

  @override
  String get linkDialogClose => '关闭';

  @override
  String get videoAudioOnly => '仅音频后台听';

  @override
  String get copyFullText => '复制全文';

  @override
  String get longPressToRepostAndComment => '长按才触发转评赞';

  @override
  String get longPressToRepostAndCommentHint => '请长按转发、评论或点赞';

  @override
  String get repostCommentAccidentalTap => '误点了转发或评论？可开启“长按才触发转评赞”';

  @override
  String get feedLikeAccidentalTap => '误点赞了吗？可开启“长按才触发转评赞”';

  @override
  String get bottomTabTopAccidentalTap => '误触底栏回顶了吗？可设为“仅双击回顶”';

  @override
  String get bottomTabTopGuardSwitch => '切换为仅双击回顶';

  @override
  String get videoMuteHabitPrompt => '已连续静音播放？可开启“视频默认静音播放”';

  @override
  String get followsYouBadge => '关注了你';

  @override
  String get followBackUser => '回关';

  @override
  String get commonFollowsTab => '共同关注';

  @override
  String followedByFollowingSummary(String names, int count) {
    return '我关注的 $names 等 $count 人也关注了TA';
  }

  @override
  String followedByFollowingSummaryExact(String names) {
    return '我关注的 $names 也关注了TA';
  }

  @override
  String get commonFollowsSectionMutual => '我和TA共同关注的人';

  @override
  String get commonFollowsSectionKnownFollowers => '我关注的人也关注了TA';

  @override
  String get commonFollowsEmpty => '暂无共同关注';

  @override
  String get settingsAutoRefreshOnColdStart => '启动时自动刷新';

  @override
  String get settingsFeedRefreshOrder => '刷新后浏览位置';

  @override
  String get settingsFeedRefreshOrderHint => '决定刷新后直接看顶部最新微博，还是保留原位向上刷未读';

  @override
  String get feedRefreshOrderNewestFirst => '从新到旧';

  @override
  String get feedRefreshOrderOldestFirst => '从旧到新';

  @override
  String get weiboRateLimitedTryAgainLater => '请求过于频繁或触发微博验证，请稍后再试';

  @override
  String get weiboServerErrorTryAgainLater => '微博服务器暂时异常，请稍后再试';

  @override
  String get unableToParseResponseTryAgain => '暂时无法读取内容，请重试';

  @override
  String get copyErrorDetails => '复制诊断码';

  @override
  String get errorDetailsCopied => '已复制诊断信息';

  @override
  String get followGroupsCreate => '新建分组';

  @override
  String get followGroupsEdit => '编辑分组';

  @override
  String get followGroupsRename => '编辑名称与公开';

  @override
  String get followGroupsDelete => '删除分组';

  @override
  String followGroupsDeleteConfirm(String name) {
    return '确定删除分组“$name”吗？分组内的关注对象不会被取消关注。';
  }

  @override
  String get followGroupsNameLabel => '分组名称';

  @override
  String get followGroupsNameHint => '填写名称（1–8 个字）';

  @override
  String get followGroupsNameEmpty => '请输入分组名称';

  @override
  String get followGroupsNameTooLong => '分组名称最多 8 个字';

  @override
  String get followGroupsPublicToggle => '公开分组';

  @override
  String get followGroupsPublicHint => '开启后他人可在你的主页看到此分组';

  @override
  String get followGroupsPublicBadge => '公开';

  @override
  String get followGroupsReorder => '调整排序';

  @override
  String get followGroupsReorderHint => '拖动右侧手柄调整自定义分组顺序';

  @override
  String get followGroupsReorderSaved => '分组顺序已保存';

  @override
  String get followGroupsCreated => '分组已创建';

  @override
  String get followGroupsUpdated => '分组已更新';

  @override
  String get followGroupsDeleted => '分组已删除';

  @override
  String get followGroupsSetGroup => '设置分组';

  @override
  String get followGroupsSaved => '分组已保存';

  @override
  String get followGroupsActionFailed => '分组操作失败，请重试。';

  @override
  String get followGroupsAddMembers => '添加成员';

  @override
  String followGroupsAddMembersAction(int count) {
    return '添加 ($count)';
  }

  @override
  String get followGroupsMembersAdded => '已添加到分组';

  @override
  String get followGroupsRemoveMember => '移出此分组';

  @override
  String followGroupsRemoveMemberConfirm(String name) {
    return '确定将“$name”移出此分组吗？不会取消关注对方。';
  }

  @override
  String get followGroupsMemberRemoved => '已移出分组';

  @override
  String get followGroupsAlreadyInGroup => '已在分组';

  @override
  String get followGroupsSearchFollowingHint => '搜索已关注的人';

  @override
  String get followGroupsManage => '管理分组';

  @override
  String get followGroupsSpecialFollow => '特别关注';

  @override
  String get followGroupsNoCustomYet => '暂无自定义分组';

  @override
  String get settingsVideoBackgroundExit => '视频退到后台时';

  @override
  String get settingsVideoPageExit => '返回上一页时视频';

  @override
  String get videoExitBehaviorOff => '停止播放';

  @override
  String get videoExitBehaviorFloating => '自动悬浮窗播放';

  @override
  String get videoExitBehaviorAudioOnly => '仅音频播放';

  @override
  String videoMenuBackgroundExit(String mode) {
    return '退出到后台：$mode';
  }

  @override
  String videoMenuPageExit(String mode) {
    return '退出到前一页：$mode';
  }

  @override
  String get videoMenuGesturesEnabled => '手势控制：已开启';

  @override
  String get videoMenuGesturesDisabled => '手势控制：已关闭';

  @override
  String videoBackgroundExitToast(String mode) {
    return '退出到后台已设为：$mode';
  }

  @override
  String videoPageExitToast(String mode) {
    return '退出到前一页已设为：$mode';
  }

  @override
  String get topTabDoubleTapSetting => '顶部导航栏双击';

  @override
  String get topTabDoubleTapScrollAndRefresh => '回顶并刷新';

  @override
  String get topTabDoubleTapRefreshAtTop => '仅在顶部时刷新';

  @override
  String get topTabDoubleTapScrollOnly => '仅返回顶部';

  @override
  String get topTabDoubleTapOff => '关闭';

  @override
  String get detailFoldedCommentsDivider => '以下为折叠评论';

  @override
  String get detailPossibleFoldedComments => '部分评论可能已被折叠';

  @override
  String get detailLoadFoldedComments => '查看折叠评论';

  @override
  String get detailLoadingFoldedComments => '正在加载折叠评论…';

  @override
  String get detailNoFoldedCommentsFound => '未获取到折叠评论（可能已被删除或受微博限制）';

  @override
  String get repostOptions => '转发操作';

  @override
  String get viewPostDetail => '查看微博详情';

  @override
  String get viewAuthorProfile => '查看主页';

  @override
  String get chatCopy => '复制';

  @override
  String get chatCopied => '已复制';

  @override
  String get chatRecall => '撤回';

  @override
  String get chatRecalled => '消息已撤回';

  @override
  String get chatRecallExpired => '只能撤回三分钟之内的消息';

  @override
  String get chatReact => '表态';

  @override
  String get chatReactFailed => '表态失败，请重试';

  @override
  String get chatDeleteMessage => '删除';

  @override
  String get chatDeleteMessageConfirm => '删除这条消息？';

  @override
  String get chatForward => '转发';

  @override
  String get chatActionFailed => '操作失败，请重试';

  @override
  String chatReplyingTo(String sender) {
    return '回复 $sender';
  }

  @override
  String get chatCancelReply => '取消回复';

  @override
  String get chatWebImSessionBanner => '网页登录已过期，引用回复等部分功能暂不可用';

  @override
  String get chatReverifySession => '重新验证';

  @override
  String get chatReplyRequiresWebSession => '引用回复需先完成网页登录验证';

  @override
  String get chatQuoteAttachment => '[附件]';

  @override
  String viewAllRepliesCount(int count) {
    return '查看全部 $count 条回复';
  }

  @override
  String repliesCountHeader(int count) {
    return '共 $count 条回复';
  }

  @override
  String allRepliesSheetTitle(int count) {
    return '全部回复 ($count)';
  }

  @override
  String get viewCommentImages => '查看图片';

  @override
  String viewCommentImagesCount(int count) {
    return '查看图片 ($count)';
  }

  @override
  String get deleteComment => '删除评论';

  @override
  String get deleteCommentQuestion => '删除这条评论？';

  @override
  String get deleteCommentWarning => '删除后将无法恢复。';

  @override
  String get commentDeleted => '已删除评论';

  @override
  String replyInputHint(String author) {
    return '回复 @$author…';
  }

  @override
  String replyingToTarget(String author) {
    return '回复 @$author';
  }

  @override
  String get imageCommentPlaceholder => '图片评论';

  @override
  String get viewReplyChain => '查看对话链';

  @override
  String get replyChainTitle => '评论对话';

  @override
  String get backToAllReplies => '返回全部回复';

  @override
  String get replyChainDeletedComment => '原评论已删除';

  @override
  String get replyChainMissingComment => '被回复的评论未加载或已删除';

  @override
  String get replyChainUnloadedSummary => '原评论暂未加载';

  @override
  String get replyChainLoadMoreContext => '加载更多回复以补全上下文';

  @override
  String get replyChainFootnote => '仅显示已加载评论之间的回复关系';

  @override
  String get settingsStripPhotoExif => '上传图片清除定位与拍摄信息';

  @override
  String get bottomTabCurrentIconTap => '轻点当前底栏图标';

  @override
  String get bottomTabTapSingleTopDoubleRefresh => '单击回顶，双击刷新';

  @override
  String get bottomTabTapDoubleTopOnly => '仅双击回顶';

  @override
  String get segmentSystem => '系统';

  @override
  String get segmentExtraLarge => '特大';

  @override
  String get settingsFollowSystemTextSize => '跟随系统字号';

  @override
  String get settingsGroupAccount => '账号';

  @override
  String get settingsGroupFeedMediaControls => '浏览、媒体与交互';

  @override
  String get settingsGroupNotificationsPrivacy => '通知与隐私';

  @override
  String get settingsGroupDataSupportAbout => '数据、支持与关于';

  @override
  String get settingsFeedCardPreferences => '信息流卡片与阅读偏好';

  @override
  String get settingsVideoPlaybackPreferences => '视频与实况播放偏好';

  @override
  String get settingsNavigationGesturePreferences => '导航与防误触手势';

  @override
  String get settingsFilterHideContentTypes => '隐藏以下内容类型';

  @override
  String get settingsOfficialBlockingGroup => '微博账号同步屏蔽';

  @override
  String get settingsPendingOfflineSaves => '待完成的离线保存';

  @override
  String get settingsPermissionsAndGuide => '权限与启动引导';

  @override
  String settingsEnabledCountValue(int enabled, int total) {
    return '已开启 $enabled/$total';
  }

  @override
  String officialBlockingRemoveKeywordQuestion(String keyword) {
    return '解除“$keyword”的官方屏蔽？本地过滤规则会保留。';
  }

  @override
  String get officialBlockingRemoveKeywordAction => '解除屏蔽';

  @override
  String get officialBlockingRemovePostQuestion => '解除这条微博的官方屏蔽？';

  @override
  String get officialBlockingResultUnconfirmed => '暂未确认是否生效，请刷新查看';

  @override
  String get officialBlockingKeywordsTitle => '官方屏蔽关键词';

  @override
  String get officialBlockingPostsTitle => '官方屏蔽微博';

  @override
  String get officialBlockingKeywordsNote => '同步自微博账号，官方关键词屏蔽有效期通常为 30 天。';

  @override
  String get officialBlockingPostsNote => '同步自微博账号，管理在微博首页隐藏的单条微博。';

  @override
  String get officialBlockingAddKeyword => '添加官方屏蔽词';

  @override
  String get officialBlockingAddPost => '屏蔽单条微博';

  @override
  String get officialBlockingShowingCached => '当前显示上次同步的记录，请刷新确认';

  @override
  String officialBlockingPostTitle(String id) {
    return '微博 $id';
  }

  @override
  String get officialBlockingScopeUnknown => '生效范围未知';

  @override
  String get officialBlockingPostUnavailable => '微博内容不可用';

  @override
  String get officialBlockingEmptyKeywords => '暂无官方屏蔽关键词';

  @override
  String get officialBlockingEmptyPosts => '暂无官方屏蔽微博';

  @override
  String get officialBlockingKeywordLabel => '关键词';

  @override
  String get officialBlockingPostIdLabel => '微博数字 ID';

  @override
  String get officialBlockingScopePosts => '微博正文';

  @override
  String get officialBlockingExpires30Days => '有效期 30 天';

  @override
  String get officialBlockingScopeInteractions => '评论与私信互动';

  @override
  String get officialBlockingScopeInteractionsHint => '评论、转发和未关注人私信';

  @override
  String get officialBlockingPostEffectHint => '该微博将从你的微博首页时间线中隐藏。';

  @override
  String get officialBlockingInputRetained => '暂未确认是否生效，请刷新查看（当前输入已保留）。';

  @override
  String get officialBlockingConfirmAction => '屏蔽';

  @override
  String get officialPrefsTitle => '官方隐私与水印';

  @override
  String get officialPrefsReadOnlyNote => '只读展示微博账号在官网的设置。';

  @override
  String get officialPrefsSignInRequired => '请先登录微博';

  @override
  String get officialPrefsLoadFailed => '暂时无法读取，请重试';

  @override
  String get officialPrefsRefreshFailedCached => '刷新失败，当前显示上次记录';

  @override
  String officialPrefsLastChecked(String time) {
    return '上次同步：$time';
  }

  @override
  String get officialPrefsSavedCopySuffix => ' · 旧记录';

  @override
  String get officialPrefsPrivacySection => '隐私范围';

  @override
  String get officialPrefsEmptySummary => '暂无可显示的偏好信息';

  @override
  String get officialPrefsWatermarkSection => '图片与视频水印';

  @override
  String get officialPrefsWatermarkBottomCenter => '底部居中';

  @override
  String get officialPrefsWatermarkCenter => '画面中心';

  @override
  String officialPrefsAvailableChoices(String choices) {
    return '可选范围：$choices';
  }

  @override
  String get officialPrefsReadOnlyAccount => '此项需在微博网页端修改';

  @override
  String get officialOptionMyFollowers => '我的粉丝';

  @override
  String get officialOptionAllFollowers => '所有粉丝';

  @override
  String get officialOptionFollowed7Days => '关注 7 天以上';

  @override
  String get officialOptionFollowed100Days => '关注 100 天以上';

  @override
  String get officialOptionCoreFans => '铁粉';

  @override
  String get officialOptionAllTime => '全部';

  @override
  String get officialOptionLast3Years => '最近三年';

  @override
  String get officialOptionLast1Year => '最近一年';

  @override
  String get officialOptionLastHalfYear => '最近半年';

  @override
  String get officialOptionCustomTime => '自定义时间';

  @override
  String officialOptionCustomYear(String year) {
    return '自定义时间 · $year';
  }

  @override
  String get officialProfileTitle => '编辑个人资料';

  @override
  String get officialProfileWebTitle => '官网资料编辑';

  @override
  String get officialProfileSaved => '资料已保存';

  @override
  String get officialProfileSaveUnconfirmed => '暂未确认是否保存成功，请先刷新查看，避免重复提交';

  @override
  String get officialProfileSaveFailed => '保存失败，请检查内容后重试';

  @override
  String get officialProfileOpenFailed => '暂时无法打开页面，请重试';

  @override
  String get officialProfileNotSet => '未设置';

  @override
  String get officialProfileGenderMale => '男';

  @override
  String get officialProfileGenderFemale => '女';

  @override
  String get officialProfileBirthdayZodiacOnly => '仅显示星座';

  @override
  String get officialProfileBirthdayShow => '显示完整生日';

  @override
  String get officialProfileRelSingle => '单身';

  @override
  String get officialProfileRelLooking => '求交往';

  @override
  String get officialProfileRelCrush => '暗恋中';

  @override
  String get officialProfileRelComplicated => '暧昧中';

  @override
  String get officialProfileRelDating => '恋爱中';

  @override
  String get officialProfileRelEngaged => '订婚';

  @override
  String get officialProfileRelMarried => '已婚';

  @override
  String get officialProfileRelSeparated => '分居';

  @override
  String get officialProfileRelDivorced => '离异';

  @override
  String get officialProfileRelWidowed => '丧偶';

  @override
  String get officialProfileLoadFailed => '无法加载个人资料，请刷新重试';

  @override
  String get officialProfileStaleBanner => '当前显示缓存资料，刷新后可编辑';

  @override
  String get officialProfileNickname => '昵称';

  @override
  String get officialProfileBio => '简介';

  @override
  String get officialProfileGender => '性别';

  @override
  String get officialProfileBirthday => '生日';

  @override
  String get officialProfileBirthdayVisibility => '生日展示';

  @override
  String get officialProfileLocation => '所在地';

  @override
  String get officialProfileHometown => '家乡';

  @override
  String get officialProfileRelationship => '感情状况';

  @override
  String get officialProfileMoreFields => '更多资料';

  @override
  String get officialProfileMoreFieldsSubtitle => '学校、职业与认证信息需前往微博网页编辑';

  @override
  String get officialProfileAccountChangedTitle => '账号已切换';

  @override
  String get officialProfileAccountChangedBody => '请返回并重新打开资料编辑页。';

  @override
  String get officialProfileProvince => '省份或地区';

  @override
  String get officialProfileCity => '城市或地区';

  @override
  String get keepAliveNotificationTitle => '微博消息提醒';

  @override
  String get keepAliveNotificationSubtitle => '正在后台按需检查新消息';

  @override
  String get noFollowingYet => '暂未关注任何人';

  @override
  String get noFollowersYet => '暂无粉丝';

  @override
  String get unableToLoadBookmarks => '无法加载收藏列表，请重试';

  @override
  String get unableToReadBookmarks => '收藏内容读取失败，请重试';

  @override
  String get unableToLoadLikedPosts => '无法加载点赞列表，请重试';

  @override
  String get unableToReadLikedPosts => '点赞内容读取失败，请重试';

  @override
  String get weiboLiveFallbackTitle => '微博直播';

  @override
  String weiboLiveAuthorTitle(String author) {
    return '$author 的微博直播';
  }

  @override
  String get weiboVideoFallbackTitle => '微博视频';

  @override
  String get profileSectionPosts => '微博';

  @override
  String get profileSectionFeatured => '精选';

  @override
  String get profileSectionVideos => '视频';

  @override
  String get profileSectionAlbum => '相册';

  @override
  String get profileSectionSuperTopics => '超话';

  @override
  String get profileSectionArticles => '文章';

  @override
  String get emojiCategoryDefault => '默认';

  @override
  String get emojiCategoryPopular => '热门';

  @override
  String get emojiCategoryMood => '心情';

  @override
  String get emojiCategoryAnime => '动漫';

  @override
  String get emojiCategoryOthers => '其他';

  @override
  String get emojiCategoryThemes => '主题';

  @override
  String get emojiCategoryMore => '更多';

  @override
  String get emojiSearchHint => '搜索表情';

  @override
  String get emojiSearchEmpty => '未找到匹配的表情';

  @override
  String get feedGapLoadFailedTapRetry => '补齐失败，轻点重试';

  @override
  String get detailFoldedLoadFailedRetry => '加载失败，轻点重试';

  @override
  String get returnToReadingUpdated => '原位置内容已更新';

  @override
  String pollMoreOptionsCount(int count) {
    return '共 $count 个选项';
  }

  @override
  String get detailJumpToTargetComment => '查看目标评论';

  @override
  String get chatJumpToLatest => '回到最新';

  @override
  String chatNewMessagesCount(int count) {
    return '$count 条新消息';
  }

  @override
  String get chatLocateInContext => '定位到对话';

  @override
  String get chatAttachmentClearsReply => '附件已单独发送，引用回复将保留给下一条文字';

  @override
  String get chatQuotedMessageNotFound => '未找到对应的原消息';

  @override
  String searchLookupByUidTitle(String uid) {
    return '打开 UID 为 $uid 的用户主页';
  }

  @override
  String get searchClearActiveFilters => '重置筛选';

  @override
  String get viewEditHistory => '查看编辑记录';

  @override
  String get editHistoryAddedMedia => '新增';

  @override
  String get editHistoryRemovedMedia => '已移除';

  @override
  String get postAuthorBadge => '作者';

  @override
  String get settingsMuteLiveStream => '直播默认静音播放';

  @override
  String get liveMenuDefaultMuteEnabled => '直播默认静音：已开启';

  @override
  String get liveMenuDefaultMuteDisabled => '直播默认静音：已关闭';

  @override
  String get liveDefaultMuteEnabledToast => '已开启直播默认静音播放';

  @override
  String get liveDefaultMuteDisabledToast => '已关闭直播默认静音（默认打开声音）';

  @override
  String get chatStartNew => '发起聊天';

  @override
  String get chatStartConversation => '开始聊天';

  @override
  String get chatPinConversation => '置顶聊天';

  @override
  String get chatUnpinConversation => '取消置顶';

  @override
  String get chatMuteConversation => '消息免打扰';

  @override
  String get chatUnmuteConversation => '取消免打扰';

  @override
  String get chatMarkConversationRead => '标为已读';

  @override
  String get chatDeleteConversation => '删除聊天';

  @override
  String get chatDeleteConversationConfirm => '将从聊天列表中移除该会话并清空历史消息，是否继续？';

  @override
  String get chatRemoveFromListConfirm => '将从当前设备聊天列表中隐藏该群聊（不会退出群聊），是否继续？';

  @override
  String get chatGroupDescription => '群简介';

  @override
  String get chatGroupEditDescription => '编辑群简介';

  @override
  String get chatGroupDescriptionEmpty => '未设置群简介';

  @override
  String get chatGroupTransferOwner => '转让群主';

  @override
  String chatGroupTransferOwnerConfirm(String name) {
    return '确定将群主转让给 $name 吗？转让后你将失去群主身份';
  }

  @override
  String get chatSelectText => '选择文本';

  @override
  String get chatMentionMember => '选择提醒的人';

  @override
  String get chatMentionAll => '全体成员';

  @override
  String get chatTakePhoto => '拍照';

  @override
  String get chatForwardImage => '转发图片';

  @override
  String get notificationHideDetails => '通知隐藏消息详情';

  @override
  String get notificationHideDetailsSubtitle => '锁屏与横幅仅显示未读数量，不展示发送者与正文预览';

  @override
  String get mediaSaveAllOriginals => '保存全部原图';

  @override
  String mediaSaveAllOriginalsCount(int count) {
    return '保存全部原图（$count）';
  }

  @override
  String mediaSaveUnsavedOnlyCount(int count) {
    return '仅保存未保存的图片（$count）';
  }

  @override
  String mediaResaveAllCount(int count) {
    return '重新保存全部（$count）';
  }

  @override
  String mediaBatchAlreadySavedMessage(int count) {
    return '这 $count 张原图均已保存到相册，要重新保存吗？';
  }

  @override
  String mediaBatchSavingProgress(int current, int total) {
    return '正在保存原图（$current/$total）';
  }

  @override
  String mediaBatchSavedAll(int count) {
    return '已保存全部 $count 张原图';
  }

  @override
  String mediaBatchSavedPartial(int saved, int total, int failed) {
    return '已保存 $saved/$total 张，$failed 张保存失败';
  }

  @override
  String get videoQuality => '清晰度';

  @override
  String get videoQualityAuto => '自动';

  @override
  String videoQualitySwitched(String quality) {
    return '已切换清晰度：$quality';
  }

  @override
  String get videoQualityUnavailable => '当前视频暂无更多清晰度可选';

  @override
  String get videoQualityFailedFallback => '所选清晰度暂不可用，已切回自动';

  @override
  String get videoSubtitles => '字幕';

  @override
  String get videoSubtitlesOff => '关闭字幕';

  @override
  String get videoSubtitlesOriginal => '原文字幕';

  @override
  String get videoSubtitlesTranslated => '字幕翻译（译中）';

  @override
  String videoSubtitlesTranslatedLang(String language) {
    return '字幕翻译（$language译中）';
  }

  @override
  String get videoSubtitlesEnabledToast => '已开启字幕';

  @override
  String get videoSubtitlesDisabledToast => '已关闭字幕';

  @override
  String get videoSubtitlesLoadFailed => '字幕加载失败，请重试';

  @override
  String get pollVoteAction => '投票';

  @override
  String get pollVoteSubmitted => '投票成功';

  @override
  String get pollVoteCancel => '撤回投票';

  @override
  String get pollVoteCancelConfirm => '确定要撤回本次投票吗？';

  @override
  String get pollVoteCancelled => '已撤回投票';

  @override
  String pollSelectAtLeast(int count) {
    return '请至少选择 $count 项';
  }

  @override
  String pollSelectAtMost(int count) {
    return '最多只能选择 $count 项';
  }

  @override
  String get pollVotedSelectionBadge => '已选';

  @override
  String get webPageOriginalColors => '切换为网页原色';

  @override
  String get webPageDarkAdaptation => '开启网页暗黑适配';

  @override
  String get chatSendFailedTapToRetry => '发送失败，点感叹号重试或删除';

  @override
  String get chatRetrySend => '重新发送';

  @override
  String get chatDeleteFailedMessage => '删除未发出消息';

  @override
  String get systemShareTitle => '分享到 flutterweibo';

  @override
  String get systemShareToNewPost => '发新微博';

  @override
  String get systemShareToChat => '发送私信';

  @override
  String get systemShareOpenWeiboLink => '打开微博链接';

  @override
  String get iosUpdateInstallSideStore => '通过 SideStore 安装';

  @override
  String get iosUpdateInstallAltStore => '通过 AltStore 安装';

  @override
  String get iosUpdateDownloadIpa => '浏览器下载 IPA';

  @override
  String get iosUpdateCopyIpaLink => '复制 IPA 下载链接';

  @override
  String get iosUpdateLinkCopied => '已复制 IPA 下载链接';

  @override
  String get tabletSelectChatPrompt => '选择左侧会话开始聊天';

  @override
  String get tabletCloseDetailPane => '关闭详情栏';

  @override
  String get detailWriteCommentPlaceholder => '写评论…';
}
