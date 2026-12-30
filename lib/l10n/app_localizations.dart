// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh')
  ];

  /// No description provided for @appUpdateCheck.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get appUpdateCheck;

  /// No description provided for @appUpdateAvailable.
  ///
  /// In en, this message translates to:
  /// **'New version available: v{version}'**
  String appUpdateAvailable(String version);

  /// No description provided for @appUpdateCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current version'**
  String get appUpdateCurrent;

  /// No description provided for @appUpdateLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest version'**
  String get appUpdateLatest;

  /// No description provided for @appUpdateChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking for updates...'**
  String get appUpdateChecking;

  /// No description provided for @appUpdateUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You are up to date.'**
  String get appUpdateUpToDate;

  /// No description provided for @appUpdateDownload.
  ///
  /// In en, this message translates to:
  /// **'Download and install'**
  String get appUpdateDownload;

  /// No description provided for @appUpdateCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel download'**
  String get appUpdateCancel;

  /// No description provided for @appUpdatePermission.
  ///
  /// In en, this message translates to:
  /// **'Allow installation from this app'**
  String get appUpdatePermission;

  /// No description provided for @appUpdateInstall.
  ///
  /// In en, this message translates to:
  /// **'Install now'**
  String get appUpdateInstall;

  /// No description provided for @appUpdateInstalling.
  ///
  /// In en, this message translates to:
  /// **'Opening installer...'**
  String get appUpdateInstalling;

  /// No description provided for @appUpdateLaunched.
  ///
  /// In en, this message translates to:
  /// **'System installer opened'**
  String get appUpdateLaunched;

  /// No description provided for @appUpdateMirror.
  ///
  /// In en, this message translates to:
  /// **'HTTPS download mirror (optional)'**
  String get appUpdateMirror;

  /// No description provided for @appUpdateApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get appUpdateApply;

  /// No description provided for @appUpdateMirrorInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter an HTTPS address without spaces or sign-in details.'**
  String get appUpdateMirrorInvalid;

  /// No description provided for @appUpdateMirrorFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the mirror. Try again.'**
  String get appUpdateMirrorFailed;

  /// No description provided for @appUpdateMirrorSaved.
  ///
  /// In en, this message translates to:
  /// **'Download settings saved'**
  String get appUpdateMirrorSaved;

  /// No description provided for @appUpdateMissingHash.
  ///
  /// In en, this message translates to:
  /// **'No SHA-256 checksum is available. Clear the mirror to download from GitHub.'**
  String get appUpdateMissingHash;

  /// No description provided for @appUpdateMismatch.
  ///
  /// In en, this message translates to:
  /// **'APK verification failed. Download it again.'**
  String get appUpdateMismatch;

  /// No description provided for @appUpdateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check for updates. Try again.'**
  String get appUpdateCheckFailed;

  /// No description provided for @appUpdateDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed. Try again.'**
  String get appUpdateDownloadFailed;

  /// No description provided for @appUpdateInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the installer. Try again.'**
  String get appUpdateInstallFailed;

  /// No description provided for @appUpdateBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open GitHub Releases in browser'**
  String get appUpdateBrowser;

  /// No description provided for @appUpdateBrowserFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the browser.'**
  String get appUpdateBrowserFailed;

  /// No description provided for @chatRecallConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Recall message?'**
  String get chatRecallConfirmTitle;

  /// No description provided for @chatRecallConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Others may have already seen this message. Future recalls will be immediate.'**
  String get chatRecallConfirmMessage;

  /// No description provided for @offlineClearCacheMessage.
  ///
  /// In en, this message translates to:
  /// **'Cached data will be cleared. Offline saves will be kept.'**
  String get offlineClearCacheMessage;

  /// No description provided for @offlineCacheCleared.
  ///
  /// In en, this message translates to:
  /// **'Cache cleared'**
  String get offlineCacheCleared;

  /// No description provided for @settingsLocalSearchCleared.
  ///
  /// In en, this message translates to:
  /// **'Search history cleared'**
  String get settingsLocalSearchCleared;

  /// No description provided for @draftDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'This draft and its photos will be permanently deleted.'**
  String get draftDeleteMessage;

  /// No description provided for @draftDeleted.
  ///
  /// In en, this message translates to:
  /// **'Draft deleted'**
  String get draftDeleted;

  /// No description provided for @draftsCleared.
  ///
  /// In en, this message translates to:
  /// **'Drafts cleared'**
  String get draftsCleared;

  /// No description provided for @backupDeleted.
  ///
  /// In en, this message translates to:
  /// **'Backup deleted'**
  String get backupDeleted;

  /// No description provided for @userUnblocked.
  ///
  /// In en, this message translates to:
  /// **'Account unblocked'**
  String get userUnblocked;

  /// No description provided for @userBlocked.
  ///
  /// In en, this message translates to:
  /// **'Account blocked'**
  String get userBlocked;

  /// No description provided for @retryVerifyLogin.
  ///
  /// In en, this message translates to:
  /// **'Retry verification'**
  String get retryVerifyLogin;

  /// No description provided for @signInOnWeb.
  ///
  /// In en, this message translates to:
  /// **'Sign in on the web'**
  String get signInOnWeb;

  /// No description provided for @notificationsMarkAllRead.
  ///
  /// In en, this message translates to:
  /// **'Mark all as read'**
  String get notificationsMarkAllRead;

  /// No description provided for @notificationsMarkedRead.
  ///
  /// In en, this message translates to:
  /// **'All marked as read'**
  String get notificationsMarkedRead;

  /// No description provided for @notificationsMarkReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t mark all as read. Try again.'**
  String get notificationsMarkReadFailed;

  /// No description provided for @profileAllPosts.
  ///
  /// In en, this message translates to:
  /// **'All posts'**
  String get profileAllPosts;

  /// No description provided for @profileOriginalPosts.
  ///
  /// In en, this message translates to:
  /// **'Original posts'**
  String get profileOriginalPosts;

  /// No description provided for @profileLikedPosts.
  ///
  /// In en, this message translates to:
  /// **'Liked posts'**
  String get profileLikedPosts;

  /// No description provided for @profileSearchReposts.
  ///
  /// In en, this message translates to:
  /// **'Reposts'**
  String get profileSearchReposts;

  /// No description provided for @profileSearchTextOnly.
  ///
  /// In en, this message translates to:
  /// **'Text only'**
  String get profileSearchTextOnly;

  /// No description provided for @profileSearchImages.
  ///
  /// In en, this message translates to:
  /// **'With images'**
  String get profileSearchImages;

  /// No description provided for @profileSearchVideos.
  ///
  /// In en, this message translates to:
  /// **'With video'**
  String get profileSearchVideos;

  /// No description provided for @profileSearchMusic.
  ///
  /// In en, this message translates to:
  /// **'With music'**
  String get profileSearchMusic;

  /// No description provided for @profileAdvancedSearch.
  ///
  /// In en, this message translates to:
  /// **'Advanced search'**
  String get profileAdvancedSearch;

  /// No description provided for @profileSearchStart.
  ///
  /// In en, this message translates to:
  /// **'Start date'**
  String get profileSearchStart;

  /// No description provided for @profileSearchEnd.
  ///
  /// In en, this message translates to:
  /// **'End date'**
  String get profileSearchEnd;

  /// No description provided for @profileSearchReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get profileSearchReset;

  /// No description provided for @postPinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get postPinned;

  /// No description provided for @postRecommendedTip.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get postRecommendedTip;

  /// No description provided for @postUnfollowedRecommendedTip.
  ///
  /// In en, this message translates to:
  /// **'Suggested (not following)'**
  String get postUnfollowedRecommendedTip;

  /// No description provided for @postVisibilityOnlyMe.
  ///
  /// In en, this message translates to:
  /// **'Only me'**
  String get postVisibilityOnlyMe;

  /// No description provided for @postVisibilityFriendsOnly.
  ///
  /// In en, this message translates to:
  /// **'Friends circle only'**
  String get postVisibilityFriendsOnly;

  /// No description provided for @postVisibilityFollowersOnly.
  ///
  /// In en, this message translates to:
  /// **'Followers only'**
  String get postVisibilityFollowersOnly;

  /// No description provided for @postVisibilityPaidMembersOnly.
  ///
  /// In en, this message translates to:
  /// **'Paid members only'**
  String get postVisibilityPaidMembersOnly;

  /// No description provided for @mediaDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get mediaDownload;

  /// No description provided for @mediaSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving'**
  String get mediaSaving;

  /// No description provided for @detailSaveVideo.
  ///
  /// In en, this message translates to:
  /// **'Save video'**
  String get detailSaveVideo;

  /// No description provided for @detailSaveAllVideos.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Save video} other{Save all videos ({count})}}'**
  String detailSaveAllVideos(int count);

  /// No description provided for @detailSaveAllMedia.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Save media} other{Save all media ({count})}}'**
  String detailSaveAllMedia(int count);

  /// No description provided for @detailAllMediaSaved.
  ///
  /// In en, this message translates to:
  /// **'All media already saved'**
  String get detailAllMediaSaved;

  /// No description provided for @detailAllMediaSavedMessage.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This item was already saved. Save it again?} =2{Both items were already saved. Save them again?} other{All {count} items were already saved. Save them again?}}'**
  String detailAllMediaSavedMessage(int count);

  /// No description provided for @detailSomeMediaSaved.
  ///
  /// In en, this message translates to:
  /// **'Some media already saved'**
  String get detailSomeMediaSaved;

  /// No description provided for @detailSaveUnsavedMedia.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Save unsaved media (1)} other{Save unsaved media ({count})}}'**
  String detailSaveUnsavedMedia(int count);

  /// No description provided for @detailMediaSavePartial.
  ///
  /// In en, this message translates to:
  /// **'Saved {saved}, {failed} failed'**
  String detailMediaSavePartial(int saved, int failed);

  /// No description provided for @detailSaveOriginalImage.
  ///
  /// In en, this message translates to:
  /// **'Save original image'**
  String get detailSaveOriginalImage;

  /// No description provided for @detailSaveAllOriginalImages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Save original image} other{Save all original images ({count})}}'**
  String detailSaveAllOriginalImages(int count);

  /// No description provided for @mediaAlreadySaved.
  ///
  /// In en, this message translates to:
  /// **'Image already saved'**
  String get mediaAlreadySaved;

  /// No description provided for @mediaAlreadySavedMessage.
  ///
  /// In en, this message translates to:
  /// **'You already saved this image to Photos. Save another copy?'**
  String get mediaAlreadySavedMessage;

  /// No description provided for @mediaSaveAgain.
  ///
  /// In en, this message translates to:
  /// **'Save again'**
  String get mediaSaveAgain;

  /// No description provided for @detailAllImagesSaved.
  ///
  /// In en, this message translates to:
  /// **'All images already saved'**
  String get detailAllImagesSaved;

  /// No description provided for @detailAllImagesSavedMessage.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This image is already in Photos. Save it again?} =2{Both images are already in Photos. Save them again?} other{All {count} images are already in Photos. Save them again?}}'**
  String detailAllImagesSavedMessage(int count);

  /// No description provided for @detailSomeImagesSaved.
  ///
  /// In en, this message translates to:
  /// **'Some images already saved'**
  String get detailSomeImagesSaved;

  /// No description provided for @detailSaveUnsavedImages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Save unsaved image (1)} other{Save unsaved images ({count})}}'**
  String detailSaveUnsavedImages(int count);

  /// No description provided for @detailSaveAllAgain.
  ///
  /// In en, this message translates to:
  /// **'Save all again ({count})'**
  String detailSaveAllAgain(int count);

  /// No description provided for @detailImagesSavePartial.
  ///
  /// In en, this message translates to:
  /// **'Saved {saved}, {failed} failed'**
  String detailImagesSavePartial(int saved, int failed);

  /// No description provided for @mediaSavedToPhotos.
  ///
  /// In en, this message translates to:
  /// **'Saved to photos'**
  String get mediaSavedToPhotos;

  /// No description provided for @mediaSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed. Try again.'**
  String get mediaSaveFailed;

  /// No description provided for @searchFollowingPosts.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get searchFollowingPosts;

  /// No description provided for @searchProfilePosts.
  ///
  /// In en, this message translates to:
  /// **'Search this profile'**
  String get searchProfilePosts;

  /// No description provided for @detailFromNotification.
  ///
  /// In en, this message translates to:
  /// **'From notification'**
  String get detailFromNotification;

  /// No description provided for @composerPhotoTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Each photo must be 25 MB or smaller.'**
  String get composerPhotoTooLarge;

  /// No description provided for @composerOriginalPhoto.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get composerOriginalPhoto;

  /// No description provided for @composerOriginalPhotoWithSize.
  ///
  /// In en, this message translates to:
  /// **'Original ({size})'**
  String composerOriginalPhotoWithSize(String size);

  /// No description provided for @composerUnsupportedPhoto.
  ///
  /// In en, this message translates to:
  /// **'Choose a JPG, PNG, GIF, WebP, or BMP photo.'**
  String get composerUnsupportedPhoto;

  /// No description provided for @composerPhotoUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Photo upload failed. Check your connection and retry.'**
  String get composerPhotoUploadFailed;

  /// No description provided for @composerPhotoPickFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read photos. Choose them again.'**
  String get composerPhotoPickFailed;

  /// No description provided for @composerPhotoMembersOnly.
  ///
  /// In en, this message translates to:
  /// **'Only Weibo members can attach photos. You can still send text.'**
  String get composerPhotoMembersOnly;

  /// No description provided for @composerPhotoAccessUnknown.
  ///
  /// In en, this message translates to:
  /// **'Can\'t verify photo access. Retry or send text.'**
  String get composerPhotoAccessUnknown;

  /// No description provided for @composerRemovePhoto.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get composerRemovePhoto;

  /// No description provided for @composerMention.
  ///
  /// In en, this message translates to:
  /// **'@'**
  String get composerMention;

  /// No description provided for @composerTopic.
  ///
  /// In en, this message translates to:
  /// **'Topic'**
  String get composerTopic;

  /// No description provided for @composerMentionSearch.
  ///
  /// In en, this message translates to:
  /// **'Search people'**
  String get composerMentionSearch;

  /// No description provided for @composerTopicSearch.
  ///
  /// In en, this message translates to:
  /// **'Search topics'**
  String get composerTopicSearch;

  /// No description provided for @composerInsertTyped.
  ///
  /// In en, this message translates to:
  /// **'Insert {token}'**
  String composerInsertTyped(String token);

  /// No description provided for @composerAddPhotos.
  ///
  /// In en, this message translates to:
  /// **'Add photos'**
  String get composerAddPhotos;

  /// No description provided for @composerVisibility.
  ///
  /// In en, this message translates to:
  /// **'Audience'**
  String get composerVisibility;

  /// No description provided for @composerVisibilityFollowers.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get composerVisibilityFollowers;

  /// No description provided for @postVisibilityUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This post\'s audience can\'t be changed right now'**
  String get postVisibilityUnavailable;

  /// No description provided for @postVisibilityChanged.
  ///
  /// In en, this message translates to:
  /// **'This post has changed. Choose again'**
  String get postVisibilityChanged;

  /// No description provided for @postVisibilityUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Result unconfirmed. Refresh to check first'**
  String get postVisibilityUnconfirmed;

  /// No description provided for @postVisibilityConfirm.
  ///
  /// In en, this message translates to:
  /// **'Change to {audience}?'**
  String postVisibilityConfirm(String audience);

  /// No description provided for @postVisibilityPublicWarning.
  ///
  /// In en, this message translates to:
  /// **'This post and its comments, likes, and other interactions will become public.'**
  String get postVisibilityPublicWarning;

  /// No description provided for @postVisibilityApply.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get postVisibilityApply;

  /// No description provided for @postVisibilitySaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get postVisibilitySaved;

  /// No description provided for @composerVisibilityPublic.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get composerVisibilityPublic;

  /// No description provided for @composerVisibilityFriends.
  ///
  /// In en, this message translates to:
  /// **'Friends circle'**
  String get composerVisibilityFriends;

  /// No description provided for @composerVisibilityPrivate.
  ///
  /// In en, this message translates to:
  /// **'Only me'**
  String get composerVisibilityPrivate;

  /// No description provided for @readingTextSize.
  ///
  /// In en, this message translates to:
  /// **'Reading text size'**
  String get readingTextSize;

  /// No description provided for @readingTextPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get readingTextPreview;

  /// No description provided for @readingTextSample.
  ///
  /// In en, this message translates to:
  /// **'A quiet morning to read something worth keeping. [微笑]'**
  String get readingTextSample;

  /// No description provided for @readingTextSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get readingTextSmall;

  /// No description provided for @readingTextStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get readingTextStandard;

  /// No description provided for @readingTextLarge.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get readingTextLarge;

  /// No description provided for @readingTextExtraLarge.
  ///
  /// In en, this message translates to:
  /// **'Extra large'**
  String get readingTextExtraLarge;

  /// No description provided for @readingTextSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the reading text size'**
  String get readingTextSaveFailed;

  /// No description provided for @filterSelectedText.
  ///
  /// In en, this message translates to:
  /// **'Filter selected text'**
  String get filterSelectedText;

  /// No description provided for @keywordFilterAdded.
  ///
  /// In en, this message translates to:
  /// **'Keyword filter added'**
  String get keywordFilterAdded;

  /// No description provided for @keywordFilterFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save keyword filters'**
  String get keywordFilterFailed;

  /// No description provided for @removeKeywordFilter.
  ///
  /// In en, this message translates to:
  /// **'Remove keyword'**
  String get removeKeywordFilter;

  /// No description provided for @blockOnWeibo.
  ///
  /// In en, this message translates to:
  /// **'Block on Weibo'**
  String get blockOnWeibo;

  /// No description provided for @blockOnWeiboConfirm.
  ///
  /// In en, this message translates to:
  /// **'Blocking syncs to Weibo and unfollows this account if you follow it.'**
  String get blockOnWeiboConfirm;

  /// No description provided for @weiboBlockUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to block on Weibo. Try again later.'**
  String get weiboBlockUnavailable;

  /// No description provided for @cannotBlockYourOwnAccount.
  ///
  /// In en, this message translates to:
  /// **'You can\'t block your own Weibo account'**
  String get cannotBlockYourOwnAccount;

  /// No description provided for @weiboBlockNeedsMatchingDesktopLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Weibo on the web with your current account.'**
  String get weiboBlockNeedsMatchingDesktopLogin;

  /// No description provided for @timelineImageLayoutSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the image layout setting.'**
  String get timelineImageLayoutSaveFailed;

  /// No description provided for @timelineImagePreferenceFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the image quality setting.'**
  String get timelineImagePreferenceFailed;

  /// No description provided for @unableToLoadPleaseTryAgainLater.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load. Try again.'**
  String get unableToLoadPleaseTryAgainLater;

  /// No description provided for @messageRequests.
  ///
  /// In en, this message translates to:
  /// **'Message requests'**
  String get messageRequests;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @pressBackAgainToExit.
  ///
  /// In en, this message translates to:
  /// **'Press back again to exit'**
  String get pressBackAgainToExit;

  /// No description provided for @noConversationsOnThisPage.
  ///
  /// In en, this message translates to:
  /// **'No conversations on this page'**
  String get noConversationsOnThisPage;

  /// No description provided for @subscriptions.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions'**
  String get subscriptions;

  /// No description provided for @subscriptionsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No followed accounts'**
  String get subscriptionsEmpty;

  /// No description provided for @subscriptionAdd.
  ///
  /// In en, this message translates to:
  /// **'Subscribe'**
  String get subscriptionAdd;

  /// No description provided for @subscriptionRemove.
  ///
  /// In en, this message translates to:
  /// **'Unsubscribe'**
  String get subscriptionRemove;

  /// No description provided for @chatSearchContactsAndGroups.
  ///
  /// In en, this message translates to:
  /// **'Search contacts and groups'**
  String get chatSearchContactsAndGroups;

  /// No description provided for @chatDraftSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Draft not saved. Try again.'**
  String get chatDraftSaveFailed;

  /// No description provided for @chatDraftCleanupFailed.
  ///
  /// In en, this message translates to:
  /// **'Sent. Draft could not be cleared.'**
  String get chatDraftCleanupFailed;

  /// No description provided for @chatAttachment.
  ///
  /// In en, this message translates to:
  /// **'Attachment'**
  String get chatAttachment;

  /// No description provided for @chatPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get chatPlay;

  /// No description provided for @chatPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get chatPause;

  /// No description provided for @chatPlaybackUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to play'**
  String get chatPlaybackUnavailable;

  /// No description provided for @chatRemoveFile.
  ///
  /// In en, this message translates to:
  /// **'Remove file'**
  String get chatRemoveFile;

  /// No description provided for @chatCreateGroup.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get chatCreateGroup;

  /// No description provided for @chatInviteMembers.
  ///
  /// In en, this message translates to:
  /// **'Invite members'**
  String get chatInviteMembers;

  /// No description provided for @chatInvitePending.
  ///
  /// In en, this message translates to:
  /// **'Invitation awaiting approval'**
  String get chatInvitePending;

  /// No description provided for @chatOnlineResults.
  ///
  /// In en, this message translates to:
  /// **'Online results'**
  String get chatOnlineResults;

  /// No description provided for @chatSearchOnlineFailed.
  ///
  /// In en, this message translates to:
  /// **'Search failed. Try again.'**
  String get chatSearchOnlineFailed;

  /// No description provided for @chatGroupInfo.
  ///
  /// In en, this message translates to:
  /// **'Group info'**
  String get chatGroupInfo;

  /// No description provided for @chatGroupMembers.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get chatGroupMembers;

  /// No description provided for @chatGroupRename.
  ///
  /// In en, this message translates to:
  /// **'Rename group'**
  String get chatGroupRename;

  /// No description provided for @chatGroupLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave group'**
  String get chatGroupLeave;

  /// No description provided for @chatGroupLeaveConfirm.
  ///
  /// In en, this message translates to:
  /// **'You will stop receiving messages from this group.'**
  String get chatGroupLeaveConfirm;

  /// No description provided for @chatGroupRemoveMember.
  ///
  /// In en, this message translates to:
  /// **'Remove member'**
  String get chatGroupRemoveMember;

  /// No description provided for @chatGroupMakeAdmin.
  ///
  /// In en, this message translates to:
  /// **'Make admin'**
  String get chatGroupMakeAdmin;

  /// No description provided for @chatGroupRemoveAdmin.
  ///
  /// In en, this message translates to:
  /// **'Remove admin role'**
  String get chatGroupRemoveAdmin;

  /// No description provided for @chatGroupOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get chatGroupOwner;

  /// No description provided for @chatGroupAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get chatGroupAdmin;

  /// No description provided for @chatGroupName.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get chatGroupName;

  /// No description provided for @chatGroupNameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Up to 15 Chinese characters or 30 letters'**
  String get chatGroupNameInvalid;

  /// No description provided for @chatSearchContacts.
  ///
  /// In en, this message translates to:
  /// **'Search contacts'**
  String get chatSearchContacts;

  /// No description provided for @chatClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get chatClearSearch;

  /// No description provided for @chatSearchNoLoadedMatches.
  ///
  /// In en, this message translates to:
  /// **'No matches in loaded conversations'**
  String get chatSearchNoLoadedMatches;

  /// No description provided for @chatSearchNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching conversations'**
  String get chatSearchNoMatches;

  /// No description provided for @chatThreadSearch.
  ///
  /// In en, this message translates to:
  /// **'Search chat history'**
  String get chatThreadSearch;

  /// No description provided for @chatThreadSearchNoLoadedMatches.
  ///
  /// In en, this message translates to:
  /// **'No matches in loaded messages'**
  String get chatThreadSearchNoLoadedMatches;

  /// No description provided for @chatThreadSearchNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching messages'**
  String get chatThreadSearchNoMatches;

  /// No description provided for @noConversationsYet.
  ///
  /// In en, this message translates to:
  /// **'No conversations yet'**
  String get noConversationsYet;

  /// No description provided for @loadMoreConversations.
  ///
  /// In en, this message translates to:
  /// **'Load more conversations'**
  String get loadMoreConversations;

  /// No description provided for @deliveryCouldNotBeConfirmedRefreshThe.
  ///
  /// In en, this message translates to:
  /// **'Delivery unconfirmed. Refresh the chat before retrying.'**
  String get deliveryCouldNotBeConfirmedRefreshThe;

  /// No description provided for @unableToOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Unable to open link'**
  String get unableToOpenLink;

  /// No description provided for @webLink.
  ///
  /// In en, this message translates to:
  /// **'Web link'**
  String get webLink;

  /// No description provided for @thisMessageTypeIsNotSupportedYet.
  ///
  /// In en, this message translates to:
  /// **'This message type is not supported yet'**
  String get thisMessageTypeIsNotSupportedYet;

  /// No description provided for @refreshMessages.
  ///
  /// In en, this message translates to:
  /// **'Refresh messages'**
  String get refreshMessages;

  /// No description provided for @chatHistoryRefreshWarning.
  ///
  /// In en, this message translates to:
  /// **'Refreshing may trigger an automatic reply from support.'**
  String get chatHistoryRefreshWarning;

  /// No description provided for @chatCachedHistory.
  ///
  /// In en, this message translates to:
  /// **'Saved messages'**
  String get chatCachedHistory;

  /// No description provided for @chatNoCachedHistory.
  ///
  /// In en, this message translates to:
  /// **'No saved messages'**
  String get chatNoCachedHistory;

  /// No description provided for @retry2.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry2;

  /// No description provided for @noMessagesYet.
  ///
  /// In en, this message translates to:
  /// **'No messages yet'**
  String get noMessagesYet;

  /// No description provided for @loadEarlierMessages.
  ///
  /// In en, this message translates to:
  /// **'Load earlier messages'**
  String get loadEarlierMessages;

  /// No description provided for @message.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get message;

  /// No description provided for @sendMessage.
  ///
  /// In en, this message translates to:
  /// **'Send message'**
  String get sendMessage;

  /// No description provided for @unableToLoadNotificationsTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Unable to load notifications. Try again.'**
  String get unableToLoadNotificationsTryAgain;

  /// No description provided for @reply0.
  ///
  /// In en, this message translates to:
  /// **'Reply: {value0}'**
  String reply0(String value0);

  /// No description provided for @originalPostUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Original post unavailable'**
  String get originalPostUnavailable;

  /// No description provided for @logInOrVerifyAccount.
  ///
  /// In en, this message translates to:
  /// **'Sign in or verify account'**
  String get logInOrVerifyAccount;

  /// No description provided for @noNotificationsYet.
  ///
  /// In en, this message translates to:
  /// **'No notifications yet'**
  String get noNotificationsYet;

  /// No description provided for @loadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get loadMore;

  /// No description provided for @noMoreNotifications.
  ///
  /// In en, this message translates to:
  /// **'No more notifications'**
  String get noMoreNotifications;

  /// No description provided for @mentions.
  ///
  /// In en, this message translates to:
  /// **'Mentions'**
  String get mentions;

  /// No description provided for @unableToVerifyWhichAccountTheseNotifications.
  ///
  /// In en, this message translates to:
  /// **'Unable to verify which account these notifications belong to.'**
  String get unableToVerifyWhichAccountTheseNotifications;

  /// No description provided for @unableToLoadConversations.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load chats. Try again.'**
  String get unableToLoadConversations;

  /// No description provided for @groupChat.
  ///
  /// In en, this message translates to:
  /// **'Group chat'**
  String get groupChat;

  /// No description provided for @weiboUser.
  ///
  /// In en, this message translates to:
  /// **'Weibo user'**
  String get weiboUser;

  /// No description provided for @unableToLoadMessageHistory.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load chat history. Try again.'**
  String get unableToLoadMessageHistory;

  /// No description provided for @thisMessageFormatIsNotSupportedYet.
  ///
  /// In en, this message translates to:
  /// **'This message format is not supported yet.'**
  String get thisMessageFormatIsNotSupportedYet;

  /// No description provided for @postsMentioningMe.
  ///
  /// In en, this message translates to:
  /// **'Posts mentioning me'**
  String get postsMentioningMe;

  /// No description provided for @postsFromPeopleIFollow.
  ///
  /// In en, this message translates to:
  /// **'Posts from people I follow'**
  String get postsFromPeopleIFollow;

  /// No description provided for @originalPosts.
  ///
  /// In en, this message translates to:
  /// **'Original posts'**
  String get originalPosts;

  /// No description provided for @commentsMentioningMe.
  ///
  /// In en, this message translates to:
  /// **'Comments mentioning me'**
  String get commentsMentioningMe;

  /// No description provided for @commentsFromPeopleIFollow.
  ///
  /// In en, this message translates to:
  /// **'Comments from people I follow'**
  String get commentsFromPeopleIFollow;

  /// No description provided for @received.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get received;

  /// No description provided for @sent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get sent;

  /// No description provided for @repost.
  ///
  /// In en, this message translates to:
  /// **'Repost'**
  String get repost;

  /// No description provided for @comment.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get comment;

  /// No description provided for @like.
  ///
  /// In en, this message translates to:
  /// **'Like'**
  String get like;

  /// No description provided for @unableToLoadTheNextPageOf.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load more likes. Refresh to retry.'**
  String get unableToLoadTheNextPageOf;

  /// No description provided for @yourAccountHasChangedRefreshNotifications.
  ///
  /// In en, this message translates to:
  /// **'Your account has changed. Refresh notifications.'**
  String get yourAccountHasChangedRefreshNotifications;

  /// No description provided for @unableToLoadLikesRefreshToTry.
  ///
  /// In en, this message translates to:
  /// **'Unable to load likes. Refresh to try again.'**
  String get unableToLoadLikesRefreshToTry;

  /// No description provided for @unableToLoadTheNextPageRefresh.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load more notifications. Refresh to retry.'**
  String get unableToLoadTheNextPageRefresh;

  /// No description provided for @yourWebSessionHasExpiredPleaseLog.
  ///
  /// In en, this message translates to:
  /// **'Your login expired. Sign in again.'**
  String get yourWebSessionHasExpiredPleaseLog;

  /// No description provided for @theWebSessionsBelongToDifferentAccounts.
  ///
  /// In en, this message translates to:
  /// **'The accounts differ. Sign in again.'**
  String get theWebSessionsBelongToDifferentAccounts;

  /// No description provided for @noUsableNotificationDataWasReturned.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load notifications. Try again.'**
  String get noUsableNotificationDataWasReturned;

  /// No description provided for @unableToReadNotificationsPleaseTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load notifications. Try again.'**
  String get unableToReadNotificationsPleaseTryAgain;

  /// No description provided for @unableToReadThisNotification.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t display this notification.'**
  String get unableToReadThisNotification;

  /// No description provided for @thisNotificationIsMissingRequiredInformation.
  ///
  /// In en, this message translates to:
  /// **'This notification couldn\'t be displayed.'**
  String get thisNotificationIsMissingRequiredInformation;

  /// No description provided for @likedYourComment.
  ///
  /// In en, this message translates to:
  /// **'liked your comment'**
  String get likedYourComment;

  /// No description provided for @likedYourPost.
  ///
  /// In en, this message translates to:
  /// **'liked your post'**
  String get likedYourPost;

  /// No description provided for @mentionedYouInAComment.
  ///
  /// In en, this message translates to:
  /// **'mentioned you in a comment'**
  String get mentionedYouInAComment;

  /// No description provided for @mentionedYouInAPost.
  ///
  /// In en, this message translates to:
  /// **'mentioned you in a post'**
  String get mentionedYouInAPost;

  /// No description provided for @commentedOnYourPost.
  ///
  /// In en, this message translates to:
  /// **'commented on your post'**
  String get commentedOnYourPost;

  /// No description provided for @unableToLoadTheNextPageTry.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load more notifications. Try again.'**
  String get unableToLoadTheNextPageTry;

  /// No description provided for @showHotSearchFeed.
  ///
  /// In en, this message translates to:
  /// **'Show hot searches on the search page'**
  String get showHotSearchFeed;

  /// No description provided for @searchScope.
  ///
  /// In en, this message translates to:
  /// **'Search scope'**
  String get searchScope;

  /// No description provided for @searchHotSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch trending chart'**
  String get searchHotSwitch;

  /// No description provided for @searchHotRealtime.
  ///
  /// In en, this message translates to:
  /// **'Trending searches'**
  String get searchHotRealtime;

  /// No description provided for @searchHotEntertainment.
  ///
  /// In en, this message translates to:
  /// **'Entertainment'**
  String get searchHotEntertainment;

  /// No description provided for @searchHotSocial.
  ///
  /// In en, this message translates to:
  /// **'Society'**
  String get searchHotSocial;

  /// No description provided for @searchHotTechnology.
  ///
  /// In en, this message translates to:
  /// **'Technology'**
  String get searchHotTechnology;

  /// No description provided for @searchHotLife.
  ///
  /// In en, this message translates to:
  /// **'Lifestyle'**
  String get searchHotLife;

  /// No description provided for @searchHotSports.
  ///
  /// In en, this message translates to:
  /// **'Sports'**
  String get searchHotSports;

  /// No description provided for @searchHotAcg.
  ///
  /// In en, this message translates to:
  /// **'ACG'**
  String get searchHotAcg;

  /// No description provided for @hideNavigationWhileScrolling.
  ///
  /// In en, this message translates to:
  /// **'Hide navigation while scrolling'**
  String get hideNavigationWhileScrolling;

  /// No description provided for @tapTheHeaderToScrollToTop.
  ///
  /// In en, this message translates to:
  /// **'Tap the header to scroll to top'**
  String get tapTheHeaderToScrollToTop;

  /// No description provided for @tapTheCurrentTabToScrollTo.
  ///
  /// In en, this message translates to:
  /// **'Tap the current tab to scroll to top'**
  String get tapTheCurrentTabToScrollTo;

  /// No description provided for @doubleTapTheCurrentTabToRefresh.
  ///
  /// In en, this message translates to:
  /// **'Double-tap the current tab to refresh'**
  String get doubleTapTheCurrentTabToRefresh;

  /// No description provided for @couldNotSaveSettingsChangesApplyUntil.
  ///
  /// In en, this message translates to:
  /// **'Settings weren\'t saved. Active until the app closes.'**
  String get couldNotSaveSettingsChangesApplyUntil;

  /// No description provided for @unableToRefreshTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Unable to refresh. Try again.'**
  String get unableToRefreshTryAgain;

  /// No description provided for @couldNotSaveYourHomeFeedPreferences.
  ///
  /// In en, this message translates to:
  /// **'Could not save your home feed preferences.'**
  String get couldNotSaveYourHomeFeedPreferences;

  /// No description provided for @keepAtLeastOneBuiltInFeed.
  ///
  /// In en, this message translates to:
  /// **'Keep at least one built-in feed enabled.'**
  String get keepAtLeastOneBuiltInFeed;

  /// No description provided for @manageHomeFeeds.
  ///
  /// In en, this message translates to:
  /// **'Manage home feeds'**
  String get manageHomeFeeds;

  /// No description provided for @homeBoardsTitle.
  ///
  /// In en, this message translates to:
  /// **'Home feeds'**
  String get homeBoardsTitle;

  /// No description provided for @homeBoardsDefault.
  ///
  /// In en, this message translates to:
  /// **'Built-in feeds'**
  String get homeBoardsDefault;

  /// No description provided for @homeBoardsPinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned feeds'**
  String get homeBoardsPinned;

  /// No description provided for @homeBoardsEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get homeBoardsEdit;

  /// No description provided for @homeBoardsDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get homeBoardsDone;

  /// No description provided for @homeBoardsUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin feed'**
  String get homeBoardsUnpin;

  /// No description provided for @homeBoardsKeepOne.
  ///
  /// In en, this message translates to:
  /// **'Keep at least one feed pinned.'**
  String get homeBoardsKeepOne;

  /// No description provided for @dragToReorderEnableAFeedTo.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder. Enable to show in the home menu.'**
  String get dragToReorderEnableAFeedTo;

  /// No description provided for @weiboWebsite.
  ///
  /// In en, this message translates to:
  /// **'Weibo website'**
  String get weiboWebsite;

  /// No description provided for @dragToReorder.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder'**
  String get dragToReorder;

  /// No description provided for @switchFeed.
  ///
  /// In en, this message translates to:
  /// **'Switch feed'**
  String get switchFeed;

  /// No description provided for @navigation.
  ///
  /// In en, this message translates to:
  /// **'Navigation'**
  String get navigation;

  /// No description provided for @home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get home;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get notifications;

  /// No description provided for @me.
  ///
  /// In en, this message translates to:
  /// **'Me'**
  String get me;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @comingSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get comingSoon;

  /// No description provided for @showMembershipBadges.
  ///
  /// In en, this message translates to:
  /// **'Show membership badges'**
  String get showMembershipBadges;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @couldNotSaveThemePreferencePleaseTry.
  ///
  /// In en, this message translates to:
  /// **'Could not save the theme. Please try again.'**
  String get couldNotSaveThemePreferencePleaseTry;

  /// No description provided for @systemDefault.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get systemDefault;

  /// No description provided for @light.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get light;

  /// No description provided for @dark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get dark;

  /// No description provided for @useTheTopLeftMenuWhenDisabled.
  ///
  /// In en, this message translates to:
  /// **'Use the top-left menu when disabled'**
  String get useTheTopLeftMenuWhenDisabled;

  /// No description provided for @navigationGestures.
  ///
  /// In en, this message translates to:
  /// **'Navigation gestures'**
  String get navigationGestures;

  /// No description provided for @hideNavigationAsYouScrollDownThe.
  ///
  /// In en, this message translates to:
  /// **'Scroll down to hide navigation; up to show it.'**
  String get hideNavigationAsYouScrollDownThe;

  /// No description provided for @longPressTheHeartOnAPost.
  ///
  /// In en, this message translates to:
  /// **'Hold the heart to like or unlike.'**
  String get longPressTheHeartOnAPost;

  /// No description provided for @readingAndMedia.
  ///
  /// In en, this message translates to:
  /// **'Reading and media'**
  String get readingAndMedia;

  /// No description provided for @adjustTextSizeFeedDensityImageQuality.
  ///
  /// In en, this message translates to:
  /// **'Adjust text size, feed density, image quality, and video playback.'**
  String get adjustTextSizeFeedDensityImageQuality;

  /// No description provided for @muteAndFilter.
  ///
  /// In en, this message translates to:
  /// **'Mute and filter'**
  String get muteAndFilter;

  /// No description provided for @manageMutedKeywordsAccountsAndContentFilters.
  ///
  /// In en, this message translates to:
  /// **'Manage muted keywords, accounts, and content filters.'**
  String get manageMutedKeywordsAccountsAndContentFilters;

  /// No description provided for @notificationSettings.
  ///
  /// In en, this message translates to:
  /// **'Notification settings'**
  String get notificationSettings;

  /// No description provided for @storageAndOfflineAccess.
  ///
  /// In en, this message translates to:
  /// **'Storage and offline access'**
  String get storageAndOfflineAccess;

  /// No description provided for @reportAProblem.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get reportAProblem;

  /// No description provided for @previewAndCopyADiagnosticReport.
  ///
  /// In en, this message translates to:
  /// **'Preview and copy a diagnostic report'**
  String get previewAndCopyADiagnosticReport;

  /// No description provided for @logOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get logOut;

  /// No description provided for @logOutOfWeibo.
  ///
  /// In en, this message translates to:
  /// **'Sign out of Weibo?'**
  String get logOutOfWeibo;

  /// No description provided for @thisRemovesSavedLoginsForBothWeibo.
  ///
  /// In en, this message translates to:
  /// **'Signing out removes saved logins and offline messages from this device. You\'ll need to sign in again.'**
  String get thisRemovesSavedLoginsForBothWeibo;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @messagesAndGroups.
  ///
  /// In en, this message translates to:
  /// **'Messages and groups'**
  String get messagesAndGroups;

  /// No description provided for @chatTab.
  ///
  /// In en, this message translates to:
  /// **'Direct'**
  String get chatTab;

  /// No description provided for @likes.
  ///
  /// In en, this message translates to:
  /// **'Likes'**
  String get likes;

  /// No description provided for @myPosts.
  ///
  /// In en, this message translates to:
  /// **'My posts'**
  String get myPosts;

  /// No description provided for @weiboAccount.
  ///
  /// In en, this message translates to:
  /// **'Weibo account'**
  String get weiboAccount;

  /// No description provided for @logInToWeibo.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Weibo'**
  String get logInToWeibo;

  /// No description provided for @followingAndFollowers.
  ///
  /// In en, this message translates to:
  /// **'Following and followers'**
  String get followingAndFollowers;

  /// No description provided for @bookmarksAndLikes.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks and likes'**
  String get bookmarksAndLikes;

  /// No description provided for @drafts.
  ///
  /// In en, this message translates to:
  /// **'Drafts'**
  String get drafts;

  /// No description provided for @accountAndLogin.
  ///
  /// In en, this message translates to:
  /// **'Account & sign-in'**
  String get accountAndLogin;

  /// No description provided for @seeWhoRecentlyFollowedYou.
  ///
  /// In en, this message translates to:
  /// **'See who recently followed you.'**
  String get seeWhoRecentlyFollowedYou;

  /// No description provided for @openNavigationMenu.
  ///
  /// In en, this message translates to:
  /// **'Open navigation menu'**
  String get openNavigationMenu;

  /// No description provided for @searchPostsAndPeople.
  ///
  /// In en, this message translates to:
  /// **'Search posts and people'**
  String get searchPostsAndPeople;

  /// No description provided for @openMessagesAndGroups.
  ///
  /// In en, this message translates to:
  /// **'Open messages and groups'**
  String get openMessagesAndGroups;

  /// No description provided for @search2.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search2;

  /// No description provided for @closeSearch.
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get closeSearch;

  /// No description provided for @newPost.
  ///
  /// In en, this message translates to:
  /// **'New post'**
  String get newPost;

  /// No description provided for @notAvailableYet.
  ///
  /// In en, this message translates to:
  /// **'Not available yet'**
  String get notAvailableYet;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @upTo0Characters.
  ///
  /// In en, this message translates to:
  /// **'{value0, plural, =1{Up to 1 character} other{Up to {value0} characters}}'**
  String upTo0Characters(int value0);

  /// No description provided for @weiboEmoji.
  ///
  /// In en, this message translates to:
  /// **'Weibo emoji'**
  String get weiboEmoji;

  /// No description provided for @recent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get recent;

  /// No description provided for @noEmojiAvailable.
  ///
  /// In en, this message translates to:
  /// **'No emoji available'**
  String get noEmojiAvailable;

  /// No description provided for @emojiYouUseWillAppearHere.
  ///
  /// In en, this message translates to:
  /// **'Emoji you use will appear here'**
  String get emojiYouUseWillAppearHere;

  /// No description provided for @frequentlyUsed.
  ///
  /// In en, this message translates to:
  /// **'Frequently used'**
  String get frequentlyUsed;

  /// No description provided for @other.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get other;

  /// No description provided for @filmAndTv.
  ///
  /// In en, this message translates to:
  /// **'Film and TV'**
  String get filmAndTv;

  /// No description provided for @doraemon.
  ///
  /// In en, this message translates to:
  /// **'Doraemon'**
  String get doraemon;

  /// No description provided for @luoXiaohei.
  ///
  /// In en, this message translates to:
  /// **'Luo Xiaohei'**
  String get luoXiaohei;

  /// No description provided for @weibo.
  ///
  /// In en, this message translates to:
  /// **'Weibo'**
  String get weibo;

  /// No description provided for @thisHomeFeedIsNoLongerAvailable.
  ///
  /// In en, this message translates to:
  /// **'This home feed is no longer available.'**
  String get thisHomeFeedIsNoLongerAvailable;

  /// No description provided for @unableToOpenTheWeiboWebsite.
  ///
  /// In en, this message translates to:
  /// **'Unable to open the Weibo website.'**
  String get unableToOpenTheWeiboWebsite;

  /// No description provided for @restoringYourLoginPleaseWait.
  ///
  /// In en, this message translates to:
  /// **'Restoring login...'**
  String get restoringYourLoginPleaseWait;

  /// No description provided for @updatingYourLoginPleaseWait.
  ///
  /// In en, this message translates to:
  /// **'Updating login...'**
  String get updatingYourLoginPleaseWait;

  /// No description provided for @couldNotClearThePreviousSessionTry.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clear the previous login. Retry before logging in.'**
  String get couldNotClearThePreviousSessionTry;

  /// No description provided for @noDraftsYet.
  ///
  /// In en, this message translates to:
  /// **'No drafts yet'**
  String get noDraftsYet;

  /// No description provided for @yourLoginHasChangedReopenTheComposer.
  ///
  /// In en, this message translates to:
  /// **'Your login has changed. Reopen the composer.'**
  String get yourLoginHasChangedReopenTheComposer;

  /// No description provided for @postPublishedButTheDraftCouldNot.
  ///
  /// In en, this message translates to:
  /// **'Post published, but the draft could not be removed.'**
  String get postPublishedButTheDraftCouldNot;

  /// No description provided for @couldNotSaveDraft.
  ///
  /// In en, this message translates to:
  /// **'Could not save draft.'**
  String get couldNotSaveDraft;

  /// No description provided for @postPublished.
  ///
  /// In en, this message translates to:
  /// **'Post published'**
  String get postPublished;

  /// No description provided for @unableToOpenDraftsTryAgainLater.
  ///
  /// In en, this message translates to:
  /// **'Unable to open drafts. Try again later.'**
  String get unableToOpenDraftsTryAgainLater;

  /// No description provided for @yourLoginHasChangedGoBackAnd.
  ///
  /// In en, this message translates to:
  /// **'Your login changed. Go back and try again.'**
  String get yourLoginHasChangedGoBackAnd;

  /// No description provided for @logInToViewMessages.
  ///
  /// In en, this message translates to:
  /// **'Sign in to view messages'**
  String get logInToViewMessages;

  /// No description provided for @yourAccountHasChangedReturnToNotifications.
  ///
  /// In en, this message translates to:
  /// **'Your account has changed. Return to notifications and reopen this page.'**
  String get yourAccountHasChangedReturnToNotifications;

  /// No description provided for @connectToTheInternetToVerifyYour.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to verify your login before sending.'**
  String get connectToTheInternetToVerifyYour;

  /// No description provided for @connectToTheInternetToVerifyYour2.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to verify your login before syncing notifications.'**
  String get connectToTheInternetToVerifyYour2;

  /// No description provided for @yourAccountHasChanged.
  ///
  /// In en, this message translates to:
  /// **'Your account has changed.'**
  String get yourAccountHasChanged;

  /// No description provided for @youHaveBeenLoggedOutLocalFeed.
  ///
  /// In en, this message translates to:
  /// **'Logged out. Saved logins and offline content cleared.'**
  String get youHaveBeenLoggedOutLocalFeed;

  /// No description provided for @unableToClearYourLoginPleaseTry.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sign out. Try again.'**
  String get unableToClearYourLoginPleaseTry;

  /// No description provided for @restoringLogin.
  ///
  /// In en, this message translates to:
  /// **'Restoring login...'**
  String get restoringLogin;

  /// No description provided for @loggedIn.
  ///
  /// In en, this message translates to:
  /// **'Logged in'**
  String get loggedIn;

  /// No description provided for @loginHasExpired.
  ///
  /// In en, this message translates to:
  /// **'Your sign-in expired. Sign in again.'**
  String get loginHasExpired;

  /// No description provided for @logInToSeePostsFromPeople.
  ///
  /// In en, this message translates to:
  /// **'Sign in to see posts from people you follow'**
  String get logInToSeePostsFromPeople;

  /// No description provided for @unableToVerifyLoginYourSavedLogin.
  ///
  /// In en, this message translates to:
  /// **'Login unverified. Saved login retained.'**
  String get unableToVerifyLoginYourSavedLogin;

  /// No description provided for @searchFailedCheckYourConnectionAndTry.
  ///
  /// In en, this message translates to:
  /// **'Search failed. Check your connection and retry.'**
  String get searchFailedCheckYourConnectionAndTry;

  /// No description provided for @enterASearchTerm.
  ///
  /// In en, this message translates to:
  /// **'Enter a search term.'**
  String get enterASearchTerm;

  /// No description provided for @unableToReadSearchResultsTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load results. Try again.'**
  String get unableToReadSearchResultsTryAgain;

  /// No description provided for @searchWeibo.
  ///
  /// In en, this message translates to:
  /// **'Search Weibo'**
  String get searchWeibo;

  /// No description provided for @keywordsNameOrUserId.
  ///
  /// In en, this message translates to:
  /// **'Keywords, name, or user ID'**
  String get keywordsNameOrUserId;

  /// No description provided for @people.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get people;

  /// No description provided for @searchResultsFor0.
  ///
  /// In en, this message translates to:
  /// **'Search results for \"{value0}\"'**
  String searchResultsFor0(String value0);

  /// No description provided for @logInOrVerify.
  ///
  /// In en, this message translates to:
  /// **'Sign in or verify'**
  String get logInOrVerify;

  /// No description provided for @searchForPostsOrSwitchToPeople.
  ///
  /// In en, this message translates to:
  /// **'Enter keywords to find posts or people.'**
  String get searchForPostsOrSwitchToPeople;

  /// No description provided for @noResultsFound.
  ///
  /// In en, this message translates to:
  /// **'No results found'**
  String get noResultsFound;

  /// No description provided for @noMoreResults.
  ///
  /// In en, this message translates to:
  /// **'No more results'**
  String get noMoreResults;

  /// No description provided for @unableToLoadThisPostTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Unable to load this post. Try again.'**
  String get unableToLoadThisPostTryAgain;

  /// No description provided for @unableToLoadTheListTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Unable to load the list. Try again.'**
  String get unableToLoadTheListTryAgain;

  /// No description provided for @reposted.
  ///
  /// In en, this message translates to:
  /// **'Reposted'**
  String get reposted;

  /// No description provided for @commentSent.
  ///
  /// In en, this message translates to:
  /// **'Comment sent'**
  String get commentSent;

  /// No description provided for @actionFailedCheckTheResultBeforeTrying.
  ///
  /// In en, this message translates to:
  /// **'Result unconfirmed. Refresh before retrying.'**
  String get actionFailedCheckTheResultBeforeTrying;

  /// No description provided for @bookmarked.
  ///
  /// In en, this message translates to:
  /// **'Bookmarked'**
  String get bookmarked;

  /// No description provided for @bookmarkRemoved.
  ///
  /// In en, this message translates to:
  /// **'Bookmark removed'**
  String get bookmarkRemoved;

  /// No description provided for @unableToUpdateBookmarkTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Unable to update bookmark. Try again.'**
  String get unableToUpdateBookmarkTryAgain;

  /// No description provided for @moreOptions.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get moreOptions;

  /// No description provided for @removeBookmark.
  ///
  /// In en, this message translates to:
  /// **'Remove bookmark'**
  String get removeBookmark;

  /// No description provided for @bookmark.
  ///
  /// In en, this message translates to:
  /// **'Bookmark'**
  String get bookmark;

  /// No description provided for @repostingIsUnavailableForThisPost.
  ///
  /// In en, this message translates to:
  /// **'Reposting is unavailable for this post'**
  String get repostingIsUnavailableForThisPost;

  /// No description provided for @sort.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get sort;

  /// No description provided for @latest.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get latest;

  /// No description provided for @top.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get top;

  /// No description provided for @defaultOrder.
  ///
  /// In en, this message translates to:
  /// **'Default order'**
  String get defaultOrder;

  /// No description provided for @emptyCategory.
  ///
  /// In en, this message translates to:
  /// **'No {value0} yet'**
  String emptyCategory(String value0);

  /// No description provided for @youReAllCaughtUp.
  ///
  /// In en, this message translates to:
  /// **'You\'re all caught up'**
  String get youReAllCaughtUp;

  /// No description provided for @hideReplies.
  ///
  /// In en, this message translates to:
  /// **'Hide replies'**
  String get hideReplies;

  /// No description provided for @viewRepliesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{View 1 reply} other{View {count} replies}}'**
  String viewRepliesCount(int count);

  /// No description provided for @retryLoadingReplies.
  ///
  /// In en, this message translates to:
  /// **'Retry loading replies'**
  String get retryLoadingReplies;

  /// No description provided for @noRepliesAvailable.
  ///
  /// In en, this message translates to:
  /// **'No replies available'**
  String get noRepliesAvailable;

  /// No description provided for @invalidCommentId.
  ///
  /// In en, this message translates to:
  /// **'Invalid comment.'**
  String get invalidCommentId;

  /// No description provided for @repost2.
  ///
  /// In en, this message translates to:
  /// **'Repost'**
  String get repost2;

  /// No description provided for @writeACommentFirst.
  ///
  /// In en, this message translates to:
  /// **'Write a comment first.'**
  String get writeACommentFirst;

  /// No description provided for @invalidPostId.
  ///
  /// In en, this message translates to:
  /// **'Invalid post link.'**
  String get invalidPostId;

  /// No description provided for @pleaseWaitForThePreviousActionTo.
  ///
  /// In en, this message translates to:
  /// **'Previous action in progress. Please wait.'**
  String get pleaseWaitForThePreviousActionTo;

  /// No description provided for @logInToContinue.
  ///
  /// In en, this message translates to:
  /// **'Sign in to continue.'**
  String get logInToContinue;

  /// No description provided for @yourLoginHasChangedTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Your login has changed. Try again.'**
  String get yourLoginHasChangedTryAgain;

  /// No description provided for @yourLoginHasChangedRefreshToCheck.
  ///
  /// In en, this message translates to:
  /// **'Your login has changed. Refresh to check the result.'**
  String get yourLoginHasChangedRefreshToCheck;

  /// No description provided for @actionFailedCheckYourLoginOrComplete.
  ///
  /// In en, this message translates to:
  /// **'Action failed. Check your login or complete verification on the website.'**
  String get actionFailedCheckYourLoginOrComplete;

  /// No description provided for @logIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get logIn;

  /// No description provided for @unableToLoadTheRequestedPostTry.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this post. Try again.'**
  String get unableToLoadTheRequestedPostTry;

  /// No description provided for @viewFullText.
  ///
  /// In en, this message translates to:
  /// **'Read full post'**
  String get viewFullText;

  /// No description provided for @fullTextUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Full text unavailable'**
  String get fullTextUnavailable;

  /// No description provided for @couldNotLoadTheFullPostShowing.
  ///
  /// In en, this message translates to:
  /// **'Full post unavailable. Pull down to retry.'**
  String get couldNotLoadTheFullPostShowing;

  /// No description provided for @unableToSortCommentsByTimeWithout.
  ///
  /// In en, this message translates to:
  /// **'Unable to sort comments by time without the author\'s details.'**
  String get unableToSortCommentsByTimeWithout;

  /// No description provided for @time.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get time;

  /// No description provided for @timeSortingIsUnavailableForThisPost.
  ///
  /// In en, this message translates to:
  /// **'Time sorting is unavailable for this post.'**
  String get timeSortingIsUnavailableForThisPost;

  /// No description provided for @unableToReadTheListPleaseTry.
  ///
  /// In en, this message translates to:
  /// **'Can\'t read this list right now.'**
  String get unableToReadTheListPleaseTry;

  /// No description provided for @theResponseIsMissingRequiredInformationTry.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this list completely. Try again later.'**
  String get theResponseIsMissingRequiredInformationTry;

  /// No description provided for @replyTo.
  ///
  /// In en, this message translates to:
  /// **'Reply to {username}'**
  String replyTo(String username);

  /// No description provided for @replySent.
  ///
  /// In en, this message translates to:
  /// **'Reply sent'**
  String get replySent;

  /// No description provided for @reply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get reply;

  /// No description provided for @loadMoreReplies.
  ///
  /// In en, this message translates to:
  /// **'Load more replies'**
  String get loadMoreReplies;

  /// No description provided for @liked.
  ///
  /// In en, this message translates to:
  /// **'Liked'**
  String get liked;

  /// No description provided for @detailActionLike.
  ///
  /// In en, this message translates to:
  /// **'Like'**
  String get detailActionLike;

  /// No description provided for @detailActionLiked.
  ///
  /// In en, this message translates to:
  /// **'Liked'**
  String get detailActionLiked;

  /// No description provided for @longPressToInteract.
  ///
  /// In en, this message translates to:
  /// **'Long press to interact'**
  String get longPressToInteract;

  /// No description provided for @sendingFailedCheckTheResultBeforeTrying.
  ///
  /// In en, this message translates to:
  /// **'Sending failed. Check the result before trying again.'**
  String get sendingFailedCheckTheResultBeforeTrying;

  /// No description provided for @sending.
  ///
  /// In en, this message translates to:
  /// **'Sending...'**
  String get sending;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @addACommentOptional.
  ///
  /// In en, this message translates to:
  /// **'Add a comment (optional)'**
  String get addACommentOptional;

  /// No description provided for @writeA0.
  ///
  /// In en, this message translates to:
  /// **'Write a {value0}'**
  String writeA0(String value0);

  /// No description provided for @following.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get following;

  /// No description provided for @followers.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get followers;

  /// No description provided for @unableToLoadUsers.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load accounts. Try again.'**
  String get unableToLoadUsers;

  /// No description provided for @unableToReadUserDetails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load profile details. Try again.'**
  String get unableToReadUserDetails;

  /// No description provided for @unableToLoadTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Unable to load. Try again.'**
  String get unableToLoadTryAgain;

  /// No description provided for @invalidUserId.
  ///
  /// In en, this message translates to:
  /// **'Invalid account ID.'**
  String get invalidUserId;

  /// No description provided for @unableToLoadThisProfileTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load profile. Try again.'**
  String get unableToLoadThisProfileTryAgain;

  /// No description provided for @theReturnedProfileDoesNotMatchThis.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this profile. Try again.'**
  String get theReturnedProfileDoesNotMatchThis;

  /// No description provided for @postsAreUnavailableForThisUser.
  ///
  /// In en, this message translates to:
  /// **'This user\'s posts are unavailable.'**
  String get postsAreUnavailableForThisUser;

  /// No description provided for @unableToLoadThisProfileTryAgain2.
  ///
  /// In en, this message translates to:
  /// **'Unable to load this profile. Try again.'**
  String get unableToLoadThisProfileTryAgain2;

  /// No description provided for @postsAreUnavailableForThisUser2.
  ///
  /// In en, this message translates to:
  /// **'This user\'s posts are unavailable.'**
  String get postsAreUnavailableForThisUser2;

  /// No description provided for @noPostsAvailable.
  ///
  /// In en, this message translates to:
  /// **'No posts available'**
  String get noPostsAvailable;

  /// No description provided for @noMorePosts.
  ///
  /// In en, this message translates to:
  /// **'No more posts'**
  String get noMorePosts;

  /// No description provided for @verified0.
  ///
  /// In en, this message translates to:
  /// **'Verified: {value0}'**
  String verified0(String value0);

  /// No description provided for @followers0.
  ///
  /// In en, this message translates to:
  /// **'Followers {value0}'**
  String followers0(String value0);

  /// No description provided for @following0.
  ///
  /// In en, this message translates to:
  /// **'Following {value0}'**
  String following0(String value0);

  /// No description provided for @interactions0.
  ///
  /// In en, this message translates to:
  /// **'Interactions {value0}'**
  String interactions0(String value0);

  /// No description provided for @posts0.
  ///
  /// In en, this message translates to:
  /// **'Posts {value0}'**
  String posts0(String value0);

  /// No description provided for @thisVideoCanOnlyBeViewedOn.
  ///
  /// In en, this message translates to:
  /// **'Watch this video on its original page.'**
  String get thisVideoCanOnlyBeViewedOn;

  /// No description provided for @unableToPlayThisVideoTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Playback failed. Retry or open the original page.'**
  String get unableToPlayThisVideoTryAgain;

  /// No description provided for @unableToOpenTheVideoPageTry.
  ///
  /// In en, this message translates to:
  /// **'Unable to open the video page. Try again later.'**
  String get unableToOpenTheVideoPageTry;

  /// No description provided for @openOriginalVideo.
  ///
  /// In en, this message translates to:
  /// **'Open original video'**
  String get openOriginalVideo;

  /// No description provided for @pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @play.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get play;

  /// No description provided for @noBookmarksYet.
  ///
  /// In en, this message translates to:
  /// **'No bookmarks yet'**
  String get noBookmarksYet;

  /// No description provided for @noLikedPostsYet.
  ///
  /// In en, this message translates to:
  /// **'No liked posts yet'**
  String get noLikedPostsYet;

  /// No description provided for @unableToLoadChannelsCheckYourLogin.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load channels. Check login and retry.'**
  String get unableToLoadChannelsCheckYourLogin;

  /// No description provided for @popular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get popular;

  /// No description provided for @rankings.
  ///
  /// In en, this message translates to:
  /// **'Rankings'**
  String get rankings;

  /// No description provided for @thisChannelIsCurrentlyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This channel is unavailable.'**
  String get thisChannelIsCurrentlyUnavailable;

  /// No description provided for @thisChannelIsMissingTheInformationNeeded.
  ///
  /// In en, this message translates to:
  /// **'Can\'t open this channel right now.'**
  String get thisChannelIsMissingTheInformationNeeded;

  /// No description provided for @unableToLoadCheckYourConnectionAnd.
  ///
  /// In en, this message translates to:
  /// **'Unable to load. Check your connection and try again.'**
  String get unableToLoadCheckYourConnectionAnd;

  /// No description provided for @noPostsYet.
  ///
  /// In en, this message translates to:
  /// **'No posts yet'**
  String get noPostsYet;

  /// No description provided for @logInToViewPosts.
  ///
  /// In en, this message translates to:
  /// **'Sign in to view posts'**
  String get logInToViewPosts;

  /// No description provided for @logInToSeeYourFollowingFeed.
  ///
  /// In en, this message translates to:
  /// **'Sign in for followed posts, or choose Trending in the home menu.'**
  String get logInToSeeYourFollowingFeed;

  /// No description provided for @retry3.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry3;

  /// No description provided for @unableToLoad.
  ///
  /// In en, this message translates to:
  /// **'Unable to load'**
  String get unableToLoad;

  /// No description provided for @readyToBrowse.
  ///
  /// In en, this message translates to:
  /// **'Ready to browse'**
  String get readyToBrowse;

  /// No description provided for @noContentReturnedPullDownToRefresh.
  ///
  /// In en, this message translates to:
  /// **'No posts. Pull down to refresh.'**
  String get noContentReturnedPullDownToRefresh;

  /// No description provided for @pullDownToLoadNewPosts.
  ///
  /// In en, this message translates to:
  /// **'Pull down to load new posts.'**
  String get pullDownToLoadNewPosts;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @noMorePosts2.
  ///
  /// In en, this message translates to:
  /// **'No more posts'**
  String get noMorePosts2;

  /// No description provided for @logInToViewYourFollowingFeed.
  ///
  /// In en, this message translates to:
  /// **'Sign in to view your following feed.'**
  String get logInToViewYourFollowingFeed;

  /// No description provided for @unableToLoadYourFollowingFeedCheck.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your following feed. Try again.'**
  String get unableToLoadYourFollowingFeedCheck;

  /// No description provided for @playVideo.
  ///
  /// In en, this message translates to:
  /// **'Play video'**
  String get playVideo;

  /// No description provided for @unableToVerifyLikeStatusLogIn.
  ///
  /// In en, this message translates to:
  /// **'Unable to verify like status. Sign in or refresh the post before trying again.'**
  String get unableToVerifyLikeStatusLogIn;

  /// No description provided for @repostingIsUnavailableForThisPost2.
  ///
  /// In en, this message translates to:
  /// **'Reposting is unavailable for this post.'**
  String get repostingIsUnavailableForThisPost2;

  /// No description provided for @yourLoginHasChangedReopenTheComposer2.
  ///
  /// In en, this message translates to:
  /// **'Your login changed. Reopen the composer.'**
  String get yourLoginHasChangedReopenTheComposer2;

  /// No description provided for @w.
  ///
  /// In en, this message translates to:
  /// **'W'**
  String get w;

  /// No description provided for @longImage.
  ///
  /// In en, this message translates to:
  /// **'Long image'**
  String get longImage;

  /// No description provided for @weiboVideo.
  ///
  /// In en, this message translates to:
  /// **'Weibo video'**
  String get weiboVideo;

  /// No description provided for @unableToFindPostsInTheResponse.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load posts. Try again later.'**
  String get unableToFindPostsInTheResponse;

  /// No description provided for @pleaseLogInAgainOrCompleteVerification.
  ///
  /// In en, this message translates to:
  /// **'Please sign in again or complete verification on the login page.'**
  String get pleaseLogInAgainOrCompleteVerification;

  /// No description provided for @noUsableContentReturnedTryAgainLater.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load content. Check your sign-in or try again later.'**
  String get noUsableContentReturnedTryAgainLater;

  /// No description provided for @todayAt.
  ///
  /// In en, this message translates to:
  /// **'Today {time}'**
  String todayAt(String time);

  /// No description provided for @myLikes.
  ///
  /// In en, this message translates to:
  /// **'My likes'**
  String get myLikes;

  /// No description provided for @unableToVerifyTheDesktopLoginFor.
  ///
  /// In en, this message translates to:
  /// **'Sign in again with your current account.'**
  String get unableToVerifyTheDesktopLoginFor;

  /// No description provided for @unableToLoad0.
  ///
  /// In en, this message translates to:
  /// **'Unable to load {value0}.'**
  String unableToLoad0(String value0);

  /// No description provided for @unableToRead0.
  ///
  /// In en, this message translates to:
  /// **'Unable to read {value0}.'**
  String unableToRead0(String value0);

  /// No description provided for @imageFailedToLoadTapToRetry.
  ///
  /// In en, this message translates to:
  /// **'Image failed to load. Tap to retry'**
  String get imageFailedToLoadTapToRetry;

  /// Action in the image viewer that opens the full-quality image.
  ///
  /// In en, this message translates to:
  /// **'View original'**
  String get viewOriginal;

  /// No description provided for @latest2.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get latest2;

  /// No description provided for @following2.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get following2;

  /// No description provided for @forYou.
  ///
  /// In en, this message translates to:
  /// **'For you'**
  String get forYou;

  /// No description provided for @trending.
  ///
  /// In en, this message translates to:
  /// **'Trending'**
  String get trending;

  /// No description provided for @favorites.
  ///
  /// In en, this message translates to:
  /// **'Special Follows'**
  String get favorites;

  /// No description provided for @friends.
  ///
  /// In en, this message translates to:
  /// **'Friends Circle'**
  String get friends;

  /// No description provided for @privateFollows.
  ///
  /// In en, this message translates to:
  /// **'Private follows'**
  String get privateFollows;

  /// No description provided for @originalPosts2.
  ///
  /// In en, this message translates to:
  /// **'Original posts'**
  String get originalPosts2;

  /// No description provided for @followingVideos.
  ///
  /// In en, this message translates to:
  /// **'Following videos'**
  String get followingVideos;

  /// No description provided for @nearby.
  ///
  /// In en, this message translates to:
  /// **'Nearby'**
  String get nearby;

  /// No description provided for @society.
  ///
  /// In en, this message translates to:
  /// **'Society'**
  String get society;

  /// No description provided for @technology.
  ///
  /// In en, this message translates to:
  /// **'Technology'**
  String get technology;

  /// No description provided for @celebrities.
  ///
  /// In en, this message translates to:
  /// **'Celebrities'**
  String get celebrities;

  /// No description provided for @movies.
  ///
  /// In en, this message translates to:
  /// **'Movies'**
  String get movies;

  /// No description provided for @music.
  ///
  /// In en, this message translates to:
  /// **'Music'**
  String get music;

  /// No description provided for @gadgets.
  ///
  /// In en, this message translates to:
  /// **'Gadgets'**
  String get gadgets;

  /// No description provided for @cars.
  ///
  /// In en, this message translates to:
  /// **'Cars'**
  String get cars;

  /// No description provided for @gaming.
  ///
  /// In en, this message translates to:
  /// **'Gaming'**
  String get gaming;

  /// No description provided for @nearbyDesktop.
  ///
  /// In en, this message translates to:
  /// **'Nearby (web)'**
  String get nearbyDesktop;

  /// No description provided for @superTopics.
  ///
  /// In en, this message translates to:
  /// **'Super Topics'**
  String get superTopics;

  /// No description provided for @vPosts.
  ///
  /// In en, this message translates to:
  /// **'V+ posts'**
  String get vPosts;

  /// No description provided for @groupPosts.
  ///
  /// In en, this message translates to:
  /// **'Group posts'**
  String get groupPosts;

  /// No description provided for @popularDesktop.
  ///
  /// In en, this message translates to:
  /// **'Popular (web)'**
  String get popularDesktop;

  /// No description provided for @topPostsDesktop.
  ///
  /// In en, this message translates to:
  /// **'Top posts (web)'**
  String get topPostsDesktop;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get yesterday;

  /// No description provided for @twoDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'Two days ago'**
  String get twoDaysAgo;

  /// No description provided for @thisWeek.
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get thisWeek;

  /// No description provided for @men.
  ///
  /// In en, this message translates to:
  /// **'Men'**
  String get men;

  /// No description provided for @women.
  ///
  /// In en, this message translates to:
  /// **'Women'**
  String get women;

  /// No description provided for @mutualFollows.
  ///
  /// In en, this message translates to:
  /// **'Mutual follows'**
  String get mutualFollows;

  /// No description provided for @video.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get video;

  /// No description provided for @defaultGroup.
  ///
  /// In en, this message translates to:
  /// **'Default group'**
  String get defaultGroup;

  /// No description provided for @myGroups.
  ///
  /// In en, this message translates to:
  /// **'My groups'**
  String get myGroups;

  /// No description provided for @myChannels.
  ///
  /// In en, this message translates to:
  /// **'My channels'**
  String get myChannels;

  /// No description provided for @suggestedChannels.
  ///
  /// In en, this message translates to:
  /// **'Suggested channels'**
  String get suggestedChannels;

  /// No description provided for @message0desktop.
  ///
  /// In en, this message translates to:
  /// **'{value0} (web)'**
  String message0desktop(String value0);

  /// No description provided for @thisChannelIsCurrentlyUnavailable2.
  ///
  /// In en, this message translates to:
  /// **'This channel is currently unavailable.'**
  String get thisChannelIsCurrentlyUnavailable2;

  /// No description provided for @yourFavoritesGroupIsCurrentlyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Your Special Follows group is currently unavailable.'**
  String get yourFavoritesGroupIsCurrentlyUnavailable;

  /// No description provided for @logInToViewFollowingGroups.
  ///
  /// In en, this message translates to:
  /// **'Sign in to view following groups.'**
  String get logInToViewFollowingGroups;

  /// No description provided for @yourDesktopLoginBelongsToADifferent.
  ///
  /// In en, this message translates to:
  /// **'The signed-in account differs.'**
  String get yourDesktopLoginBelongsToADifferent;

  /// No description provided for @thisFollowingFeedIsCurrentlyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This following feed is currently unavailable.'**
  String get thisFollowingFeedIsCurrentlyUnavailable;

  /// No description provided for @thisFeedOpensOnTheWeiboWebsite.
  ///
  /// In en, this message translates to:
  /// **'This feed opens on the Weibo website.'**
  String get thisFeedOpensOnTheWeiboWebsite;

  /// No description provided for @trendingSearches.
  ///
  /// In en, this message translates to:
  /// **'Trending searches'**
  String get trendingSearches;

  /// No description provided for @ranking.
  ///
  /// In en, this message translates to:
  /// **'Ranking'**
  String get ranking;

  /// No description provided for @rank.
  ///
  /// In en, this message translates to:
  /// **'Rank'**
  String get rank;

  /// No description provided for @unknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get unknown;

  /// No description provided for @notProvided.
  ///
  /// In en, this message translates to:
  /// **'Not provided'**
  String get notProvided;

  /// No description provided for @weiboClientDiagnosticReport.
  ///
  /// In en, this message translates to:
  /// **'Weibo client diagnostic report'**
  String get weiboClientDiagnosticReport;

  /// No description provided for @reportFormat1.
  ///
  /// In en, this message translates to:
  /// **'Report format: 1'**
  String get reportFormat1;

  /// No description provided for @reportFormat2.
  ///
  /// In en, this message translates to:
  /// **'Report format: 2'**
  String get reportFormat2;

  /// No description provided for @nativeDiagnosticEvents.
  ///
  /// In en, this message translates to:
  /// **'Native and runtime incidents ({count}):'**
  String nativeDiagnosticEvents(int count);

  /// No description provided for @appVersion0.
  ///
  /// In en, this message translates to:
  /// **'App version: {value0}'**
  String appVersion0(String value0);

  /// No description provided for @system01.
  ///
  /// In en, this message translates to:
  /// **'System: {value0} {value1}'**
  String system01(String value0, String value1);

  /// No description provided for @generated0.
  ///
  /// In en, this message translates to:
  /// **'Generated: {value0}'**
  String generated0(String value0);

  /// No description provided for @stepsToReproduce0.
  ///
  /// In en, this message translates to:
  /// **'Steps to reproduce: {value0}'**
  String stepsToReproduce0(String value0);

  /// No description provided for @expectedResult0.
  ///
  /// In en, this message translates to:
  /// **'Expected result: {value0}'**
  String expectedResult0(String value0);

  /// No description provided for @actualResult0.
  ///
  /// In en, this message translates to:
  /// **'Actual result: {value0}'**
  String actualResult0(String value0);

  /// No description provided for @recentDiagnosticEvents0.
  ///
  /// In en, this message translates to:
  /// **'Recent diagnostic events ({value0}):'**
  String recentDiagnosticEvents0(String value0);

  /// No description provided for @noRecordsYet.
  ///
  /// In en, this message translates to:
  /// **'No records yet'**
  String get noRecordsYet;

  /// No description provided for @reportPreview.
  ///
  /// In en, this message translates to:
  /// **'Report preview'**
  String get reportPreview;

  /// No description provided for @backToEdit.
  ///
  /// In en, this message translates to:
  /// **'Back to edit'**
  String get backToEdit;

  /// No description provided for @copyDiagnosticReport.
  ///
  /// In en, this message translates to:
  /// **'Copy diagnostic report'**
  String get copyDiagnosticReport;

  /// No description provided for @reportCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get reportCopied;

  /// No description provided for @unableToCreateOrCopyTheReport.
  ///
  /// In en, this message translates to:
  /// **'Unable to create or copy the report. Try again.'**
  String get unableToCreateOrCopyTheReport;

  /// No description provided for @theReportIncludesRecentDiagnosticsWithSensitive.
  ///
  /// In en, this message translates to:
  /// **'Reports include redacted diagnostics. Leave out account details, passwords, and personal information.'**
  String get theReportIncludesRecentDiagnosticsWithSensitive;

  /// No description provided for @stepsToReproduce.
  ///
  /// In en, this message translates to:
  /// **'Steps to reproduce'**
  String get stepsToReproduce;

  /// No description provided for @expectedResult.
  ///
  /// In en, this message translates to:
  /// **'Expected result'**
  String get expectedResult;

  /// No description provided for @actualResult.
  ///
  /// In en, this message translates to:
  /// **'Actual result'**
  String get actualResult;

  /// No description provided for @previewReport.
  ///
  /// In en, this message translates to:
  /// **'Preview report'**
  String get previewReport;

  /// No description provided for @loginDetectionIsUnavailableGoBackAnd.
  ///
  /// In en, this message translates to:
  /// **'Login detection is unavailable. Go back and reopen the login page.'**
  String get loginDetectionIsUnavailableGoBackAnd;

  /// No description provided for @diagnosticsCouldNotLoadRestartTheApp.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load diagnostics. Restart the app.'**
  String get diagnosticsCouldNotLoadRestartTheApp;

  /// No description provided for @unableToConfirmDiagnosticSettingsCloseAnd.
  ///
  /// In en, this message translates to:
  /// **'Setting unconfirmed. Reopen the sign-in page.'**
  String get unableToConfirmDiagnosticSettingsCloseAnd;

  /// No description provided for @unableToEnableDiagnosticsCollectionHasBeen.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start diagnostics. Try again.'**
  String get unableToEnableDiagnosticsCollectionHasBeen;

  /// No description provided for @loginRequests0.
  ///
  /// In en, this message translates to:
  /// **'Login requests: {value0}\n'**
  String loginRequests0(String value0);

  /// No description provided for @loginHttpStatus0.
  ///
  /// In en, this message translates to:
  /// **'Login HTTP status: {value0}\n'**
  String loginHttpStatus0(String value0);

  /// No description provided for @notRecorded.
  ///
  /// In en, this message translates to:
  /// **'Not recorded'**
  String get notRecorded;

  /// No description provided for @weiboResponseCode0.
  ///
  /// In en, this message translates to:
  /// **'Weibo response code: {value0}\n'**
  String weiboResponseCode0(String value0);

  /// No description provided for @verificationStage0.
  ///
  /// In en, this message translates to:
  /// **'Verification stage: {value0}\n'**
  String verificationStage0(String value0);

  /// No description provided for @pageRedirect0.
  ///
  /// In en, this message translates to:
  /// **'Page redirect: {value0}'**
  String pageRedirect0(String value0);

  /// No description provided for @noFailureRecorded.
  ///
  /// In en, this message translates to:
  /// **'No failure recorded'**
  String get noFailureRecorded;

  /// No description provided for @desktopLoginSavedMobileLoginHasNot.
  ///
  /// In en, this message translates to:
  /// **'Web sign-in complete. Continue verification.'**
  String get desktopLoginSavedMobileLoginHasNot;

  /// No description provided for @completeLoginOnTheDesktopWeiboWebsite.
  ///
  /// In en, this message translates to:
  /// **'Sign in on the web page.'**
  String get completeLoginOnTheDesktopWeiboWebsite;

  /// No description provided for @logInOnTheWebsiteThisPage.
  ///
  /// In en, this message translates to:
  /// **'Sign in on the website. This page closes automatically when login succeeds.'**
  String get logInOnTheWebsiteThisPage;

  /// No description provided for @verifyingLogin.
  ///
  /// In en, this message translates to:
  /// **'Verifying login...'**
  String get verifyingLogin;

  /// No description provided for @loggedInSavingYourSession.
  ///
  /// In en, this message translates to:
  /// **'Saving your login...'**
  String get loggedInSavingYourSession;

  /// No description provided for @loginVerifiedButItCouldNotBe.
  ///
  /// In en, this message translates to:
  /// **'Login verified, but it could not be saved securely. Retrying...'**
  String get loginVerifiedButItCouldNotBe;

  /// No description provided for @unableToVerifyLoginCheckYourConnection.
  ///
  /// In en, this message translates to:
  /// **'Unable to verify login. Check your connection.'**
  String get unableToVerifyLoginCheckYourConnection;

  /// No description provided for @loggedInSuccessfully.
  ///
  /// In en, this message translates to:
  /// **'Logged in successfully'**
  String get loggedInSuccessfully;

  /// No description provided for @unableToLoadTheLoginPageReturn.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the sign-in page. Try again.'**
  String get unableToLoadTheLoginPageReturn;

  /// No description provided for @unableToLoadTheLoginPageHttp.
  ///
  /// In en, this message translates to:
  /// **'Unable to load the login page (HTTP {statusCode}). Return to Weibo and try again.'**
  String unableToLoadTheLoginPageHttp(String statusCode);

  /// No description provided for @logInToWeibo2.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Weibo'**
  String get logInToWeibo2;

  /// No description provided for @desktopWeiboLogin.
  ///
  /// In en, this message translates to:
  /// **'Web sign-in'**
  String get desktopWeiboLogin;

  /// No description provided for @reloadPage.
  ///
  /// In en, this message translates to:
  /// **'Reload page'**
  String get reloadPage;

  /// No description provided for @useTheSameAccountAsYourMobile.
  ///
  /// In en, this message translates to:
  /// **'Sign in with the same Weibo account.'**
  String get useTheSameAccountAsYourMobile;

  /// No description provided for @loginDiagnostics0.
  ///
  /// In en, this message translates to:
  /// **'Login diagnostics ({value0})'**
  String loginDiagnostics0(String value0);

  /// No description provided for @offByDefault.
  ///
  /// In en, this message translates to:
  /// **'Off by default'**
  String get offByDefault;

  /// No description provided for @messageOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get messageOn;

  /// No description provided for @unconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Unconfirmed'**
  String get unconfirmed;

  /// No description provided for @recordLoginDiagnosticsTemporarily.
  ///
  /// In en, this message translates to:
  /// **'Record login diagnostics temporarily'**
  String get recordLoginDiagnosticsTemporarily;

  /// No description provided for @alsoWritesToTheFlutterDebugConsole.
  ///
  /// In en, this message translates to:
  /// **'Also writes to the Flutter debug console. Records status codes and verification stages only, never accounts, passwords, cookies, or response bodies.'**
  String get alsoWritesToTheFlutterDebugConsole;

  /// No description provided for @closeAndReopenTheLoginPageTo.
  ///
  /// In en, this message translates to:
  /// **'Reopen the sign-in page to confirm recording stopped.'**
  String get closeAndReopenTheLoginPageTo;

  /// No description provided for @loginDiagnosticsCopiedWithoutAccountInformation.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get loginDiagnosticsCopiedWithoutAccountInformation;

  /// No description provided for @copyDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Copy diagnostics'**
  String get copyDiagnostics;

  /// No description provided for @verifyMobileLogin.
  ///
  /// In en, this message translates to:
  /// **'Continue verification'**
  String get verifyMobileLogin;

  /// No description provided for @desktopLoginSaved0.
  ///
  /// In en, this message translates to:
  /// **'Web sign-in complete. {value0}'**
  String desktopLoginSaved0(String value0);

  /// No description provided for @verifyMobileSession.
  ///
  /// In en, this message translates to:
  /// **'Verify login'**
  String get verifyMobileSession;

  /// No description provided for @returnToWeiboAndRetry.
  ///
  /// In en, this message translates to:
  /// **'Return to Weibo and retry'**
  String get returnToWeiboAndRetry;

  /// No description provided for @useDesktopLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in on the web'**
  String get useDesktopLogin;

  /// No description provided for @mobileWeibo.
  ///
  /// In en, this message translates to:
  /// **'Mobile Weibo'**
  String get mobileWeibo;

  /// No description provided for @desktopWeibo.
  ///
  /// In en, this message translates to:
  /// **'Desktop Weibo'**
  String get desktopWeibo;

  /// No description provided for @unableToRestoreWebviewCookiesYourSaved.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t restore your login. Your login details are saved.'**
  String get unableToRestoreWebviewCookiesYourSaved;

  /// No description provided for @readingTheAppSSavedWebSession.
  ///
  /// In en, this message translates to:
  /// **'Reading saved login...'**
  String get readingTheAppSSavedWebSession;

  /// No description provided for @preparingWebSession.
  ///
  /// In en, this message translates to:
  /// **'Opening sign-in...'**
  String get preparingWebSession;

  /// No description provided for @sessionLoadedButCouldNotBeSaved.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your login. Try again.'**
  String get sessionLoadedButCouldNotBeSaved;

  /// No description provided for @sessionSavedSecurelyLoginStillNeedsTo.
  ///
  /// In en, this message translates to:
  /// **'Login saved securely. Verification pending.'**
  String get sessionSavedSecurelyLoginStillNeedsTo;

  /// No description provided for @noSavedSessionPleaseLogInFirst.
  ///
  /// In en, this message translates to:
  /// **'Sign in first.'**
  String get noSavedSessionPleaseLogInFirst;

  /// No description provided for @unableToReadYourSavedLoginIt.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read saved login. It is retained. Retry.'**
  String get unableToReadYourSavedLoginIt;

  /// No description provided for @updatingTheWebSessionReturnToThe.
  ///
  /// In en, this message translates to:
  /// **'Updating your login. Try again shortly.'**
  String get updatingTheWebSessionReturnToThe;

  /// No description provided for @noSaved0SessionOpenTheLogin.
  ///
  /// In en, this message translates to:
  /// **'No saved {value0} session. Open the login page first.'**
  String noSaved0SessionOpenTheLogin(String value0);

  /// No description provided for @clearingWebSession.
  ///
  /// In en, this message translates to:
  /// **'Clearing login details...'**
  String get clearingWebSession;

  /// No description provided for @unableToClearWebSessionTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clear your login. Try again.'**
  String get unableToClearWebSessionTryAgain;

  /// No description provided for @unableToFullyClearTheSessionTry.
  ///
  /// In en, this message translates to:
  /// **'Some login details remain. Try again.'**
  String get unableToFullyClearTheSessionTry;

  /// No description provided for @sessionClearedReopenTheWeiboWebsite.
  ///
  /// In en, this message translates to:
  /// **'Login cleared. Reopen Weibo.'**
  String get sessionClearedReopenTheWeiboWebsite;

  /// No description provided for @unableToClearWebSessionTryAgain2.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clear your login. Try again.'**
  String get unableToClearWebSessionTryAgain2;

  /// No description provided for @unableToStartAGuestSessionTry.
  ///
  /// In en, this message translates to:
  /// **'Guest access is unavailable. Try again or sign in.'**
  String get unableToStartAGuestSessionTry;

  /// No description provided for @thisAddressIsOutsideTheCurrentWeibo.
  ///
  /// In en, this message translates to:
  /// **'Can\'t open this link.'**
  String get thisAddressIsOutsideTheCurrentWeibo;

  /// No description provided for @unableToReadYourSavedLoginTry.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read your login. Try again.'**
  String get unableToReadYourSavedLoginTry;

  /// No description provided for @requestTimedOutCheckYourConnectionAnd.
  ///
  /// In en, this message translates to:
  /// **'Request timed out. Check your connection and try again.'**
  String get requestTimedOutCheckYourConnectionAnd;

  /// No description provided for @unableToConnectToWeiboCheckYour.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect to Weibo. Check your connection and try again.'**
  String get unableToConnectToWeiboCheckYour;

  /// No description provided for @networkRequestFailedTryAgainOrCheck.
  ///
  /// In en, this message translates to:
  /// **'Network error. Try again.'**
  String get networkRequestFailedTryAgainOrCheck;

  /// No description provided for @actionsCannotBeSubmittedToThisAddress.
  ///
  /// In en, this message translates to:
  /// **'This action isn\'t supported on this page.'**
  String get actionsCannotBeSubmittedToThisAddress;

  /// No description provided for @yourLoginHasChangedTryAgain2.
  ///
  /// In en, this message translates to:
  /// **'Your login changed. Try again.'**
  String get yourLoginHasChangedTryAgain2;

  /// No description provided for @yourLoginHasChangedRefreshToCheck2.
  ///
  /// In en, this message translates to:
  /// **'Your login changed. Refresh to check the result.'**
  String get yourLoginHasChangedRefreshToCheck2;

  /// No description provided for @unableToConfirmTheResultRefreshBefore.
  ///
  /// In en, this message translates to:
  /// **'Unable to confirm the result. Refresh before trying again to avoid sending twice.'**
  String get unableToConfirmTheResultRefreshBefore;

  /// No description provided for @unableToConnectToWeiboTheAction.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect to Weibo. The action was not sent.'**
  String get unableToConnectToWeiboTheAction;

  /// No description provided for @http0NoContentReturnedCheckYour.
  ///
  /// In en, this message translates to:
  /// **'HTTP {statusCode}: No content returned. Check your login or try again later.'**
  String http0NoContentReturnedCheckYour(String statusCode);

  /// No description provided for @unexpectedResponseFormatExpectedAJsonObject.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the content. Try again.'**
  String get unexpectedResponseFormatExpectedAJsonObject;

  /// No description provided for @aWebpageWasReturnedOpenTheLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in again or complete verification.'**
  String get aWebpageWasReturnedOpenTheLogin;

  /// No description provided for @noLoginRequestRecorded.
  ///
  /// In en, this message translates to:
  /// **'No login request recorded.'**
  String get noLoginRequestRecorded;

  /// No description provided for @loginRequestSentWaitingForWeibo.
  ///
  /// In en, this message translates to:
  /// **'Login request sent. Waiting for Weibo.'**
  String get loginRequestSentWaitingForWeibo;

  /// No description provided for @readingWeiboLoginConfiguration.
  ///
  /// In en, this message translates to:
  /// **'Reading Weibo login configuration.'**
  String get readingWeiboLoginConfiguration;

  /// No description provided for @noValidResponseReceivedTheRequestMay.
  ///
  /// In en, this message translates to:
  /// **'Connection failed. Try again.'**
  String get noValidResponseReceivedTheRequestMay;

  /// No description provided for @weiboLoginConfigurationReceived.
  ///
  /// In en, this message translates to:
  /// **'Weibo login configuration received.'**
  String get weiboLoginConfigurationReceived;

  /// No description provided for @unableToConfirmWeiboLoginConfiguration.
  ///
  /// In en, this message translates to:
  /// **'Unable to confirm Weibo login configuration.'**
  String get unableToConfirmWeiboLoginConfiguration;

  /// No description provided for @weiboRequiresAdditionalVerificationLoginIsNot.
  ///
  /// In en, this message translates to:
  /// **'Weibo requires additional verification. Login is not complete.'**
  String get weiboRequiresAdditionalVerificationLoginIsNot;

  /// No description provided for @redirectReceivedWaitingToReturnToWeibo.
  ///
  /// In en, this message translates to:
  /// **'Verifying your login...'**
  String get redirectReceivedWaitingToReturnToWeibo;

  /// No description provided for @loginIsNotCompleteCheckTheResponse.
  ///
  /// In en, this message translates to:
  /// **'Sign-in incomplete. Try again.'**
  String get loginIsNotCompleteCheckTheResponse;

  /// No description provided for @unableToRestoreLogin.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t restore your login.'**
  String get unableToRestoreLogin;

  /// No description provided for @loginIdentityNotVerified.
  ///
  /// In en, this message translates to:
  /// **'Login identity not verified.'**
  String get loginIdentityNotVerified;

  /// No description provided for @unexpectedLoginResponseFormat.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t verify your login. Try again.'**
  String get unexpectedLoginResponseFormat;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @appLanguage.
  ///
  /// In en, this message translates to:
  /// **'App language'**
  String get appLanguage;

  /// No description provided for @languageChinese.
  ///
  /// In en, this message translates to:
  /// **'简体中文'**
  String get languageChinese;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @couldNotSaveLanguagePreferencePleaseTry.
  ///
  /// In en, this message translates to:
  /// **'Could not save language preference. Please try again.'**
  String get couldNotSaveLanguagePreferencePleaseTry;

  /// No description provided for @labelWithValue.
  ///
  /// In en, this message translates to:
  /// **'{value0} {value1}'**
  String labelWithValue(String value0, String value1);

  /// No description provided for @deleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get deleted;

  /// No description provided for @noCommentsYet.
  ///
  /// In en, this message translates to:
  /// **'No comments yet'**
  String get noCommentsYet;

  /// No description provided for @noRepostsYet.
  ///
  /// In en, this message translates to:
  /// **'No reposts yet'**
  String get noRepostsYet;

  /// No description provided for @noLikesYet.
  ///
  /// In en, this message translates to:
  /// **'No likes yet'**
  String get noLikesYet;

  /// No description provided for @viewHighResolutionImage.
  ///
  /// In en, this message translates to:
  /// **'View high-resolution image'**
  String get viewHighResolutionImage;

  /// No description provided for @justNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get justNow;

  /// No description provided for @message0minago.
  ///
  /// In en, this message translates to:
  /// **'{value0, plural, =1{1 min ago} other{{value0} min ago}}'**
  String message0minago(int value0);

  /// No description provided for @message0hrago.
  ///
  /// In en, this message translates to:
  /// **'{value0, plural, =1{1 hr ago} other{{value0} hr ago}}'**
  String message0hrago(int value0);

  /// No description provided for @message0daysago.
  ///
  /// In en, this message translates to:
  /// **'{value0, plural, =1{1 day ago} other{{value0} days ago}}'**
  String message0daysago(int value0);

  /// No description provided for @writeSomething.
  ///
  /// In en, this message translates to:
  /// **'Write something...'**
  String get writeSomething;

  /// No description provided for @yesterday0.
  ///
  /// In en, this message translates to:
  /// **'Yesterday {value0}'**
  String yesterday0(String value0);

  /// No description provided for @twoDaysAgo0.
  ///
  /// In en, this message translates to:
  /// **'Two days ago {value0}'**
  String twoDaysAgo0(String value0);

  /// No description provided for @readingHistory.
  ///
  /// In en, this message translates to:
  /// **'Reading history'**
  String get readingHistory;

  /// No description provided for @noReadingHistory.
  ///
  /// In en, this message translates to:
  /// **'No reading history yet'**
  String get noReadingHistory;

  /// No description provided for @clearReadingHistoryQuestion.
  ///
  /// In en, this message translates to:
  /// **'Clear reading history?'**
  String get clearReadingHistoryQuestion;

  /// No description provided for @continueTimelineGap.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get continueTimelineGap;

  /// No description provided for @timelineGapUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Posts unavailable here'**
  String get timelineGapUnavailable;

  /// No description provided for @timelineRefreshPageLimit.
  ///
  /// In en, this message translates to:
  /// **'Pages loaded per refresh'**
  String get timelineRefreshPageLimit;

  /// No description provided for @offlineStorageLimit.
  ///
  /// In en, this message translates to:
  /// **'Offline storage limit'**
  String get offlineStorageLimit;

  /// No description provided for @offlineStorageUsage.
  ///
  /// In en, this message translates to:
  /// **'{size} MB used'**
  String offlineStorageUsage(String size);

  /// No description provided for @offlineStorageMb.
  ///
  /// In en, this message translates to:
  /// **'{size} MB'**
  String offlineStorageMb(int size);

  /// No description provided for @offlineStorageOneGb.
  ///
  /// In en, this message translates to:
  /// **'1 GB'**
  String get offlineStorageOneGb;

  /// No description provided for @editPost.
  ///
  /// In en, this message translates to:
  /// **'Edit post'**
  String get editPost;

  /// No description provided for @deletePost.
  ///
  /// In en, this message translates to:
  /// **'Delete post'**
  String get deletePost;

  /// No description provided for @deletePostQuestion.
  ///
  /// In en, this message translates to:
  /// **'Delete this post?'**
  String get deletePostQuestion;

  /// No description provided for @deletePostWarning.
  ///
  /// In en, this message translates to:
  /// **'This cannot be undone.'**
  String get deletePostWarning;

  /// No description provided for @postDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get postDeleted;

  /// No description provided for @postSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get postSaved;

  /// No description provided for @ownPostOnly.
  ///
  /// In en, this message translates to:
  /// **'You can only change your own posts'**
  String get ownPostOnly;

  /// No description provided for @postEditUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This post must be edited on the Weibo website'**
  String get postEditUnavailable;

  /// No description provided for @postChangedReopenEditor.
  ///
  /// In en, this message translates to:
  /// **'This post has changed. Reopen the editor.'**
  String get postChangedReopenEditor;

  /// No description provided for @postEditNeedsDesktopSession.
  ///
  /// In en, this message translates to:
  /// **'Complete web sign-in first.'**
  String get postEditNeedsDesktopSession;

  /// No description provided for @commentOptions.
  ///
  /// In en, this message translates to:
  /// **'Comment options'**
  String get commentOptions;

  /// No description provided for @saveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveChanges;

  /// No description provided for @unlike.
  ///
  /// In en, this message translates to:
  /// **'Unlike'**
  String get unlike;

  /// No description provided for @followUser.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get followUser;

  /// No description provided for @unfollowUser.
  ///
  /// In en, this message translates to:
  /// **'Unfollow'**
  String get unfollowUser;

  /// No description provided for @unfollowUserQuestion.
  ///
  /// In en, this message translates to:
  /// **'Unfollow this account?'**
  String get unfollowUserQuestion;

  /// No description provided for @followingUser.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get followingUser;

  /// No description provided for @followStateUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not verify follow status. Refresh and try again.'**
  String get followStateUnavailable;

  /// No description provided for @followStateChanged.
  ///
  /// In en, this message translates to:
  /// **'Follow status changed. Refresh and try again.'**
  String get followStateChanged;

  /// No description provided for @followResultUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm the result. Refresh to check.'**
  String get followResultUnconfirmed;

  /// No description provided for @cannotFollowYourself.
  ///
  /// In en, this message translates to:
  /// **'You cannot follow yourself.'**
  String get cannotFollowYourself;

  /// No description provided for @newFollowers.
  ///
  /// In en, this message translates to:
  /// **'New followers'**
  String get newFollowers;

  /// No description provided for @noNewFollowers.
  ///
  /// In en, this message translates to:
  /// **'No new followers'**
  String get noNewFollowers;

  /// No description provided for @unableToLoadNewFollowers.
  ///
  /// In en, this message translates to:
  /// **'Could not load new followers. Try again.'**
  String get unableToLoadNewFollowers;

  /// No description provided for @superTopicDiscover.
  ///
  /// In en, this message translates to:
  /// **'Discover'**
  String get superTopicDiscover;

  /// No description provided for @superTopicFollowing.
  ///
  /// In en, this message translates to:
  /// **'Followed'**
  String get superTopicFollowing;

  /// No description provided for @superTopicSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search Super Topics'**
  String get superTopicSearchHint;

  /// No description provided for @superTopicEmpty.
  ///
  /// In en, this message translates to:
  /// **'No Super Topics yet'**
  String get superTopicEmpty;

  /// No description provided for @superTopicUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Super Topic unavailable'**
  String get superTopicUnavailable;

  /// No description provided for @unableToLoadSuperTopic.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load Super Topic. Try again.'**
  String get unableToLoadSuperTopic;

  /// No description provided for @superTopicNotice.
  ///
  /// In en, this message translates to:
  /// **'Notice'**
  String get superTopicNotice;

  /// No description provided for @superTopicRules.
  ///
  /// In en, this message translates to:
  /// **'Rules'**
  String get superTopicRules;

  /// No description provided for @superTopicOffline.
  ///
  /// In en, this message translates to:
  /// **'Saved copy - refresh to update'**
  String get superTopicOffline;

  /// No description provided for @superTopicCheckIn.
  ///
  /// In en, this message translates to:
  /// **'Check in'**
  String get superTopicCheckIn;

  /// No description provided for @superTopicCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'Checked in today'**
  String get superTopicCheckedIn;

  /// No description provided for @superTopicPublish.
  ///
  /// In en, this message translates to:
  /// **'Post to Super Topic'**
  String get superTopicPublish;

  /// No description provided for @superTopicActionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This action is unavailable. Refresh to check current permissions.'**
  String get superTopicActionUnavailable;

  /// No description provided for @superTopicSyncToProfile.
  ///
  /// In en, this message translates to:
  /// **'Also post to my profile'**
  String get superTopicSyncToProfile;

  /// No description provided for @superTopicUnfollowQuestion.
  ///
  /// In en, this message translates to:
  /// **'Unfollow this supertopic?'**
  String get superTopicUnfollowQuestion;

  /// No description provided for @superTopicUnfollowed.
  ///
  /// In en, this message translates to:
  /// **'Unfollowed'**
  String get superTopicUnfollowed;

  /// No description provided for @filterPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Show filtered placeholders'**
  String get filterPlaceholder;

  /// No description provided for @filterPlaceholderHelp.
  ///
  /// In en, this message translates to:
  /// **'Show placeholders to view filtered posts once.'**
  String get filterPlaceholderHelp;

  /// No description provided for @filterReposts.
  ///
  /// In en, this message translates to:
  /// **'Reposts'**
  String get filterReposts;

  /// No description provided for @filterImages.
  ///
  /// In en, this message translates to:
  /// **'With images'**
  String get filterImages;

  /// No description provided for @filterVideos.
  ///
  /// In en, this message translates to:
  /// **'With video'**
  String get filterVideos;

  /// No description provided for @filterTextOnly.
  ///
  /// In en, this message translates to:
  /// **'Text only'**
  String get filterTextOnly;

  /// No description provided for @filterAccounts.
  ///
  /// In en, this message translates to:
  /// **'Locally muted accounts'**
  String get filterAccounts;

  /// No description provided for @filterAccountsHelp.
  ///
  /// In en, this message translates to:
  /// **'Add from profile menus. Applies only in this app.'**
  String get filterAccountsHelp;

  /// No description provided for @filterMuteAccount.
  ///
  /// In en, this message translates to:
  /// **'Mute account'**
  String get filterMuteAccount;

  /// No description provided for @filterUnmuteAccount.
  ///
  /// In en, this message translates to:
  /// **'Unmute account'**
  String get filterUnmuteAccount;

  /// No description provided for @filterAccountMuted.
  ///
  /// In en, this message translates to:
  /// **'Account muted'**
  String get filterAccountMuted;

  /// No description provided for @filterAccountUnmuted.
  ///
  /// In en, this message translates to:
  /// **'Account unmuted'**
  String get filterAccountUnmuted;

  /// No description provided for @filterViewOnce.
  ///
  /// In en, this message translates to:
  /// **'View once'**
  String get filterViewOnce;

  /// No description provided for @filterAddKeyword.
  ///
  /// In en, this message translates to:
  /// **'Add keyword'**
  String get filterAddKeyword;

  /// No description provided for @filterKeywordHint.
  ///
  /// In en, this message translates to:
  /// **'Text to filter'**
  String get filterKeywordHint;

  /// No description provided for @filterSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get filterSaving;

  /// No description provided for @filterSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save. Try again.'**
  String get filterSaveFailed;

  /// No description provided for @weiboBlockedUsers.
  ///
  /// In en, this message translates to:
  /// **'Weibo blocked accounts'**
  String get weiboBlockedUsers;

  /// No description provided for @unblockUser.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get unblockUser;

  /// No description provided for @noBlockedUsers.
  ///
  /// In en, this message translates to:
  /// **'No blocked accounts'**
  String get noBlockedUsers;

  /// No description provided for @profileBlocked.
  ///
  /// In en, this message translates to:
  /// **'You blocked this account'**
  String get profileBlocked;

  /// No description provided for @profileBlockedBy.
  ///
  /// In en, this message translates to:
  /// **'This account has restricted interactions with you'**
  String get profileBlockedBy;

  /// No description provided for @filteredKeyword.
  ///
  /// In en, this message translates to:
  /// **'Filtered - {value}'**
  String filteredKeyword(String value);

  /// No description provided for @filteredAccount.
  ///
  /// In en, this message translates to:
  /// **'Muted - {value}'**
  String filteredAccount(String value);

  /// No description provided for @filteredContentType.
  ///
  /// In en, this message translates to:
  /// **'Filtered - {value}'**
  String filteredContentType(String value);

  /// No description provided for @unblockUserConfirm.
  ///
  /// In en, this message translates to:
  /// **'Unblock {value}?'**
  String unblockUserConfirm(String value);

  /// No description provided for @profileSectionMore.
  ///
  /// In en, this message translates to:
  /// **'View more'**
  String get profileSectionMore;

  /// No description provided for @profileSectionOpenWeb.
  ///
  /// In en, this message translates to:
  /// **'Open on Weibo'**
  String get profileSectionOpenWeb;

  /// No description provided for @profileSectionUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Open this section on Weibo'**
  String get profileSectionUnsupported;

  /// No description provided for @profileLikedVideos.
  ///
  /// In en, this message translates to:
  /// **'Liked videos'**
  String get profileLikedVideos;

  /// No description provided for @livePhotoLabel.
  ///
  /// In en, this message translates to:
  /// **'Live Photo'**
  String get livePhotoLabel;

  /// No description provided for @livePhotoPlaybackHint.
  ///
  /// In en, this message translates to:
  /// **'Touch and hold to play'**
  String get livePhotoPlaybackHint;

  /// No description provided for @mediaLivePhotoSaved.
  ///
  /// In en, this message translates to:
  /// **'Live Photo saved'**
  String get mediaLivePhotoSaved;

  /// No description provided for @mediaMotionPhotoSaved.
  ///
  /// In en, this message translates to:
  /// **'Motion Photo saved'**
  String get mediaMotionPhotoSaved;

  /// No description provided for @mediaPhotoPermission.
  ///
  /// In en, this message translates to:
  /// **'Allow photo access to save'**
  String get mediaPhotoPermission;

  /// No description provided for @mediaFormatUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This format can\'t be saved yet'**
  String get mediaFormatUnsupported;

  /// No description provided for @mediaTooLarge.
  ///
  /// In en, this message translates to:
  /// **'File is too large to save'**
  String get mediaTooLarge;

  /// No description provided for @mediaDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed. Try again.'**
  String get mediaDownloadFailed;

  /// No description provided for @subscriptionManage.
  ///
  /// In en, this message translates to:
  /// **'Manage subscriptions'**
  String get subscriptionManage;

  /// No description provided for @subscriptionSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search accounts'**
  String get subscriptionSearchHint;

  /// No description provided for @subscriptionIncludeSpecial.
  ///
  /// In en, this message translates to:
  /// **'Include Special Follows'**
  String get subscriptionIncludeSpecial;

  /// No description provided for @subscriptionSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save. Try again.'**
  String get subscriptionSaveFailed;

  /// No description provided for @profileViewCover.
  ///
  /// In en, this message translates to:
  /// **'View cover'**
  String get profileViewCover;

  /// No description provided for @offlineLibrary.
  ///
  /// In en, this message translates to:
  /// **'Offline saves'**
  String get offlineLibrary;

  /// No description provided for @offlineAndHistory.
  ///
  /// In en, this message translates to:
  /// **'Offline & history'**
  String get offlineAndHistory;

  /// No description provided for @offlineDownload.
  ///
  /// In en, this message translates to:
  /// **'Save offline'**
  String get offlineDownload;

  /// No description provided for @offlineDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Saved offline'**
  String get offlineDownloaded;

  /// No description provided for @offlineDownloading.
  ///
  /// In en, this message translates to:
  /// **'Saving offline'**
  String get offlineDownloading;

  /// No description provided for @offlineDownloadPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get offlineDownloadPaused;

  /// No description provided for @offlineDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save offline'**
  String get offlineDownloadFailed;

  /// No description provided for @offlineEmpty.
  ///
  /// In en, this message translates to:
  /// **'No posts saved offline'**
  String get offlineEmpty;

  /// No description provided for @offlineSearch.
  ///
  /// In en, this message translates to:
  /// **'Search offline saves'**
  String get offlineSearch;

  /// No description provided for @offlineStorageFull.
  ///
  /// In en, this message translates to:
  /// **'Remove some offline saves or raise the storage limit'**
  String get offlineStorageFull;

  /// No description provided for @offlineUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This media can\'t be saved offline'**
  String get offlineUnsupported;

  /// No description provided for @offlineClearCache.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get offlineClearCache;

  /// No description provided for @offlineKeepSaved.
  ///
  /// In en, this message translates to:
  /// **'Keeps posts and media saved offline'**
  String get offlineKeepSaved;

  /// No description provided for @offlineStorageReading.
  ///
  /// In en, this message translates to:
  /// **'Posts & profiles'**
  String get offlineStorageReading;

  /// No description provided for @offlineStorageMedia.
  ///
  /// In en, this message translates to:
  /// **'Images & videos'**
  String get offlineStorageMedia;

  /// No description provided for @offlineStorageMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get offlineStorageMessages;

  /// No description provided for @offlineStorageDownloads.
  ///
  /// In en, this message translates to:
  /// **'Media saved offline'**
  String get offlineStorageDownloads;

  /// No description provided for @offlineRemoveDownload.
  ///
  /// In en, this message translates to:
  /// **'Remove from offline saves'**
  String get offlineRemoveDownload;

  /// No description provided for @offlineSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save. Try again.'**
  String get offlineSaveFailed;

  /// No description provided for @offlineSizeMb.
  ///
  /// In en, this message translates to:
  /// **'{size} MB'**
  String offlineSizeMb(String size);

  /// No description provided for @offlineDownloadChanged.
  ///
  /// In en, this message translates to:
  /// **'Update needed'**
  String get offlineDownloadChanged;

  /// No description provided for @notificationEnable.
  ///
  /// In en, this message translates to:
  /// **'Receive system notifications'**
  String get notificationEnable;

  /// No description provided for @notificationInAppBadges.
  ///
  /// In en, this message translates to:
  /// **'In-app badges'**
  String get notificationInAppBadges;

  /// No description provided for @notificationInAppBadgesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Show unread dots and counts on the bottom bar, Messages, and Me'**
  String get notificationInAppBadgesSubtitle;

  /// No description provided for @notificationMutedChatBadge.
  ///
  /// In en, this message translates to:
  /// **'Badges for muted chats and disabled categories'**
  String get notificationMutedChatBadge;

  /// No description provided for @notificationMutedChatBadgeGray.
  ///
  /// In en, this message translates to:
  /// **'Muted gray count'**
  String get notificationMutedChatBadgeGray;

  /// No description provided for @notificationMutedChatBadgeHidden.
  ///
  /// In en, this message translates to:
  /// **'Hide row badge'**
  String get notificationMutedChatBadgeHidden;

  /// No description provided for @notificationComments.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get notificationComments;

  /// No description provided for @notificationLikes.
  ///
  /// In en, this message translates to:
  /// **'Likes'**
  String get notificationLikes;

  /// No description provided for @notificationMentions.
  ///
  /// In en, this message translates to:
  /// **'Mentions'**
  String get notificationMentions;

  /// No description provided for @notificationFollowers.
  ///
  /// In en, this message translates to:
  /// **'New followers'**
  String get notificationFollowers;

  /// No description provided for @notificationDirect.
  ///
  /// In en, this message translates to:
  /// **'Direct messages'**
  String get notificationDirect;

  /// No description provided for @notificationGroups.
  ///
  /// In en, this message translates to:
  /// **'Group chats'**
  String get notificationGroups;

  /// No description provided for @notificationWifiOnly.
  ///
  /// In en, this message translates to:
  /// **'Check on Wi-Fi only'**
  String get notificationWifiOnly;

  /// No description provided for @notificationPermissionOff.
  ///
  /// In en, this message translates to:
  /// **'System notifications are off'**
  String get notificationPermissionOff;

  /// No description provided for @notificationOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'System settings'**
  String get notificationOpenSettings;

  /// No description provided for @notificationSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save settings. Try again.'**
  String get notificationSaveFailed;

  /// No description provided for @notificationSendTest.
  ///
  /// In en, this message translates to:
  /// **'Send test notification'**
  String get notificationSendTest;

  /// No description provided for @notificationTestTitle.
  ///
  /// In en, this message translates to:
  /// **'Test notification'**
  String get notificationTestTitle;

  /// No description provided for @notificationTestSent.
  ///
  /// In en, this message translates to:
  /// **'Test notification sent'**
  String get notificationTestSent;

  /// No description provided for @notificationTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send the test notification. Try again.'**
  String get notificationTestFailed;

  /// No description provided for @notificationKeepAlive.
  ///
  /// In en, this message translates to:
  /// **'Background keep-alive'**
  String get notificationKeepAlive;

  /// No description provided for @notificationKeepAliveSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Shows a low-priority status bar notification and checks every 2-10 minutes as needed.'**
  String get notificationKeepAliveSubtitle;

  /// No description provided for @notificationQuietHours.
  ///
  /// In en, this message translates to:
  /// **'Quiet hours (01:00-08:00)'**
  String get notificationQuietHours;

  /// No description provided for @notificationAutoStart.
  ///
  /// In en, this message translates to:
  /// **'Auto-start management'**
  String get notificationAutoStart;

  /// No description provided for @notificationBackgroundNote.
  ///
  /// In en, this message translates to:
  /// **'Background checks may be delayed.'**
  String get notificationBackgroundNote;

  /// No description provided for @notificationUnreadCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unread message} other{{count} unread messages}}'**
  String notificationUnreadCount(int count);

  /// No description provided for @notificationFollowerCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new follower} other{{count} new followers}}'**
  String notificationFollowerCount(int count);

  /// No description provided for @chatPhotoUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Choose a JPG, PNG or GIF image.'**
  String get chatPhotoUnsupported;

  /// No description provided for @chatPhotoTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Images must be under 5 MB.'**
  String get chatPhotoTooLarge;

  /// No description provided for @notificationRemoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Weibo reminder display'**
  String get notificationRemoteTitle;

  /// No description provided for @notificationRemoteNote.
  ///
  /// In en, this message translates to:
  /// **'Follows Weibo settings'**
  String get notificationRemoteNote;

  /// No description provided for @notificationRemoteNumber.
  ///
  /// In en, this message translates to:
  /// **'Numbers'**
  String get notificationRemoteNumber;

  /// No description provided for @notificationRemoteDot.
  ///
  /// In en, this message translates to:
  /// **'Dot'**
  String get notificationRemoteDot;

  /// No description provided for @notificationRemoteFollowing.
  ///
  /// In en, this message translates to:
  /// **'Numbers for following / Dot for others'**
  String get notificationRemoteFollowing;

  /// No description provided for @notificationRemoteUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get notificationRemoteUnknown;

  /// No description provided for @notificationRemoteCached.
  ///
  /// In en, this message translates to:
  /// **'Saved settings - Refresh failed'**
  String get notificationRemoteCached;

  /// No description provided for @notificationRemoteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load Weibo settings'**
  String get notificationRemoteFailed;

  /// No description provided for @notificationRemoteRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh Weibo settings'**
  String get notificationRemoteRefresh;

  /// No description provided for @notificationRemoteFollowingNote.
  ///
  /// In en, this message translates to:
  /// **'Following-only counts are unavailable; a dot is shown.'**
  String get notificationRemoteFollowingNote;

  /// No description provided for @notificationRemoteUnfollow.
  ///
  /// In en, this message translates to:
  /// **'Messages from others'**
  String get notificationRemoteUnfollow;

  /// No description provided for @notificationRemoteReceive.
  ///
  /// In en, this message translates to:
  /// **'Receive'**
  String get notificationRemoteReceive;

  /// No description provided for @notificationRemoteReject.
  ///
  /// In en, this message translates to:
  /// **'Do not receive'**
  String get notificationRemoteReject;

  /// No description provided for @notificationRemotePlacement.
  ///
  /// In en, this message translates to:
  /// **'Message placement'**
  String get notificationRemotePlacement;

  /// No description provided for @notificationRemoteInbox.
  ///
  /// In en, this message translates to:
  /// **'Chat list'**
  String get notificationRemoteInbox;

  /// No description provided for @notificationRemoteSeparate.
  ///
  /// In en, this message translates to:
  /// **'Separate inbox'**
  String get notificationRemoteSeparate;

  /// No description provided for @notificationRemoteDmDisplay.
  ///
  /// In en, this message translates to:
  /// **'Message requests badge'**
  String get notificationRemoteDmDisplay;

  /// No description provided for @notificationRemoteGroupReceive.
  ///
  /// In en, this message translates to:
  /// **'Group notices'**
  String get notificationRemoteGroupReceive;

  /// No description provided for @notificationRemoteGroupDisplay.
  ///
  /// In en, this message translates to:
  /// **'Group notice display'**
  String get notificationRemoteGroupDisplay;

  /// No description provided for @notificationRemoteProtected.
  ///
  /// In en, this message translates to:
  /// **'Managed by Weibo protection mode'**
  String get notificationRemoteProtected;

  /// No description provided for @notificationLocalTitle.
  ///
  /// In en, this message translates to:
  /// **'Notification channels'**
  String get notificationLocalTitle;

  /// No description provided for @notificationRemoteLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in to view'**
  String get notificationRemoteLogin;

  /// No description provided for @notificationRemoteSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved settings'**
  String get notificationRemoteSaved;

  /// No description provided for @identityVerified.
  ///
  /// In en, this message translates to:
  /// **'Verified account'**
  String get identityVerified;

  /// No description provided for @identityInactive.
  ///
  /// In en, this message translates to:
  /// **'Inactive verification'**
  String get identityInactive;

  /// No description provided for @identityMember.
  ///
  /// In en, this message translates to:
  /// **'Member'**
  String get identityMember;

  /// No description provided for @identityVipLevel.
  ///
  /// In en, this message translates to:
  /// **'VIP {level}'**
  String identityVipLevel(int level);

  /// No description provided for @identitySvipLevel.
  ///
  /// In en, this message translates to:
  /// **'SVIP {level}'**
  String identitySvipLevel(int level);

  /// No description provided for @share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// No description provided for @shareToChat.
  ///
  /// In en, this message translates to:
  /// **'Send in Weibo'**
  String get shareToChat;

  /// No description provided for @shareCopyText.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get shareCopyText;

  /// No description provided for @feedNotInterested.
  ///
  /// In en, this message translates to:
  /// **'Not interested'**
  String get feedNotInterested;

  /// No description provided for @feedNotInterestedSaved.
  ///
  /// In en, this message translates to:
  /// **'Feedback sent'**
  String get feedNotInterestedSaved;

  /// No description provided for @feedBlock.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get feedBlock;

  /// No description provided for @feedBlockLocalHelp.
  ///
  /// In en, this message translates to:
  /// **'Applies in this app only'**
  String get feedBlockLocalHelp;

  /// No description provided for @shareCopyPostBody.
  ///
  /// In en, this message translates to:
  /// **'Copy post text'**
  String get shareCopyPostBody;

  /// No description provided for @shareCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get shareCopyLink;

  /// No description provided for @shareMore.
  ///
  /// In en, this message translates to:
  /// **'More sharing'**
  String get shareMore;

  /// No description provided for @shareCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get shareCopied;

  /// No description provided for @shareFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t share. Try again.'**
  String get shareFailed;

  /// No description provided for @shareChooseChat.
  ///
  /// In en, this message translates to:
  /// **'Choose conversation'**
  String get shareChooseChat;

  /// No description provided for @shareSendTo.
  ///
  /// In en, this message translates to:
  /// **'Send to {name}'**
  String shareSendTo(String name);

  /// No description provided for @shareSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Send unconfirmed. Check the conversation.'**
  String get shareSendFailed;

  /// No description provided for @shareImage.
  ///
  /// In en, this message translates to:
  /// **'Share image'**
  String get shareImage;

  /// No description provided for @shareVideo.
  ///
  /// In en, this message translates to:
  /// **'Share video'**
  String get shareVideo;

  /// No description provided for @shareAccountChanged.
  ///
  /// In en, this message translates to:
  /// **'Account changed. Choose the conversation again.'**
  String get shareAccountChanged;

  /// No description provided for @shareSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get shareSent;

  /// No description provided for @chatAddAttachment.
  ///
  /// In en, this message translates to:
  /// **'Add attachment'**
  String get chatAddAttachment;

  /// No description provided for @chatAttachPhoto.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get chatAttachPhoto;

  /// No description provided for @chatAttachFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get chatAttachFile;

  /// No description provided for @pinPost.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get pinPost;

  /// No description provided for @unpinPost.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get unpinPost;

  /// No description provided for @postPinSaved.
  ///
  /// In en, this message translates to:
  /// **'Post pinned'**
  String get postPinSaved;

  /// No description provided for @postPinRemoved.
  ///
  /// In en, this message translates to:
  /// **'Post unpinned'**
  String get postPinRemoved;

  /// No description provided for @postPinUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Cannot change this pin right now'**
  String get postPinUnavailable;

  /// No description provided for @postPinPublicOnly.
  ///
  /// In en, this message translates to:
  /// **'Only public posts can be pinned'**
  String get postPinPublicOnly;

  /// No description provided for @postPinNeedsDesktop.
  ///
  /// In en, this message translates to:
  /// **'Sign in again to change pinned posts'**
  String get postPinNeedsDesktop;

  /// No description provided for @postPinUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Pin change unconfirmed. Refresh to check.'**
  String get postPinUnconfirmed;

  /// No description provided for @backgroundCheckLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest background check'**
  String get backgroundCheckLatest;

  /// No description provided for @backgroundCheckLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get backgroundCheckLoading;

  /// No description provided for @backgroundCheckEmpty.
  ///
  /// In en, this message translates to:
  /// **'No checks yet'**
  String get backgroundCheckEmpty;

  /// No description provided for @backgroundCheckUnavailable.
  ///
  /// In en, this message translates to:
  /// **'History unavailable'**
  String get backgroundCheckUnavailable;

  /// No description provided for @backgroundCheckRunning.
  ///
  /// In en, this message translates to:
  /// **'Checking'**
  String get backgroundCheckRunning;

  /// No description provided for @backgroundCheckIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Incomplete'**
  String get backgroundCheckIncomplete;

  /// No description provided for @backgroundCheckChecked.
  ///
  /// In en, this message translates to:
  /// **'Checked'**
  String get backgroundCheckChecked;

  /// No description provided for @backgroundCheckSkipped.
  ///
  /// In en, this message translates to:
  /// **'Skipped'**
  String get backgroundCheckSkipped;

  /// No description provided for @backgroundCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get backgroundCheckFailed;

  /// No description provided for @backgroundCheckTimedOut.
  ///
  /// In en, this message translates to:
  /// **'Timed out'**
  String get backgroundCheckTimedOut;

  /// No description provided for @backgroundCheckCancelled.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get backgroundCheckCancelled;

  /// No description provided for @backgroundCheckDisabled.
  ///
  /// In en, this message translates to:
  /// **'Notifications disabled'**
  String get backgroundCheckDisabled;

  /// No description provided for @backgroundCheckSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Logged out'**
  String get backgroundCheckSignedOut;

  /// No description provided for @backgroundCheckNoCategories.
  ///
  /// In en, this message translates to:
  /// **'No notification types selected'**
  String get backgroundCheckNoCategories;

  /// No description provided for @backgroundCheckWifiRequired.
  ///
  /// In en, this message translates to:
  /// **'Waiting for Wi-Fi'**
  String get backgroundCheckWifiRequired;

  /// No description provided for @backgroundCheckBusy.
  ///
  /// In en, this message translates to:
  /// **'Already checking'**
  String get backgroundCheckBusy;

  /// No description provided for @backgroundCheckForeground.
  ///
  /// In en, this message translates to:
  /// **'App in use'**
  String get backgroundCheckForeground;

  /// No description provided for @backgroundCheckSessionChanged.
  ///
  /// In en, this message translates to:
  /// **'Account or settings changed'**
  String get backgroundCheckSessionChanged;

  /// No description provided for @backgroundCheckSessionExpired.
  ///
  /// In en, this message translates to:
  /// **'Sign in again'**
  String get backgroundCheckSessionExpired;

  /// No description provided for @backgroundCheckNoData.
  ///
  /// In en, this message translates to:
  /// **'No usable data'**
  String get backgroundCheckNoData;

  /// No description provided for @backgroundCheckNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network error'**
  String get backgroundCheckNetwork;

  /// No description provided for @backgroundCheckServiceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Service unavailable'**
  String get backgroundCheckServiceUnavailable;

  /// No description provided for @backgroundCheckPermissionOff.
  ///
  /// In en, this message translates to:
  /// **'System notifications off'**
  String get backgroundCheckPermissionOff;

  /// No description provided for @backgroundCheckDeliveryFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send notifications'**
  String get backgroundCheckDeliveryFailed;

  /// No description provided for @backgroundCheckQuietHours.
  ///
  /// In en, this message translates to:
  /// **'Quiet hours'**
  String get backgroundCheckQuietHours;

  /// No description provided for @backgroundCheckRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests'**
  String get backgroundCheckRateLimited;

  /// No description provided for @backgroundCheckSkippedQuietHours.
  ///
  /// In en, this message translates to:
  /// **'Skipped during quiet hours'**
  String get backgroundCheckSkippedQuietHours;

  /// No description provided for @backgroundCheckSkippedRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Paused due to frequent requests'**
  String get backgroundCheckSkippedRateLimited;

  /// No description provided for @backgroundCheckDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Background check diagnostics'**
  String get backgroundCheckDiagnostics;

  /// No description provided for @backgroundCheckKeepAliveRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get backgroundCheckKeepAliveRunning;

  /// No description provided for @backgroundCheckNextAt.
  ///
  /// In en, this message translates to:
  /// **'Next check: {time}'**
  String backgroundCheckNextAt(String time);

  /// No description provided for @backgroundCheckLastAt.
  ///
  /// In en, this message translates to:
  /// **'Last check: {time}'**
  String backgroundCheckLastAt(String time);

  /// No description provided for @backgroundCheckLastTrigger.
  ///
  /// In en, this message translates to:
  /// **'Last trigger: {trigger}'**
  String backgroundCheckLastTrigger(String trigger);

  /// No description provided for @backgroundCheckTriggerAlarm.
  ///
  /// In en, this message translates to:
  /// **'Scheduled check'**
  String get backgroundCheckTriggerAlarm;

  /// No description provided for @backgroundCheckTriggerUnlock.
  ///
  /// In en, this message translates to:
  /// **'Screen unlock'**
  String get backgroundCheckTriggerUnlock;

  /// No description provided for @backgroundCheckTriggerNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network reconnect'**
  String get backgroundCheckTriggerNetwork;

  /// No description provided for @backgroundCheckRateLimitUntil.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Checks resume at {time}.'**
  String backgroundCheckRateLimitUntil(String time);

  /// No description provided for @backgroundCheckNetworkRetryAt.
  ///
  /// In en, this message translates to:
  /// **'Network error. Checks resume at {time}.'**
  String backgroundCheckNetworkRetryAt(String time);

  /// No description provided for @backgroundCheckNotificationTip.
  ///
  /// In en, this message translates to:
  /// **'You can collapse or hide the background check notification using its channel settings.'**
  String get backgroundCheckNotificationTip;

  /// No description provided for @backgroundCheckNow.
  ///
  /// In en, this message translates to:
  /// **'Check now'**
  String get backgroundCheckNow;

  /// No description provided for @backgroundCheckManualFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t complete the check. Try again.'**
  String get backgroundCheckManualFailed;

  /// No description provided for @backgroundCheckRecentHistory.
  ///
  /// In en, this message translates to:
  /// **'Recent checks'**
  String get backgroundCheckRecentHistory;

  /// No description provided for @backgroundCheckSubmitted.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 notification sent} other{{count} notifications sent}}'**
  String backgroundCheckSubmitted(int count);

  /// No description provided for @backgroundCheckReport.
  ///
  /// In en, this message translates to:
  /// **'Background checks ({count}):'**
  String backgroundCheckReport(int count);

  /// No description provided for @manageFavoriteTags.
  ///
  /// In en, this message translates to:
  /// **'Manage tags'**
  String get manageFavoriteTags;

  /// No description provided for @editFavoriteTags.
  ///
  /// In en, this message translates to:
  /// **'Edit tags'**
  String get editFavoriteTags;

  /// No description provided for @favoriteTagCreate.
  ///
  /// In en, this message translates to:
  /// **'New tag'**
  String get favoriteTagCreate;

  /// No description provided for @favoriteTagChooseBookmark.
  ///
  /// In en, this message translates to:
  /// **'Choose a bookmark for the new tag'**
  String get favoriteTagChooseBookmark;

  /// No description provided for @favoriteTagRename.
  ///
  /// In en, this message translates to:
  /// **'Rename tag'**
  String get favoriteTagRename;

  /// No description provided for @favoriteTagDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete tag'**
  String get favoriteTagDelete;

  /// No description provided for @favoriteTagDeleteEffect.
  ///
  /// In en, this message translates to:
  /// **'This removes the tag from every post that uses it. The posts stay bookmarked.'**
  String get favoriteTagDeleteEffect;

  /// No description provided for @favoriteTagName.
  ///
  /// In en, this message translates to:
  /// **'Tag name'**
  String get favoriteTagName;

  /// No description provided for @favoriteTagNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a tag name.'**
  String get favoriteTagNameRequired;

  /// No description provided for @favoriteTagNameTooLong.
  ///
  /// In en, this message translates to:
  /// **'Up to 12 Chinese characters or 24 letters/numbers'**
  String get favoriteTagNameTooLong;

  /// No description provided for @favoriteTagNameCharacters.
  ///
  /// In en, this message translates to:
  /// **'Use Chinese characters, English letters, numbers, underscores, or colons.'**
  String get favoriteTagNameCharacters;

  /// No description provided for @favoriteTagDuplicate.
  ///
  /// In en, this message translates to:
  /// **'This tag already exists.'**
  String get favoriteTagDuplicate;

  /// No description provided for @favoriteTagLimit.
  ///
  /// In en, this message translates to:
  /// **'Choose up to two tags per bookmark.'**
  String get favoriteTagLimit;

  /// No description provided for @favoriteTagWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save tags. Try again.'**
  String get favoriteTagWriteFailed;

  /// No description provided for @favoriteTagAssignmentUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this post\'s tags. Refresh and try again.'**
  String get favoriteTagAssignmentUnavailable;

  /// No description provided for @favoriteTags.
  ///
  /// In en, this message translates to:
  /// **'Bookmark tags'**
  String get favoriteTags;

  /// No description provided for @allFavorites.
  ///
  /// In en, this message translates to:
  /// **'All bookmarks'**
  String get allFavorites;

  /// No description provided for @untaggedFavorites.
  ///
  /// In en, this message translates to:
  /// **'Untagged'**
  String get untaggedFavorites;

  /// No description provided for @favoriteTagsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load tags'**
  String get favoriteTagsUnavailable;

  /// No description provided for @emptyFavoriteTag.
  ///
  /// In en, this message translates to:
  /// **'No bookmarks'**
  String get emptyFavoriteTag;

  /// No description provided for @returnToReading.
  ///
  /// In en, this message translates to:
  /// **'Back to reading'**
  String get returnToReading;

  /// No description provided for @profileContinueReading.
  ///
  /// In en, this message translates to:
  /// **'Continue reading'**
  String get profileContinueReading;

  /// No description provided for @profileRecordReading.
  ///
  /// In en, this message translates to:
  /// **'Remember reading position'**
  String get profileRecordReading;

  /// No description provided for @profileShowReading.
  ///
  /// In en, this message translates to:
  /// **'Show resume button'**
  String get profileShowReading;

  /// No description provided for @readingPositionSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save reading position'**
  String get readingPositionSaveFailed;

  /// No description provided for @mediaLivePhotoShareHint.
  ///
  /// In en, this message translates to:
  /// **'Requires a compatible receiving app'**
  String get mediaLivePhotoShareHint;

  /// No description provided for @composerMotionPhotoAddedAsStill.
  ///
  /// In en, this message translates to:
  /// **'Added as a still photo'**
  String get composerMotionPhotoAddedAsStill;

  /// No description provided for @composerLivePhotoEditWarning.
  ///
  /// In en, this message translates to:
  /// **'Editing may affect Live Photo playback.'**
  String get composerLivePhotoEditWarning;

  /// No description provided for @composerDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard your changes?'**
  String get composerDiscardTitle;

  /// No description provided for @composerKeepEditing.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get composerKeepEditing;

  /// No description provided for @composerDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get composerDiscard;

  /// No description provided for @composerPublicWarning.
  ///
  /// In en, this message translates to:
  /// **'Anyone can see this post after you publish it.'**
  String get composerPublicWarning;

  /// No description provided for @settingsBackgroundBlur.
  ///
  /// In en, this message translates to:
  /// **'Blur app switcher preview'**
  String get settingsBackgroundBlur;

  /// No description provided for @pureBlackAppearance.
  ///
  /// In en, this message translates to:
  /// **'Pure black (AMOLED)'**
  String get pureBlackAppearance;

  /// No description provided for @signInAgain.
  ///
  /// In en, this message translates to:
  /// **'Sign in again'**
  String get signInAgain;

  /// No description provided for @imageViewerPage.
  ///
  /// In en, this message translates to:
  /// **'{index} / {total}'**
  String imageViewerPage(int index, int total);

  /// No description provided for @shareLongImage.
  ///
  /// In en, this message translates to:
  /// **'Long image'**
  String get shareLongImage;

  /// No description provided for @posterBackground.
  ///
  /// In en, this message translates to:
  /// **'Background'**
  String get posterBackground;

  /// No description provided for @posterWhite.
  ///
  /// In en, this message translates to:
  /// **'White'**
  String get posterWhite;

  /// No description provided for @posterPaper.
  ///
  /// In en, this message translates to:
  /// **'Warm paper'**
  String get posterPaper;

  /// No description provided for @posterGray.
  ///
  /// In en, this message translates to:
  /// **'Soft gray'**
  String get posterGray;

  /// No description provided for @posterDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get posterDark;

  /// No description provided for @posterStackImages.
  ///
  /// In en, this message translates to:
  /// **'Stack multiple images'**
  String get posterStackImages;

  /// No description provided for @posterShowImages.
  ///
  /// In en, this message translates to:
  /// **'Show images'**
  String get posterShowImages;

  /// No description provided for @posterCounts.
  ///
  /// In en, this message translates to:
  /// **'Repost, comment and like counts'**
  String get posterCounts;

  /// No description provided for @posterIncludeHotComments.
  ///
  /// In en, this message translates to:
  /// **'Include top comments'**
  String get posterIncludeHotComments;

  /// No description provided for @posterHotComments.
  ///
  /// In en, this message translates to:
  /// **'Top comments'**
  String get posterHotComments;

  /// No description provided for @posterHotCommentsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No top comments'**
  String get posterHotCommentsEmpty;

  /// No description provided for @posterHotCommentsFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load top comments'**
  String get posterHotCommentsFailed;

  /// No description provided for @posterQr.
  ///
  /// In en, this message translates to:
  /// **'Original post QR code'**
  String get posterQr;

  /// No description provided for @posterScan.
  ///
  /// In en, this message translates to:
  /// **'Scan to view post'**
  String get posterScan;

  /// No description provided for @posterSave.
  ///
  /// In en, this message translates to:
  /// **'Save to photos'**
  String get posterSave;

  /// No description provided for @posterSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get posterSaved;

  /// No description provided for @posterShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t share. Try again.'**
  String get posterShareFailed;

  /// No description provided for @posterClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get posterClose;

  /// No description provided for @shareLivePhoto.
  ///
  /// In en, this message translates to:
  /// **'Share Live Photo'**
  String get shareLivePhoto;

  /// No description provided for @shareStillImageOnly.
  ///
  /// In en, this message translates to:
  /// **'Share still image only'**
  String get shareStillImageOnly;

  /// No description provided for @shareLivePhotoFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t share Live Photo'**
  String get shareLivePhotoFailed;

  /// No description provided for @postActionInProgress.
  ///
  /// In en, this message translates to:
  /// **'Working...'**
  String get postActionInProgress;

  /// No description provided for @notificationBatteryRestrictions.
  ///
  /// In en, this message translates to:
  /// **'Background battery restrictions'**
  String get notificationBatteryRestrictions;

  /// No description provided for @notificationBatteryUnrestricted.
  ///
  /// In en, this message translates to:
  /// **'Unrestricted'**
  String get notificationBatteryUnrestricted;

  /// No description provided for @notificationBatteryRestricted.
  ///
  /// In en, this message translates to:
  /// **'Battery restricted'**
  String get notificationBatteryRestricted;

  /// No description provided for @backgroundCheckNoNewAlerts.
  ///
  /// In en, this message translates to:
  /// **'No new alerts'**
  String get backgroundCheckNoNewAlerts;

  /// No description provided for @backgroundCheckSkippedWifi.
  ///
  /// In en, this message translates to:
  /// **'Skipped without Wi-Fi'**
  String get backgroundCheckSkippedWifi;

  /// No description provided for @backgroundCheckSkippedForeground.
  ///
  /// In en, this message translates to:
  /// **'Skipped while app in use'**
  String get backgroundCheckSkippedForeground;

  /// No description provided for @officialSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Official account and privacy'**
  String get officialSettingsTitle;

  /// No description provided for @officialSettingsReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Synced from Weibo. View only.'**
  String get officialSettingsReadOnly;

  /// No description provided for @officialSettingsSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to view these settings.'**
  String get officialSettingsSignIn;

  /// No description provided for @officialSettingsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sync. Try again.'**
  String get officialSettingsUnavailable;

  /// No description provided for @officialSettingsCached.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh. Showing saved settings.'**
  String get officialSettingsCached;

  /// No description provided for @officialSettingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved settings'**
  String get officialSettingsSaved;

  /// No description provided for @officialSettingsLastSync.
  ///
  /// In en, this message translates to:
  /// **'Last synced'**
  String get officialSettingsLastSync;

  /// No description provided for @officialSettingsSyncTime.
  ///
  /// In en, this message translates to:
  /// **'{date} {time}'**
  String officialSettingsSyncTime(String date, String time);

  /// No description provided for @officialSettingsProfile.
  ///
  /// In en, this message translates to:
  /// **'Basic profile'**
  String get officialSettingsProfile;

  /// No description provided for @officialSettingsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy and comments'**
  String get officialSettingsPrivacy;

  /// No description provided for @officialSettingsWatermarks.
  ///
  /// In en, this message translates to:
  /// **'Post watermarks'**
  String get officialSettingsWatermarks;

  /// No description provided for @officialSettingsNickname.
  ///
  /// In en, this message translates to:
  /// **'Nickname'**
  String get officialSettingsNickname;

  /// No description provided for @officialSettingsBio.
  ///
  /// In en, this message translates to:
  /// **'Bio'**
  String get officialSettingsBio;

  /// No description provided for @officialSettingsGender.
  ///
  /// In en, this message translates to:
  /// **'Gender'**
  String get officialSettingsGender;

  /// No description provided for @officialSettingsLocation.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get officialSettingsLocation;

  /// No description provided for @officialSettingsHistory.
  ///
  /// In en, this message translates to:
  /// **'Post visibility period'**
  String get officialSettingsHistory;

  /// No description provided for @officialSettingsLocalRestriction.
  ///
  /// In en, this message translates to:
  /// **'Hide my posts from Nearby'**
  String get officialSettingsLocalRestriction;

  /// No description provided for @officialSettingsProfileLikes.
  ///
  /// In en, this message translates to:
  /// **'Who can see profile likes'**
  String get officialSettingsProfileLikes;

  /// No description provided for @officialSettingsProfileComments.
  ///
  /// In en, this message translates to:
  /// **'Who can see profile comments'**
  String get officialSettingsProfileComments;

  /// No description provided for @officialSettingsAllowedCommenters.
  ///
  /// In en, this message translates to:
  /// **'Who can comment on my posts'**
  String get officialSettingsAllowedCommenters;

  /// No description provided for @officialSettingsFirewall.
  ///
  /// In en, this message translates to:
  /// **'Comment firewall'**
  String get officialSettingsFirewall;

  /// No description provided for @officialSettingsCommentImages.
  ///
  /// In en, this message translates to:
  /// **'Allow images in comments'**
  String get officialSettingsCommentImages;

  /// No description provided for @officialSettingsImageWatermark.
  ///
  /// In en, this message translates to:
  /// **'Image watermark'**
  String get officialSettingsImageWatermark;

  /// No description provided for @officialSettingsVideoWatermark.
  ///
  /// In en, this message translates to:
  /// **'Video watermark'**
  String get officialSettingsVideoWatermark;

  /// No description provided for @officialSettingsWatermarkPosition.
  ///
  /// In en, this message translates to:
  /// **'Image watermark position'**
  String get officialSettingsWatermarkPosition;

  /// No description provided for @officialSettingsAll.
  ///
  /// In en, this message translates to:
  /// **'All posts'**
  String get officialSettingsAll;

  /// No description provided for @officialSettingsHalfYear.
  ///
  /// In en, this message translates to:
  /// **'Last 6 months'**
  String get officialSettingsHalfYear;

  /// No description provided for @officialSettingsOneYear.
  ///
  /// In en, this message translates to:
  /// **'Last year'**
  String get officialSettingsOneYear;

  /// No description provided for @officialSettingsThreeYears.
  ///
  /// In en, this message translates to:
  /// **'Last 3 years'**
  String get officialSettingsThreeYears;

  /// No description provided for @officialSettingsCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom period'**
  String get officialSettingsCustom;

  /// No description provided for @officialSettingsEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get officialSettingsEveryone;

  /// No description provided for @officialSettingsFollowers.
  ///
  /// In en, this message translates to:
  /// **'My followers'**
  String get officialSettingsFollowers;

  /// No description provided for @officialSettingsFriends.
  ///
  /// In en, this message translates to:
  /// **'Friends Circle'**
  String get officialSettingsFriends;

  /// No description provided for @officialSettingsOnlyMe.
  ///
  /// In en, this message translates to:
  /// **'Only me'**
  String get officialSettingsOnlyMe;

  /// No description provided for @officialSettingsFollowing.
  ///
  /// In en, this message translates to:
  /// **'People I follow'**
  String get officialSettingsFollowing;

  /// No description provided for @officialSettingsOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get officialSettingsOn;

  /// No description provided for @officialSettingsOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get officialSettingsOff;

  /// No description provided for @officialSettingsBottomRight.
  ///
  /// In en, this message translates to:
  /// **'Bottom right'**
  String get officialSettingsBottomRight;

  /// No description provided for @officialSettingsBottomCenter.
  ///
  /// In en, this message translates to:
  /// **'Bottom center'**
  String get officialSettingsBottomCenter;

  /// No description provided for @officialSettingsCenter.
  ///
  /// In en, this message translates to:
  /// **'Image center'**
  String get officialSettingsCenter;

  /// No description provided for @officialSettingsMale.
  ///
  /// In en, this message translates to:
  /// **'Male'**
  String get officialSettingsMale;

  /// No description provided for @officialSettingsFemale.
  ///
  /// In en, this message translates to:
  /// **'Female'**
  String get officialSettingsFemale;

  /// No description provided for @officialSettingsUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get officialSettingsUnknown;

  /// No description provided for @localFilterRules.
  ///
  /// In en, this message translates to:
  /// **'Local keywords - No expiry'**
  String get localFilterRules;

  /// No description provided for @filterEditKeyword.
  ///
  /// In en, this message translates to:
  /// **'Edit keyword'**
  String get filterEditKeyword;

  /// No description provided for @officialFilterRules.
  ///
  /// In en, this message translates to:
  /// **'Weibo blocks - Read-only'**
  String get officialFilterRules;

  /// No description provided for @officialFiltersCached.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh. Showing saved rules.'**
  String get officialFiltersCached;

  /// No description provided for @officialFilterUnknownExpiry.
  ///
  /// In en, this message translates to:
  /// **'Posts - Expiry unknown'**
  String get officialFilterUnknownExpiry;

  /// No description provided for @officialFilterActive.
  ///
  /// In en, this message translates to:
  /// **'Posts - Active until {date}'**
  String officialFilterActive(String date);

  /// No description provided for @officialFilterExpired.
  ///
  /// In en, this message translates to:
  /// **'Posts - Expired'**
  String get officialFilterExpired;

  /// No description provided for @officialFilterInteraction.
  ///
  /// In en, this message translates to:
  /// **'Interactions'**
  String get officialFilterInteraction;

  /// No description provided for @officialFilterUnknownScope.
  ///
  /// In en, this message translates to:
  /// **'Scope unknown'**
  String get officialFilterUnknownScope;

  /// No description provided for @officialFilterNoWords.
  ///
  /// In en, this message translates to:
  /// **'No blocked keywords'**
  String get officialFilterNoWords;

  /// No description provided for @officialBlockedPosts.
  ///
  /// In en, this message translates to:
  /// **'Blocked posts ({count})'**
  String officialBlockedPosts(int count);

  /// No description provided for @officialFilterPartial.
  ///
  /// In en, this message translates to:
  /// **'Showing synced posts only'**
  String get officialFilterPartial;

  /// No description provided for @officialFilterAssistant.
  ///
  /// In en, this message translates to:
  /// **'Blocked assistants'**
  String get officialFilterAssistant;

  /// No description provided for @officialFilterUnknownAssistant.
  ///
  /// In en, this message translates to:
  /// **'Unknown rule'**
  String get officialFilterUnknownAssistant;

  /// No description provided for @officialFilterNoAssistants.
  ///
  /// In en, this message translates to:
  /// **'No blocked assistants'**
  String get officialFilterNoAssistants;

  /// No description provided for @officialFilterAssistantFirstPage.
  ///
  /// In en, this message translates to:
  /// **'Showing the first page only'**
  String get officialFilterAssistantFirstPage;

  /// No description provided for @officialFilterNoPosts.
  ///
  /// In en, this message translates to:
  /// **'No blocked posts'**
  String get officialFilterNoPosts;

  /// No description provided for @officialFilterUnknownPost.
  ///
  /// In en, this message translates to:
  /// **'Blocked post'**
  String get officialFilterUnknownPost;

  /// No description provided for @filteredOfficialKeyword.
  ///
  /// In en, this message translates to:
  /// **'Weibo blocked keyword: {word}'**
  String filteredOfficialKeyword(String word);

  /// No description provided for @filteredOfficialPost.
  ///
  /// In en, this message translates to:
  /// **'Blocked on Weibo'**
  String get filteredOfficialPost;

  /// No description provided for @searchRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get searchRecent;

  /// No description provided for @searchClearRecentQuestion.
  ///
  /// In en, this message translates to:
  /// **'Clear recent searches?'**
  String get searchClearRecentQuestion;

  /// No description provided for @searchRemoveRecent.
  ///
  /// In en, this message translates to:
  /// **'Remove {query}'**
  String searchRemoveRecent(String query);

  /// No description provided for @searchHistoryUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update recent searches. Try again.'**
  String get searchHistoryUpdateFailed;

  /// No description provided for @searchExpandRecent.
  ///
  /// In en, this message translates to:
  /// **'Expand'**
  String get searchExpandRecent;

  /// No description provided for @searchCollapseRecent.
  ///
  /// In en, this message translates to:
  /// **'Collapse'**
  String get searchCollapseRecent;

  /// No description provided for @articleCardLabel.
  ///
  /// In en, this message translates to:
  /// **'Article'**
  String get articleCardLabel;

  /// No description provided for @articleOpenWeb.
  ///
  /// In en, this message translates to:
  /// **'Open on the web'**
  String get articleOpenWeb;

  /// No description provided for @articleRetryLoad.
  ///
  /// In en, this message translates to:
  /// **'Retry loading'**
  String get articleRetryLoad;

  /// No description provided for @articleLockedNotice.
  ///
  /// In en, this message translates to:
  /// **'Membership or purchase required. Unlock on Weibo web, then try again.'**
  String get articleLockedNotice;

  /// No description provided for @articleBodyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the full article. Try again or read on Weibo web.'**
  String get articleBodyUnavailable;

  /// No description provided for @articleReadOnWeb.
  ///
  /// In en, this message translates to:
  /// **'Read full article on the web'**
  String get articleReadOnWeb;

  /// No description provided for @pollCardLabel.
  ///
  /// In en, this message translates to:
  /// **'Poll'**
  String get pollCardLabel;

  /// No description provided for @pollOpenWeb.
  ///
  /// In en, this message translates to:
  /// **'View poll'**
  String get pollOpenWeb;

  /// No description provided for @pollOngoing.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get pollOngoing;

  /// No description provided for @pollEnded.
  ///
  /// In en, this message translates to:
  /// **'Ended'**
  String get pollEnded;

  /// No description provided for @pollSingle.
  ///
  /// In en, this message translates to:
  /// **'Single choice'**
  String get pollSingle;

  /// No description provided for @pollMultiple.
  ///
  /// In en, this message translates to:
  /// **'Multiple choice'**
  String get pollMultiple;

  /// No description provided for @pollParticipants.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 participant} other{{count} participants}}'**
  String pollParticipants(int count);

  /// No description provided for @pollVotes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 vote} other{{count} votes}}'**
  String pollVotes(int count);

  /// No description provided for @pollPercent.
  ///
  /// In en, this message translates to:
  /// **'{value}%'**
  String pollPercent(String value);

  /// No description provided for @pollDaysLeft.
  ///
  /// In en, this message translates to:
  /// **'{count}d left'**
  String pollDaysLeft(int count);

  /// No description provided for @pollHoursLeft.
  ///
  /// In en, this message translates to:
  /// **'{count}h left'**
  String pollHoursLeft(int count);

  /// No description provided for @pollMinutesLeft.
  ///
  /// In en, this message translates to:
  /// **'{count}m left'**
  String pollMinutesLeft(int count);

  /// No description provided for @followGroupsTitle.
  ///
  /// In en, this message translates to:
  /// **'Following groups'**
  String get followGroupsTitle;

  /// No description provided for @followGroupsDefault.
  ///
  /// In en, this message translates to:
  /// **'Default groups'**
  String get followGroupsDefault;

  /// No description provided for @followGroupsCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom groups'**
  String get followGroupsCustom;

  /// No description provided for @followGroupsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No following groups'**
  String get followGroupsEmpty;

  /// No description provided for @followGroupsViewMembers.
  ///
  /// In en, this message translates to:
  /// **'View members'**
  String get followGroupsViewMembers;

  /// No description provided for @followGroupsMembersTitle.
  ///
  /// In en, this message translates to:
  /// **'Group members'**
  String get followGroupsMembersTitle;

  /// No description provided for @followGroupsEmptyMembers.
  ///
  /// In en, this message translates to:
  /// **'No members yet'**
  String get followGroupsEmptyMembers;

  /// No description provided for @followGroupsMembersUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Members are unavailable right now. Try again.'**
  String get followGroupsMembersUnavailable;

  /// No description provided for @followGroupsAccountChanged.
  ///
  /// In en, this message translates to:
  /// **'Your login changed. Go back and reopen this page.'**
  String get followGroupsAccountChanged;

  /// No description provided for @readingLocalSearch.
  ///
  /// In en, this message translates to:
  /// **'Search local posts'**
  String get readingLocalSearch;

  /// No description provided for @readingFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get readingFilterAll;

  /// No description provided for @readingFilterMedia.
  ///
  /// In en, this message translates to:
  /// **'With media'**
  String get readingFilterMedia;

  /// No description provided for @readingNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching posts'**
  String get readingNoMatches;

  /// No description provided for @readingResetSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search and filters'**
  String get readingResetSearch;

  /// No description provided for @readingSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get readingSelect;

  /// No description provided for @readingSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get readingSelectAll;

  /// No description provided for @readingDeselectAll.
  ///
  /// In en, this message translates to:
  /// **'Deselect all'**
  String get readingDeselectAll;

  /// No description provided for @readingSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String readingSelectedCount(int count);

  /// No description provided for @readingSelectPost.
  ///
  /// In en, this message translates to:
  /// **'Select post'**
  String get readingSelectPost;

  /// No description provided for @readingRemoveSelected.
  ///
  /// In en, this message translates to:
  /// **'Remove selected'**
  String get readingRemoveSelected;

  /// No description provided for @readingRemoveSelectedQuestion.
  ///
  /// In en, this message translates to:
  /// **'Remove selected posts?'**
  String get readingRemoveSelectedQuestion;

  /// No description provided for @readingRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get readingRemove;

  /// No description provided for @readingRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get readingRemoved;

  /// No description provided for @readingRemoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove posts. Try again.'**
  String get readingRemoveFailed;

  /// No description provided for @readingRemoveDownloadImpact.
  ///
  /// In en, this message translates to:
  /// **'Removes the offline copies of the posts and their media.'**
  String get readingRemoveDownloadImpact;

  /// No description provided for @readingRemoveHistoryImpact.
  ///
  /// In en, this message translates to:
  /// **'Only browsing history on this device is removed.'**
  String get readingRemoveHistoryImpact;

  /// No description provided for @readingRemoveHistoryPost.
  ///
  /// In en, this message translates to:
  /// **'Remove this history entry'**
  String get readingRemoveHistoryPost;

  /// No description provided for @readingClearHistoryImpact.
  ///
  /// In en, this message translates to:
  /// **'Clear all browsing history on this device for this account.'**
  String get readingClearHistoryImpact;

  /// No description provided for @chatContactsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load friends. Try again.'**
  String get chatContactsLoadFailed;

  /// No description provided for @chatInviteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t invite these friends.'**
  String get chatInviteFailed;

  /// No description provided for @chatChooseMutualFriends.
  ///
  /// In en, this message translates to:
  /// **'Choose friends who follow you back.'**
  String get chatChooseMutualFriends;

  /// No description provided for @chatRemoteSearchFailed.
  ///
  /// In en, this message translates to:
  /// **'Search failed. Try again.'**
  String get chatRemoteSearchFailed;

  /// No description provided for @chatGroupLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load group info. Try again.'**
  String get chatGroupLoadFailed;

  /// No description provided for @chatGroupNotMember.
  ///
  /// In en, this message translates to:
  /// **'You\'re no longer in this group.'**
  String get chatGroupNotMember;

  /// No description provided for @chatGroupLeaveUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm you left. Check the group list first.'**
  String get chatGroupLeaveUnconfirmed;

  /// No description provided for @chatGroupRemoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove this member.'**
  String get chatGroupRemoveFailed;

  /// No description provided for @chatGroupAdminChangeFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t change this member\'s permissions.'**
  String get chatGroupAdminChangeFailed;

  /// No description provided for @chatGroupActionUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Result unconfirmed. Check the group info first.'**
  String get chatGroupActionUnconfirmed;

  /// No description provided for @chatRemoteAccountChanged.
  ///
  /// In en, this message translates to:
  /// **'Your account or conversation changed.'**
  String get chatRemoteAccountChanged;

  /// No description provided for @chatGroupManageDenied.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission to manage this group.'**
  String get chatGroupManageDenied;

  /// No description provided for @chatGroupActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t complete the action. Try again.'**
  String get chatGroupActionFailed;

  /// No description provided for @bottomCompose.
  ///
  /// In en, this message translates to:
  /// **'Compose'**
  String get bottomCompose;

  /// No description provided for @bottomNotifications.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get bottomNotifications;

  /// No description provided for @composerPublish.
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get composerPublish;

  /// No description provided for @searchOpenSharedPost.
  ///
  /// In en, this message translates to:
  /// **'Open post'**
  String get searchOpenSharedPost;

  /// No description provided for @groupedRepostCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person reposted this post} other{{count} consecutive reposts of this post}}'**
  String groupedRepostCount(int count);

  /// No description provided for @groupedRepostCollapse.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get groupedRepostCollapse;

  /// No description provided for @groupedRepostExpand.
  ///
  /// In en, this message translates to:
  /// **'Show separately'**
  String get groupedRepostExpand;

  /// No description provided for @followedTopicsAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get followedTopicsAll;

  /// No description provided for @followedTopicNotCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'{name}, not checked in'**
  String followedTopicNotCheckedIn(String name);

  /// No description provided for @settingsEditProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get settingsEditProfile;

  /// No description provided for @settingsEditProfileShort.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get settingsEditProfileShort;

  /// No description provided for @settingsPrivacyWatermark.
  ///
  /// In en, this message translates to:
  /// **'Weibo privacy & watermarks'**
  String get settingsPrivacyWatermark;

  /// No description provided for @settingsAppearanceDisplay.
  ///
  /// In en, this message translates to:
  /// **'Appearance & display'**
  String get settingsAppearanceDisplay;

  /// No description provided for @settingsAppearanceMode.
  ///
  /// In en, this message translates to:
  /// **'Appearance mode'**
  String get settingsAppearanceMode;

  /// No description provided for @settingsHaptics.
  ///
  /// In en, this message translates to:
  /// **'Haptic feedback'**
  String get settingsHaptics;

  /// No description provided for @settingsBodyTextSize.
  ///
  /// In en, this message translates to:
  /// **'Post text size'**
  String get settingsBodyTextSize;

  /// No description provided for @settingsInterfaceLanguage.
  ///
  /// In en, this message translates to:
  /// **'App language'**
  String get settingsInterfaceLanguage;

  /// No description provided for @settingsShowFeedActions.
  ///
  /// In en, this message translates to:
  /// **'Show feed action buttons'**
  String get settingsShowFeedActions;

  /// No description provided for @settingsShowIpLocation.
  ///
  /// In en, this message translates to:
  /// **'Show IP location'**
  String get settingsShowIpLocation;

  /// No description provided for @profileIpLocation.
  ///
  /// In en, this message translates to:
  /// **'IP location: {region}'**
  String profileIpLocation(String region);

  /// No description provided for @settingsGroupReposts.
  ///
  /// In en, this message translates to:
  /// **'Group consecutive reposts'**
  String get settingsGroupReposts;

  /// No description provided for @settingsSquareSingleImage.
  ///
  /// In en, this message translates to:
  /// **'Square single-image previews'**
  String get settingsSquareSingleImage;

  /// No description provided for @settingsShowTrending.
  ///
  /// In en, this message translates to:
  /// **'Show trending searches'**
  String get settingsShowTrending;

  /// No description provided for @settingsReadingPosition.
  ///
  /// In en, this message translates to:
  /// **'Reading position'**
  String get settingsReadingPosition;

  /// No description provided for @settingsHomeReadingPosition.
  ///
  /// In en, this message translates to:
  /// **'Remember Home reading position'**
  String get settingsHomeReadingPosition;

  /// No description provided for @settingsProfileRecording.
  ///
  /// In en, this message translates to:
  /// **'Remember profile reading position'**
  String get settingsProfileRecording;

  /// No description provided for @settingsProfilePrompt.
  ///
  /// In en, this message translates to:
  /// **'Show resume prompt on profiles'**
  String get settingsProfilePrompt;

  /// No description provided for @settingsImageLoading.
  ///
  /// In en, this message translates to:
  /// **'Auto-load full-size images'**
  String get settingsImageLoading;

  /// No description provided for @settingsImagesAlways.
  ///
  /// In en, this message translates to:
  /// **'Always'**
  String get settingsImagesAlways;

  /// No description provided for @settingsImagesWifi.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi only'**
  String get settingsImagesWifi;

  /// No description provided for @settingsOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsOff;

  /// No description provided for @settingsRefreshPages.
  ///
  /// In en, this message translates to:
  /// **'Pages per refresh'**
  String get settingsRefreshPages;

  /// No description provided for @settingsBlocking.
  ///
  /// In en, this message translates to:
  /// **'Filters & blocked accounts'**
  String get settingsBlocking;

  /// No description provided for @settingsOfficialBlockedKeywords.
  ///
  /// In en, this message translates to:
  /// **'Blocked keywords on Weibo'**
  String get settingsOfficialBlockedKeywords;

  /// No description provided for @settingsOfficialBlockedPosts.
  ///
  /// In en, this message translates to:
  /// **'Blocked posts on Weibo'**
  String get settingsOfficialBlockedPosts;

  /// No description provided for @settingsBackgroundNotifications.
  ///
  /// In en, this message translates to:
  /// **'Background alerts & preferences'**
  String get settingsBackgroundNotifications;

  /// No description provided for @settingsEnabled.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get settingsEnabled;

  /// No description provided for @settingsDisabled.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsDisabled;

  /// No description provided for @settingsStorageCache.
  ///
  /// In en, this message translates to:
  /// **'Storage & cache'**
  String get settingsStorageCache;

  /// No description provided for @settingsRuntimeDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Feedback & diagnostics'**
  String get settingsRuntimeDiagnostics;

  /// No description provided for @settingsAboutLicenses.
  ///
  /// In en, this message translates to:
  /// **'About & open-source licenses'**
  String get settingsAboutLicenses;

  /// No description provided for @settingsLogoutCurrent.
  ///
  /// In en, this message translates to:
  /// **'Sign out of this account'**
  String get settingsLogoutCurrent;

  /// No description provided for @settingsClearLocalSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear local search history'**
  String get settingsClearLocalSearch;

  /// No description provided for @settingsClearLocalSearchMessage.
  ///
  /// In en, this message translates to:
  /// **'This clears search history for all accounts and guests on this device.'**
  String get settingsClearLocalSearchMessage;

  /// No description provided for @settingsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search settings'**
  String get settingsSearchHint;

  /// No description provided for @settingsSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matching settings'**
  String get settingsSearchEmpty;

  /// No description provided for @settingsSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save. Try again.'**
  String get settingsSaveFailed;

  /// No description provided for @composerShowKeyboard.
  ///
  /// In en, this message translates to:
  /// **'Show keyboard'**
  String get composerShowKeyboard;

  /// No description provided for @profileViewOriginalPost.
  ///
  /// In en, this message translates to:
  /// **'View original post'**
  String get profileViewOriginalPost;

  /// No description provided for @profileAlbumViewFull.
  ///
  /// In en, this message translates to:
  /// **'View full image'**
  String get profileAlbumViewFull;

  /// No description provided for @profileAlbumSaveImage.
  ///
  /// In en, this message translates to:
  /// **'Save image'**
  String get profileAlbumSaveImage;

  /// No description provided for @profileLastSeen.
  ///
  /// In en, this message translates to:
  /// **'Last seen: {post}'**
  String profileLastSeen(String post);

  /// No description provided for @profileLastSeenPost.
  ///
  /// In en, this message translates to:
  /// **'Last seen post'**
  String get profileLastSeenPost;

  /// No description provided for @profileLastSeenJump.
  ///
  /// In en, this message translates to:
  /// **'Jump'**
  String get profileLastSeenJump;

  /// No description provided for @profileLastSeenDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss last seen prompt'**
  String get profileLastSeenDismiss;

  /// No description provided for @profileLastSeenMissing.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find the last seen post.'**
  String get profileLastSeenMissing;

  /// No description provided for @homeDefaultBoard.
  ///
  /// In en, this message translates to:
  /// **'Default home board'**
  String get homeDefaultBoard;

  /// No description provided for @homeDefaultBoardSet.
  ///
  /// In en, this message translates to:
  /// **'Set as default home board'**
  String get homeDefaultBoardSet;

  /// No description provided for @longPressToCompose.
  ///
  /// In en, this message translates to:
  /// **'Long-press + to compose'**
  String get longPressToCompose;

  /// No description provided for @tabHorizontalSwipe.
  ///
  /// In en, this message translates to:
  /// **'Swipe horizontally between tabs'**
  String get tabHorizontalSwipe;

  /// No description provided for @composeAccidentalTap.
  ///
  /// In en, this message translates to:
  /// **'Tapped + by mistake? Enable long-press to compose'**
  String get composeAccidentalTap;

  /// No description provided for @composeGuardEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable'**
  String get composeGuardEnable;

  /// No description provided for @homeTopBarGlass.
  ///
  /// In en, this message translates to:
  /// **'Translucent glass top bar'**
  String get homeTopBarGlass;

  /// No description provided for @detailActionBarPosition.
  ///
  /// In en, this message translates to:
  /// **'Post detail action bar'**
  String get detailActionBarPosition;

  /// No description provided for @detailActionBarBottomRight.
  ///
  /// In en, this message translates to:
  /// **'Bottom right (default)'**
  String get detailActionBarBottomRight;

  /// No description provided for @detailActionBarBottomLeft.
  ///
  /// In en, this message translates to:
  /// **'Bottom left'**
  String get detailActionBarBottomLeft;

  /// No description provided for @searchScopePosts.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get searchScopePosts;

  /// No description provided for @searchScopePeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get searchScopePeople;

  /// No description provided for @searchScopeTopics.
  ///
  /// In en, this message translates to:
  /// **'Topics'**
  String get searchScopeTopics;

  /// No description provided for @searchScopeFollowing.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get searchScopeFollowing;

  /// No description provided for @searchScopeHistory.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get searchScopeHistory;

  /// No description provided for @searchScopeRealtime.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get searchScopeRealtime;

  /// No description provided for @searchScopeImages.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get searchScopeImages;

  /// No description provided for @searchScopeVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get searchScopeVideos;

  /// No description provided for @searchScopeHot.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get searchScopeHot;

  /// No description provided for @searchScopeSuperTopics.
  ///
  /// In en, this message translates to:
  /// **'Super Topics'**
  String get searchScopeSuperTopics;

  /// No description provided for @searchFilter.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get searchFilter;

  /// No description provided for @searchClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get searchClearFilters;

  /// No description provided for @searchApplyFilters.
  ///
  /// In en, this message translates to:
  /// **'Apply filters'**
  String get searchApplyFilters;

  /// No description provided for @searchFilterType.
  ///
  /// In en, this message translates to:
  /// **'Post type'**
  String get searchFilterType;

  /// No description provided for @searchFilterContent.
  ///
  /// In en, this message translates to:
  /// **'Contains'**
  String get searchFilterContent;

  /// No description provided for @searchFilterTime.
  ///
  /// In en, this message translates to:
  /// **'Posted'**
  String get searchFilterTime;

  /// No description provided for @searchFilterOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get searchFilterOriginal;

  /// No description provided for @searchFilterFollowing.
  ///
  /// In en, this message translates to:
  /// **'People I follow'**
  String get searchFilterFollowing;

  /// No description provided for @searchFilterVerified.
  ///
  /// In en, this message translates to:
  /// **'Verified users'**
  String get searchFilterVerified;

  /// No description provided for @searchFilterMedia.
  ///
  /// In en, this message translates to:
  /// **'Media'**
  String get searchFilterMedia;

  /// No description provided for @searchFilterViewpoint.
  ///
  /// In en, this message translates to:
  /// **'Viewpoints'**
  String get searchFilterViewpoint;

  /// No description provided for @searchFilterShortLink.
  ///
  /// In en, this message translates to:
  /// **'With short links'**
  String get searchFilterShortLink;

  /// No description provided for @searchFilterAnyTime.
  ///
  /// In en, this message translates to:
  /// **'Any time'**
  String get searchFilterAnyTime;

  /// No description provided for @searchFilterHour1.
  ///
  /// In en, this message translates to:
  /// **'Past hour'**
  String get searchFilterHour1;

  /// No description provided for @searchFilterHour24.
  ///
  /// In en, this message translates to:
  /// **'Past 24 hours'**
  String get searchFilterHour24;

  /// No description provided for @searchFilterDay7.
  ///
  /// In en, this message translates to:
  /// **'Past 7 days'**
  String get searchFilterDay7;

  /// No description provided for @searchFilterDay30.
  ///
  /// In en, this message translates to:
  /// **'Past 30 days'**
  String get searchFilterDay30;

  /// No description provided for @searchFilterCustomTime.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get searchFilterCustomTime;

  /// No description provided for @searchFilterStartHour.
  ///
  /// In en, this message translates to:
  /// **'Start hour'**
  String get searchFilterStartHour;

  /// No description provided for @searchFilterEndHour.
  ///
  /// In en, this message translates to:
  /// **'End hour'**
  String get searchFilterEndHour;

  /// No description provided for @searchFilterInvalidRange.
  ///
  /// In en, this message translates to:
  /// **'Choose an end time on or after the start time.'**
  String get searchFilterInvalidRange;

  /// No description provided for @accountSwitchFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not switch accounts. Try again or sign in again.'**
  String get accountSwitchFailed;

  /// No description provided for @addAccount.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get addAccount;

  /// No description provided for @closeComposerDiscard.
  ///
  /// In en, this message translates to:
  /// **'Don\'t save'**
  String get closeComposerDiscard;

  /// No description provided for @closeComposerDraft.
  ///
  /// In en, this message translates to:
  /// **'Save this draft?'**
  String get closeComposerDraft;

  /// No description provided for @currentAccount.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get currentAccount;

  /// No description provided for @draftClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get draftClear;

  /// No description provided for @draftClearMessage.
  ///
  /// In en, this message translates to:
  /// **'All drafts and their photos for this account will be deleted.'**
  String get draftClearMessage;

  /// No description provided for @draftClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear drafts?'**
  String get draftClearTitle;

  /// No description provided for @draftDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete draft'**
  String get draftDelete;

  /// No description provided for @draftDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete drafts. Try again.'**
  String get draftDeleteFailed;

  /// No description provided for @draftKindPost.
  ///
  /// In en, this message translates to:
  /// **'Original post'**
  String get draftKindPost;

  /// No description provided for @draftPhotoCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 photo} other{{count} photos}}'**
  String draftPhotoCount(int count);

  /// No description provided for @draftUpdatedDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day ago} other{{count} days ago}}'**
  String draftUpdatedDays(int count);

  /// No description provided for @draftUpdatedHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hour ago} other{{count} hours ago}}'**
  String draftUpdatedHours(int count);

  /// No description provided for @draftUpdatedMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute ago} other{{count} minutes ago}}'**
  String draftUpdatedMinutes(int count);

  /// No description provided for @draftUpdatedNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get draftUpdatedNow;

  /// No description provided for @hapticAll.
  ///
  /// In en, this message translates to:
  /// **'Strong (all taps)'**
  String get hapticAll;

  /// No description provided for @hapticMinimal.
  ///
  /// In en, this message translates to:
  /// **'Minimal (alerts only)'**
  String get hapticMinimal;

  /// No description provided for @hapticOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get hapticOff;

  /// No description provided for @hapticTiered.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get hapticTiered;

  /// No description provided for @logoutSavedAccountMessage.
  ///
  /// In en, this message translates to:
  /// **'This account\'s web login and local cache will be cleared. You can sign in again later.'**
  String get logoutSavedAccountMessage;

  /// No description provided for @saveDraft.
  ///
  /// In en, this message translates to:
  /// **'Save draft'**
  String get saveDraft;

  /// No description provided for @switchAccount.
  ///
  /// In en, this message translates to:
  /// **'Switch account'**
  String get switchAccount;

  /// No description provided for @translateText.
  ///
  /// In en, this message translates to:
  /// **'Translate'**
  String get translateText;

  /// No description provided for @translationOnline.
  ///
  /// In en, this message translates to:
  /// **'Open Google Translate'**
  String get translationOnline;

  /// No description provided for @translationOnlineDisclosure.
  ///
  /// In en, this message translates to:
  /// **'The selected text will be sent to Google Translate.'**
  String get translationOnlineDisclosure;

  /// No description provided for @translationOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open translation. Try again.'**
  String get translationOpenFailed;

  /// No description provided for @translationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'System translation is unavailable. Copy the text or choose online translation.'**
  String get translationUnavailable;

  /// No description provided for @videoBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get videoBrightness;

  /// No description provided for @videoPlaybackSpeed.
  ///
  /// In en, this message translates to:
  /// **'Playback speed'**
  String get videoPlaybackSpeed;

  /// No description provided for @videoSeekBackwardSeconds.
  ///
  /// In en, this message translates to:
  /// **'-{seconds}s'**
  String videoSeekBackwardSeconds(int seconds);

  /// No description provided for @videoSeekForwardSeconds.
  ///
  /// In en, this message translates to:
  /// **'+{seconds}s'**
  String videoSeekForwardSeconds(int seconds);

  /// No description provided for @videoSpeedBoost.
  ///
  /// In en, this message translates to:
  /// **'Playing at 2.0x'**
  String get videoSpeedBoost;

  /// No description provided for @videoSpeedBoostSlideUpToLock.
  ///
  /// In en, this message translates to:
  /// **'Slide up to lock 2.0x'**
  String get videoSpeedBoostSlideUpToLock;

  /// No description provided for @videoSpeedBoostReleaseToLock.
  ///
  /// In en, this message translates to:
  /// **'Release to lock 2.0x'**
  String get videoSpeedBoostReleaseToLock;

  /// No description provided for @videoSpeedBoostLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked at 2.0x'**
  String get videoSpeedBoostLocked;

  /// No description provided for @videoSpeedRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore {speed}'**
  String videoSpeedRestore(String speed);

  /// No description provided for @videoSpeedValue.
  ///
  /// In en, this message translates to:
  /// **'{speed}x'**
  String videoSpeedValue(String speed);

  /// No description provided for @videoVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get videoVolume;

  /// No description provided for @writeWeibo.
  ///
  /// In en, this message translates to:
  /// **'Write a post'**
  String get writeWeibo;

  /// No description provided for @draftSentCleanupFailed.
  ///
  /// In en, this message translates to:
  /// **'Sent, but the draft could not be removed.'**
  String get draftSentCleanupFailed;

  /// No description provided for @notificationFilterTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter notifications'**
  String get notificationFilterTitle;

  /// No description provided for @notificationFilterPosts.
  ///
  /// In en, this message translates to:
  /// **'Posts'**
  String get notificationFilterPosts;

  /// No description provided for @notificationFilterFollowing.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get notificationFilterFollowing;

  /// No description provided for @notificationFilterOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get notificationFilterOriginal;

  /// No description provided for @notificationFilterMentions.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get notificationFilterMentions;

  /// No description provided for @notificationFilterFollowingComments.
  ///
  /// In en, this message translates to:
  /// **'Comments from following'**
  String get notificationFilterFollowingComments;

  /// No description provided for @notificationFilterReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get notificationFilterReceived;

  /// No description provided for @notificationFilterSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get notificationFilterSent;

  /// No description provided for @backupSettings.
  ///
  /// In en, this message translates to:
  /// **'Backup & restore'**
  String get backupSettings;

  /// No description provided for @backupFiles.
  ///
  /// In en, this message translates to:
  /// **'Backup files'**
  String get backupFiles;

  /// No description provided for @backupContents.
  ///
  /// In en, this message translates to:
  /// **'Backups include settings and lists. Posts and media saved offline stay on this device.'**
  String get backupContents;

  /// No description provided for @backupExport.
  ///
  /// In en, this message translates to:
  /// **'Export backup file'**
  String get backupExport;

  /// No description provided for @backupImport.
  ///
  /// In en, this message translates to:
  /// **'Restore from backup file'**
  String get backupImport;

  /// No description provided for @backupCreate.
  ///
  /// In en, this message translates to:
  /// **'Create backup'**
  String get backupCreate;

  /// No description provided for @backupRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh backups'**
  String get backupRefresh;

  /// No description provided for @backupRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore backup'**
  String get backupRestore;

  /// No description provided for @backupMerge.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get backupMerge;

  /// No description provided for @backupMergeDescription.
  ///
  /// In en, this message translates to:
  /// **'Combine lists and use the saved preferences.'**
  String get backupMergeDescription;

  /// No description provided for @backupOverwrite.
  ///
  /// In en, this message translates to:
  /// **'Overwrite'**
  String get backupOverwrite;

  /// No description provided for @backupOverwriteDescription.
  ///
  /// In en, this message translates to:
  /// **'Replace current settings and lists included in the backup. Local items missing from those lists will be removed.'**
  String get backupOverwriteDescription;

  /// No description provided for @backupDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete backup'**
  String get backupDelete;

  /// No description provided for @backupDeleteDescription.
  ///
  /// In en, this message translates to:
  /// **'This backup file will be permanently deleted.'**
  String get backupDeleteDescription;

  /// No description provided for @backupCloudUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Cloud backup unavailable'**
  String get backupCloudUnavailable;

  /// No description provided for @backupCloudFiles.
  ///
  /// In en, this message translates to:
  /// **'Choose iCloud Drive in Files when exporting or importing.'**
  String get backupCloudFiles;

  /// No description provided for @backupSaved.
  ///
  /// In en, this message translates to:
  /// **'Backup saved'**
  String get backupSaved;

  /// No description provided for @backupRestored.
  ///
  /// In en, this message translates to:
  /// **'Backup restored'**
  String get backupRestored;

  /// No description provided for @backupInvalid.
  ///
  /// In en, this message translates to:
  /// **'This backup is invalid or unsupported.'**
  String get backupInvalid;

  /// No description provided for @backupFailed.
  ///
  /// In en, this message translates to:
  /// **'Backup operation failed. Try again.'**
  String get backupFailed;

  /// No description provided for @backupAccountChanged.
  ///
  /// In en, this message translates to:
  /// **'Your account changed. Reopen Backup & restore.'**
  String get backupAccountChanged;

  /// No description provided for @backupLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign in to restore local subscriptions.'**
  String get backupLoginRequired;

  /// No description provided for @backupRollbackFailed.
  ///
  /// In en, this message translates to:
  /// **'Restore failed. Some settings may have changed.'**
  String get backupRollbackFailed;

  /// No description provided for @imageVisionScan.
  ///
  /// In en, this message translates to:
  /// **'Scan codes in image'**
  String get imageVisionScan;

  /// No description provided for @imageVisionText.
  ///
  /// In en, this message translates to:
  /// **'Extract text from image'**
  String get imageVisionText;

  /// No description provided for @imageVisionCodes.
  ///
  /// In en, this message translates to:
  /// **'Recognized codes'**
  String get imageVisionCodes;

  /// No description provided for @imageVisionScanning.
  ///
  /// In en, this message translates to:
  /// **'Recognizing...'**
  String get imageVisionScanning;

  /// No description provided for @imageVisionNoCodes.
  ///
  /// In en, this message translates to:
  /// **'No QR codes or barcodes found.'**
  String get imageVisionNoCodes;

  /// No description provided for @imageVisionNoText.
  ///
  /// In en, this message translates to:
  /// **'No text found.'**
  String get imageVisionNoText;

  /// No description provided for @imageVisionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Image recognition is unavailable on this device.'**
  String get imageVisionUnavailable;

  /// No description provided for @imageVisionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not recognize this image. Try again.'**
  String get imageVisionFailed;

  /// No description provided for @imageVisionOpenPost.
  ///
  /// In en, this message translates to:
  /// **'Open Weibo post'**
  String get imageVisionOpenPost;

  /// No description provided for @imageVisionOpenProfile.
  ///
  /// In en, this message translates to:
  /// **'Open Weibo profile'**
  String get imageVisionOpenProfile;

  /// No description provided for @imageVisionCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy content'**
  String get imageVisionCopyCode;

  /// No description provided for @imageVisionOpenExternal.
  ///
  /// In en, this message translates to:
  /// **'Open externally'**
  String get imageVisionOpenExternal;

  /// No description provided for @imageVisionCopyAll.
  ///
  /// In en, this message translates to:
  /// **'Copy all'**
  String get imageVisionCopyAll;

  /// No description provided for @chatRecordVoice.
  ///
  /// In en, this message translates to:
  /// **'Record voice'**
  String get chatRecordVoice;

  /// No description provided for @chatStartRecording.
  ///
  /// In en, this message translates to:
  /// **'Start recording'**
  String get chatStartRecording;

  /// No description provided for @chatRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get chatRecording;

  /// No description provided for @chatRecordingPermission.
  ///
  /// In en, this message translates to:
  /// **'Allow microphone access in system settings.'**
  String get chatRecordingPermission;

  /// No description provided for @chatRecordingFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not record audio. Try again.'**
  String get chatRecordingFailed;

  /// No description provided for @chatRecordingTooShort.
  ///
  /// In en, this message translates to:
  /// **'The recording is too short.'**
  String get chatRecordingTooShort;

  /// No description provided for @chatVoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Voice message'**
  String get chatVoiceMessage;

  /// No description provided for @chatVideoMessage.
  ///
  /// In en, this message translates to:
  /// **'Video message'**
  String get chatVideoMessage;

  /// No description provided for @chatSaveAttachment.
  ///
  /// In en, this message translates to:
  /// **'Save file'**
  String get chatSaveAttachment;

  /// No description provided for @backupDownloading.
  ///
  /// In en, this message translates to:
  /// **'iCloud is downloading this backup. Try again shortly.'**
  String get backupDownloading;

  /// No description provided for @postEdited.
  ///
  /// In en, this message translates to:
  /// **'Edited'**
  String get postEdited;

  /// No description provided for @editHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit history'**
  String get editHistoryTitle;

  /// No description provided for @editHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No edit history available'**
  String get editHistoryEmpty;

  /// No description provided for @editHistoryCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get editHistoryCurrent;

  /// No description provided for @editHistoryOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get editHistoryOriginal;

  /// No description provided for @editHistoryVersion.
  ///
  /// In en, this message translates to:
  /// **'Edit #{number}'**
  String editHistoryVersion(int number);

  /// No description provided for @longPressToComposeHint.
  ///
  /// In en, this message translates to:
  /// **'Long-press + to compose a new post'**
  String get longPressToComposeHint;

  /// No description provided for @meTabPosts.
  ///
  /// In en, this message translates to:
  /// **'Posts'**
  String get meTabPosts;

  /// No description provided for @meTabComments.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get meTabComments;

  /// No description provided for @meTabLikes.
  ///
  /// In en, this message translates to:
  /// **'Likes'**
  String get meTabLikes;

  /// No description provided for @meTabFavorites.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks'**
  String get meTabFavorites;

  /// No description provided for @meTabAlbum.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get meTabAlbum;

  /// No description provided for @meTabHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get meTabHistory;

  /// No description provided for @welcomeSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get welcomeSkip;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to FlutterWeibo'**
  String get welcomeTitle;

  /// No description provided for @welcomeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Complete these quick steps for the full experience'**
  String get welcomeSubtitle;

  /// No description provided for @welcomeLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Weibo'**
  String get welcomeLoginTitle;

  /// No description provided for @welcomeLoginDoneSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get welcomeLoginDoneSubtitle;

  /// No description provided for @welcomeLoginSubtitle.
  ///
  /// In en, this message translates to:
  /// **'View your feed, messages, and interactions. Sign-in stays on this device.'**
  String get welcomeLoginSubtitle;

  /// No description provided for @welcomeLoginDone.
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get welcomeLoginDone;

  /// No description provided for @welcomeLoginAction.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get welcomeLoginAction;

  /// No description provided for @welcomeNotificationTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get welcomeNotificationTitle;

  /// No description provided for @welcomeNotificationDoneSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications enabled for timely alerts'**
  String get welcomeNotificationDoneSubtitle;

  /// No description provided for @welcomeNotificationSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Allow alerts for new messages and special follows'**
  String get welcomeNotificationSubtitle;

  /// No description provided for @welcomeBatteryTitle.
  ///
  /// In en, this message translates to:
  /// **'Unrestricted battery'**
  String get welcomeBatteryTitle;

  /// No description provided for @welcomeBatteryDoneSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Set to unrestricted for reliable background checks'**
  String get welcomeBatteryDoneSubtitle;

  /// No description provided for @welcomeBatterySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Prevent battery saver from delaying notifications'**
  String get welcomeBatterySubtitle;

  /// No description provided for @welcomeAutoStartTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow background auto-start'**
  String get welcomeAutoStartTitle;

  /// No description provided for @welcomeAutoStartDoneSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-start settings reviewed'**
  String get welcomeAutoStartDoneSubtitle;

  /// No description provided for @welcomeAutoStartSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Keep checking for new messages after background cleanup'**
  String get welcomeAutoStartSubtitle;

  /// No description provided for @welcomeActionEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get welcomeActionEnabled;

  /// No description provided for @welcomeActionConfigured.
  ///
  /// In en, this message translates to:
  /// **'Reviewed'**
  String get welcomeActionConfigured;

  /// No description provided for @welcomeActionGoSettings.
  ///
  /// In en, this message translates to:
  /// **'Set up'**
  String get welcomeActionGoSettings;

  /// No description provided for @welcomeStart.
  ///
  /// In en, this message translates to:
  /// **'Get started'**
  String get welcomeStart;

  /// No description provided for @settingsSetupWizard.
  ///
  /// In en, this message translates to:
  /// **'Setup wizard'**
  String get settingsSetupWizard;

  /// No description provided for @settingsSetupWizardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Reopen onboarding to configure sign-in, notifications, and permissions'**
  String get settingsSetupWizardSubtitle;

  /// No description provided for @settingsAutoPlayVideo.
  ///
  /// In en, this message translates to:
  /// **'Auto-play videos on open'**
  String get settingsAutoPlayVideo;

  /// No description provided for @settingsMuteVideo.
  ///
  /// In en, this message translates to:
  /// **'Mute videos by default'**
  String get settingsMuteVideo;

  /// No description provided for @settingsMuteLivePhoto.
  ///
  /// In en, this message translates to:
  /// **'Mute Live Photos'**
  String get settingsMuteLivePhoto;

  /// No description provided for @settingsVideoGestures.
  ///
  /// In en, this message translates to:
  /// **'Video gesture controls'**
  String get settingsVideoGestures;

  /// No description provided for @videoMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get videoMute;

  /// No description provided for @videoUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get videoUnmute;

  /// No description provided for @videoGesturesEnabledToast.
  ///
  /// In en, this message translates to:
  /// **'Video gestures enabled'**
  String get videoGesturesEnabledToast;

  /// No description provided for @videoGesturesDisabledToast.
  ///
  /// In en, this message translates to:
  /// **'Video gestures disabled'**
  String get videoGesturesDisabledToast;

  /// No description provided for @videoExpandFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Expand fullscreen'**
  String get videoExpandFullscreen;

  /// No description provided for @videoEnterFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Full screen'**
  String get videoEnterFullscreen;

  /// No description provided for @videoExitFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Exit full screen'**
  String get videoExitFullscreen;

  /// No description provided for @videoRotateToFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Rotate to landscape'**
  String get videoRotateToFullscreen;

  /// No description provided for @videoCloseFloating.
  ///
  /// In en, this message translates to:
  /// **'Close floating player'**
  String get videoCloseFloating;

  /// No description provided for @videoCollapseFloating.
  ///
  /// In en, this message translates to:
  /// **'Collapse floating player'**
  String get videoCollapseFloating;

  /// No description provided for @videoUnfoldFloating.
  ///
  /// In en, this message translates to:
  /// **'Expand floating player'**
  String get videoUnfoldFloating;

  /// No description provided for @profileViewAvatar.
  ///
  /// In en, this message translates to:
  /// **'View avatar'**
  String get profileViewAvatar;

  /// No description provided for @profileBackToTop.
  ///
  /// In en, this message translates to:
  /// **'Back to top'**
  String get profileBackToTop;

  /// No description provided for @settingsLoopVideo.
  ///
  /// In en, this message translates to:
  /// **'Loop video playback'**
  String get settingsLoopVideo;

  /// No description provided for @videoLoopOn.
  ///
  /// In en, this message translates to:
  /// **'Disable loop'**
  String get videoLoopOn;

  /// No description provided for @videoLoopOff.
  ///
  /// In en, this message translates to:
  /// **'Enable loop'**
  String get videoLoopOff;

  /// No description provided for @videoLoopEnabledToast.
  ///
  /// In en, this message translates to:
  /// **'Loop playback enabled'**
  String get videoLoopEnabledToast;

  /// No description provided for @videoLoopDisabledToast.
  ///
  /// In en, this message translates to:
  /// **'Loop playback disabled'**
  String get videoLoopDisabledToast;

  /// No description provided for @liveCardLabel.
  ///
  /// In en, this message translates to:
  /// **'Weibo Live'**
  String get liveCardLabel;

  /// No description provided for @liveStatusLive.
  ///
  /// In en, this message translates to:
  /// **'LIVE'**
  String get liveStatusLive;

  /// No description provided for @liveStatusReplay.
  ///
  /// In en, this message translates to:
  /// **'Replay'**
  String get liveStatusReplay;

  /// No description provided for @liveOpenWebRoom.
  ///
  /// In en, this message translates to:
  /// **'Open live room'**
  String get liveOpenWebRoom;

  /// No description provided for @liveLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading live stream...'**
  String get liveLoading;

  /// No description provided for @liveEndedTitle.
  ///
  /// In en, this message translates to:
  /// **'Live stream ended'**
  String get liveEndedTitle;

  /// No description provided for @liveEndedNoReplayMessage.
  ///
  /// In en, this message translates to:
  /// **'This live stream has ended and has no replay available.'**
  String get liveEndedNoReplayMessage;

  /// No description provided for @liveUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Unable to play live stream'**
  String get liveUnavailableTitle;

  /// No description provided for @liveRestrictedMessage.
  ///
  /// In en, this message translates to:
  /// **'This live stream is paid or restricted and cannot be played in-app.'**
  String get liveRestrictedMessage;

  /// No description provided for @unrecognizedLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Unable to open link'**
  String get unrecognizedLinkTitle;

  /// No description provided for @liveUnavailableMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not recognize or resolve this live link. It may have expired, have no replay, or be unsupported in-app.'**
  String get liveUnavailableMessage;

  /// No description provided for @unrecognizedLinkMessage.
  ///
  /// In en, this message translates to:
  /// **'This link could not be recognized for in-app viewing.'**
  String get unrecognizedLinkMessage;

  /// No description provided for @openInSystemBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get openInSystemBrowser;

  /// No description provided for @linkDialogClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get linkDialogClose;

  /// No description provided for @videoAudioOnly.
  ///
  /// In en, this message translates to:
  /// **'Audio-only mode'**
  String get videoAudioOnly;

  /// No description provided for @copyFullText.
  ///
  /// In en, this message translates to:
  /// **'Copy full text'**
  String get copyFullText;

  /// No description provided for @longPressToRepostAndComment.
  ///
  /// In en, this message translates to:
  /// **'Long-press to repost, comment & like'**
  String get longPressToRepostAndComment;

  /// No description provided for @longPressToRepostAndCommentHint.
  ///
  /// In en, this message translates to:
  /// **'Long-press to repost, comment, or like'**
  String get longPressToRepostAndCommentHint;

  /// No description provided for @repostCommentAccidentalTap.
  ///
  /// In en, this message translates to:
  /// **'Accidental tap? Enable long-press to repost, comment & like'**
  String get repostCommentAccidentalTap;

  /// No description provided for @feedLikeAccidentalTap.
  ///
  /// In en, this message translates to:
  /// **'Accidental like? Enable long-press to repost, comment & like'**
  String get feedLikeAccidentalTap;

  /// No description provided for @bottomTabTopAccidentalTap.
  ///
  /// In en, this message translates to:
  /// **'Accidental scroll to top? Switch to double-tap only'**
  String get bottomTabTopAccidentalTap;

  /// No description provided for @bottomTabTopGuardSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch to double-tap only'**
  String get bottomTabTopGuardSwitch;

  /// No description provided for @videoMuteHabitPrompt.
  ///
  /// In en, this message translates to:
  /// **'Prefer muted videos? Enable mute by default'**
  String get videoMuteHabitPrompt;

  /// No description provided for @followsYouBadge.
  ///
  /// In en, this message translates to:
  /// **'Follows you'**
  String get followsYouBadge;

  /// No description provided for @followBackUser.
  ///
  /// In en, this message translates to:
  /// **'Follow back'**
  String get followBackUser;

  /// No description provided for @commonFollowsTab.
  ///
  /// In en, this message translates to:
  /// **'In common'**
  String get commonFollowsTab;

  /// No description provided for @followedByFollowingSummary.
  ///
  /// In en, this message translates to:
  /// **'Followed by {names} ({count} you follow)'**
  String followedByFollowingSummary(String names, int count);

  /// No description provided for @followedByFollowingSummaryExact.
  ///
  /// In en, this message translates to:
  /// **'Followed by {names} you follow'**
  String followedByFollowingSummaryExact(String names);

  /// No description provided for @commonFollowsSectionMutual.
  ///
  /// In en, this message translates to:
  /// **'Accounts you both follow'**
  String get commonFollowsSectionMutual;

  /// No description provided for @commonFollowsSectionKnownFollowers.
  ///
  /// In en, this message translates to:
  /// **'Followed by people you follow'**
  String get commonFollowsSectionKnownFollowers;

  /// No description provided for @commonFollowsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No common follows'**
  String get commonFollowsEmpty;

  /// No description provided for @settingsAutoRefreshOnColdStart.
  ///
  /// In en, this message translates to:
  /// **'Auto-refresh on launch'**
  String get settingsAutoRefreshOnColdStart;

  /// No description provided for @settingsFeedRefreshOrder.
  ///
  /// In en, this message translates to:
  /// **'After refreshing feed'**
  String get settingsFeedRefreshOrder;

  /// No description provided for @settingsFeedRefreshOrderHint.
  ///
  /// In en, this message translates to:
  /// **'Choose whether refresh jumps to the newest post at the top or keeps your position to read upward.'**
  String get settingsFeedRefreshOrderHint;

  /// No description provided for @feedRefreshOrderNewestFirst.
  ///
  /// In en, this message translates to:
  /// **'Newest to oldest'**
  String get feedRefreshOrderNewestFirst;

  /// No description provided for @feedRefreshOrderOldestFirst.
  ///
  /// In en, this message translates to:
  /// **'Oldest to newest'**
  String get feedRefreshOrderOldestFirst;

  /// No description provided for @weiboRateLimitedTryAgainLater.
  ///
  /// In en, this message translates to:
  /// **'Too many requests, or Weibo verification is required. Try again later.'**
  String get weiboRateLimitedTryAgainLater;

  /// No description provided for @weiboServerErrorTryAgainLater.
  ///
  /// In en, this message translates to:
  /// **'Weibo server error. Try again later.'**
  String get weiboServerErrorTryAgainLater;

  /// No description provided for @unableToParseResponseTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the content. Try again.'**
  String get unableToParseResponseTryAgain;

  /// No description provided for @copyErrorDetails.
  ///
  /// In en, this message translates to:
  /// **'Copy diagnostic'**
  String get copyErrorDetails;

  /// No description provided for @errorDetailsCopied.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic info copied'**
  String get errorDetailsCopied;

  /// No description provided for @followGroupsCreate.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get followGroupsCreate;

  /// No description provided for @followGroupsEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit group'**
  String get followGroupsEdit;

  /// No description provided for @followGroupsRename.
  ///
  /// In en, this message translates to:
  /// **'Edit name & visibility'**
  String get followGroupsRename;

  /// No description provided for @followGroupsDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete group'**
  String get followGroupsDelete;

  /// No description provided for @followGroupsDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete group \"{name}\"? People in this group will stay followed.'**
  String followGroupsDeleteConfirm(String name);

  /// No description provided for @followGroupsNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get followGroupsNameLabel;

  /// No description provided for @followGroupsNameHint.
  ///
  /// In en, this message translates to:
  /// **'Group name (1-8 characters)'**
  String get followGroupsNameHint;

  /// No description provided for @followGroupsNameEmpty.
  ///
  /// In en, this message translates to:
  /// **'Enter a group name'**
  String get followGroupsNameEmpty;

  /// No description provided for @followGroupsNameTooLong.
  ///
  /// In en, this message translates to:
  /// **'Group name must be 8 characters or fewer'**
  String get followGroupsNameTooLong;

  /// No description provided for @followGroupsPublicToggle.
  ///
  /// In en, this message translates to:
  /// **'Public group'**
  String get followGroupsPublicToggle;

  /// No description provided for @followGroupsPublicHint.
  ///
  /// In en, this message translates to:
  /// **'Others can see this group on your profile'**
  String get followGroupsPublicHint;

  /// No description provided for @followGroupsPublicBadge.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get followGroupsPublicBadge;

  /// No description provided for @followGroupsReorder.
  ///
  /// In en, this message translates to:
  /// **'Reorder'**
  String get followGroupsReorder;

  /// No description provided for @followGroupsReorderHint.
  ///
  /// In en, this message translates to:
  /// **'Drag handles to reorder custom groups'**
  String get followGroupsReorderHint;

  /// No description provided for @followGroupsReorderSaved.
  ///
  /// In en, this message translates to:
  /// **'Group order saved'**
  String get followGroupsReorderSaved;

  /// No description provided for @followGroupsCreated.
  ///
  /// In en, this message translates to:
  /// **'Group created'**
  String get followGroupsCreated;

  /// No description provided for @followGroupsUpdated.
  ///
  /// In en, this message translates to:
  /// **'Group updated'**
  String get followGroupsUpdated;

  /// No description provided for @followGroupsDeleted.
  ///
  /// In en, this message translates to:
  /// **'Group deleted'**
  String get followGroupsDeleted;

  /// No description provided for @followGroupsSetGroup.
  ///
  /// In en, this message translates to:
  /// **'Set groups'**
  String get followGroupsSetGroup;

  /// No description provided for @followGroupsSaved.
  ///
  /// In en, this message translates to:
  /// **'Groups saved'**
  String get followGroupsSaved;

  /// No description provided for @followGroupsActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to update groups. Try again.'**
  String get followGroupsActionFailed;

  /// No description provided for @followGroupsAddMembers.
  ///
  /// In en, this message translates to:
  /// **'Add members'**
  String get followGroupsAddMembers;

  /// No description provided for @followGroupsAddMembersAction.
  ///
  /// In en, this message translates to:
  /// **'Add ({count})'**
  String followGroupsAddMembersAction(int count);

  /// No description provided for @followGroupsMembersAdded.
  ///
  /// In en, this message translates to:
  /// **'Added to group'**
  String get followGroupsMembersAdded;

  /// No description provided for @followGroupsRemoveMember.
  ///
  /// In en, this message translates to:
  /// **'Remove from group'**
  String get followGroupsRemoveMember;

  /// No description provided for @followGroupsRemoveMemberConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{name}\" from this group? They will stay followed.'**
  String followGroupsRemoveMemberConfirm(String name);

  /// No description provided for @followGroupsMemberRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed from group'**
  String get followGroupsMemberRemoved;

  /// No description provided for @followGroupsAlreadyInGroup.
  ///
  /// In en, this message translates to:
  /// **'In group'**
  String get followGroupsAlreadyInGroup;

  /// No description provided for @followGroupsSearchFollowingHint.
  ///
  /// In en, this message translates to:
  /// **'Search following'**
  String get followGroupsSearchFollowingHint;

  /// No description provided for @followGroupsManage.
  ///
  /// In en, this message translates to:
  /// **'Manage group'**
  String get followGroupsManage;

  /// No description provided for @followGroupsSpecialFollow.
  ///
  /// In en, this message translates to:
  /// **'Special Follow'**
  String get followGroupsSpecialFollow;

  /// No description provided for @followGroupsNoCustomYet.
  ///
  /// In en, this message translates to:
  /// **'No custom groups yet'**
  String get followGroupsNoCustomYet;

  /// No description provided for @settingsVideoBackgroundExit.
  ///
  /// In en, this message translates to:
  /// **'Video when backgrounded'**
  String get settingsVideoBackgroundExit;

  /// No description provided for @settingsVideoPageExit.
  ///
  /// In en, this message translates to:
  /// **'Video when going back'**
  String get settingsVideoPageExit;

  /// No description provided for @videoExitBehaviorOff.
  ///
  /// In en, this message translates to:
  /// **'Stop playback'**
  String get videoExitBehaviorOff;

  /// No description provided for @videoExitBehaviorFloating.
  ///
  /// In en, this message translates to:
  /// **'Auto floating window'**
  String get videoExitBehaviorFloating;

  /// No description provided for @videoExitBehaviorAudioOnly.
  ///
  /// In en, this message translates to:
  /// **'Audio-only playback'**
  String get videoExitBehaviorAudioOnly;

  /// No description provided for @videoMenuBackgroundExit.
  ///
  /// In en, this message translates to:
  /// **'On background: {mode}'**
  String videoMenuBackgroundExit(String mode);

  /// No description provided for @videoMenuPageExit.
  ///
  /// In en, this message translates to:
  /// **'On exit page: {mode}'**
  String videoMenuPageExit(String mode);

  /// No description provided for @videoMenuGesturesEnabled.
  ///
  /// In en, this message translates to:
  /// **'Gesture controls: On'**
  String get videoMenuGesturesEnabled;

  /// No description provided for @videoMenuGesturesDisabled.
  ///
  /// In en, this message translates to:
  /// **'Gesture controls: Off'**
  String get videoMenuGesturesDisabled;

  /// No description provided for @videoBackgroundExitToast.
  ///
  /// In en, this message translates to:
  /// **'On background: {mode}'**
  String videoBackgroundExitToast(String mode);

  /// No description provided for @videoPageExitToast.
  ///
  /// In en, this message translates to:
  /// **'On exit page: {mode}'**
  String videoPageExitToast(String mode);

  /// No description provided for @topTabDoubleTapSetting.
  ///
  /// In en, this message translates to:
  /// **'Double-tap top tab'**
  String get topTabDoubleTapSetting;

  /// No description provided for @topTabDoubleTapScrollAndRefresh.
  ///
  /// In en, this message translates to:
  /// **'Scroll to top & refresh'**
  String get topTabDoubleTapScrollAndRefresh;

  /// No description provided for @topTabDoubleTapRefreshAtTop.
  ///
  /// In en, this message translates to:
  /// **'Refresh only at top'**
  String get topTabDoubleTapRefreshAtTop;

  /// No description provided for @topTabDoubleTapScrollOnly.
  ///
  /// In en, this message translates to:
  /// **'Scroll to top only'**
  String get topTabDoubleTapScrollOnly;

  /// No description provided for @topTabDoubleTapOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get topTabDoubleTapOff;

  /// No description provided for @detailFoldedCommentsDivider.
  ///
  /// In en, this message translates to:
  /// **'Folded comments below'**
  String get detailFoldedCommentsDivider;

  /// No description provided for @detailPossibleFoldedComments.
  ///
  /// In en, this message translates to:
  /// **'Some comments may be folded'**
  String get detailPossibleFoldedComments;

  /// No description provided for @detailLoadFoldedComments.
  ///
  /// In en, this message translates to:
  /// **'Show hidden comments'**
  String get detailLoadFoldedComments;

  /// No description provided for @detailLoadingFoldedComments.
  ///
  /// In en, this message translates to:
  /// **'Loading hidden comments...'**
  String get detailLoadingFoldedComments;

  /// No description provided for @detailNoFoldedCommentsFound.
  ///
  /// In en, this message translates to:
  /// **'No folded comments found (they may be deleted or restricted by Weibo)'**
  String get detailNoFoldedCommentsFound;

  /// No description provided for @repostOptions.
  ///
  /// In en, this message translates to:
  /// **'Repost options'**
  String get repostOptions;

  /// No description provided for @viewPostDetail.
  ///
  /// In en, this message translates to:
  /// **'View post details'**
  String get viewPostDetail;

  /// No description provided for @viewAuthorProfile.
  ///
  /// In en, this message translates to:
  /// **'View profile'**
  String get viewAuthorProfile;

  /// No description provided for @chatCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get chatCopy;

  /// No description provided for @chatCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get chatCopied;

  /// No description provided for @chatRecall.
  ///
  /// In en, this message translates to:
  /// **'Recall'**
  String get chatRecall;

  /// No description provided for @chatRecalled.
  ///
  /// In en, this message translates to:
  /// **'Message recalled'**
  String get chatRecalled;

  /// No description provided for @chatRecallExpired.
  ///
  /// In en, this message translates to:
  /// **'Messages can only be recalled within 3 minutes'**
  String get chatRecallExpired;

  /// No description provided for @chatReact.
  ///
  /// In en, this message translates to:
  /// **'React'**
  String get chatReact;

  /// No description provided for @chatReactFailed.
  ///
  /// In en, this message translates to:
  /// **'Reaction failed. Try again.'**
  String get chatReactFailed;

  /// No description provided for @chatDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get chatDeleteMessage;

  /// No description provided for @chatDeleteMessageConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this message?'**
  String get chatDeleteMessageConfirm;

  /// No description provided for @chatForward.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get chatForward;

  /// No description provided for @chatActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Action failed. Try again.'**
  String get chatActionFailed;

  /// No description provided for @chatReplyingTo.
  ///
  /// In en, this message translates to:
  /// **'Replying to {sender}'**
  String chatReplyingTo(String sender);

  /// No description provided for @chatCancelReply.
  ///
  /// In en, this message translates to:
  /// **'Cancel reply'**
  String get chatCancelReply;

  /// No description provided for @chatWebImSessionBanner.
  ///
  /// In en, this message translates to:
  /// **'Web sign-in expired. Quote replies and some actions are unavailable.'**
  String get chatWebImSessionBanner;

  /// No description provided for @chatReverifySession.
  ///
  /// In en, this message translates to:
  /// **'Re-verify'**
  String get chatReverifySession;

  /// No description provided for @chatReplyRequiresWebSession.
  ///
  /// In en, this message translates to:
  /// **'Verify web sign-in to quote-reply'**
  String get chatReplyRequiresWebSession;

  /// No description provided for @chatQuoteAttachment.
  ///
  /// In en, this message translates to:
  /// **'[Attachment]'**
  String get chatQuoteAttachment;

  /// No description provided for @viewAllRepliesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{View 1 reply} other{View all {count} replies}}'**
  String viewAllRepliesCount(int count);

  /// No description provided for @repliesCountHeader.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 reply} other{{count} replies}}'**
  String repliesCountHeader(int count);

  /// No description provided for @allRepliesSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'All replies ({count})'**
  String allRepliesSheetTitle(int count);

  /// No description provided for @viewCommentImages.
  ///
  /// In en, this message translates to:
  /// **'View image'**
  String get viewCommentImages;

  /// No description provided for @viewCommentImagesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{View image (1)} other{View images ({count})}}'**
  String viewCommentImagesCount(int count);

  /// No description provided for @deleteComment.
  ///
  /// In en, this message translates to:
  /// **'Delete comment'**
  String get deleteComment;

  /// No description provided for @deleteCommentQuestion.
  ///
  /// In en, this message translates to:
  /// **'Delete this comment?'**
  String get deleteCommentQuestion;

  /// No description provided for @deleteCommentWarning.
  ///
  /// In en, this message translates to:
  /// **'This comment cannot be restored after deletion.'**
  String get deleteCommentWarning;

  /// No description provided for @commentDeleted.
  ///
  /// In en, this message translates to:
  /// **'Comment deleted'**
  String get commentDeleted;

  /// No description provided for @replyInputHint.
  ///
  /// In en, this message translates to:
  /// **'Reply to @{author}...'**
  String replyInputHint(String author);

  /// No description provided for @replyingToTarget.
  ///
  /// In en, this message translates to:
  /// **'Replying to @{author}'**
  String replyingToTarget(String author);

  /// No description provided for @imageCommentPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Photo comment'**
  String get imageCommentPlaceholder;

  /// No description provided for @viewReplyChain.
  ///
  /// In en, this message translates to:
  /// **'View thread'**
  String get viewReplyChain;

  /// No description provided for @replyChainTitle.
  ///
  /// In en, this message translates to:
  /// **'Reply thread'**
  String get replyChainTitle;

  /// No description provided for @backToAllReplies.
  ///
  /// In en, this message translates to:
  /// **'Back to all replies'**
  String get backToAllReplies;

  /// No description provided for @replyChainDeletedComment.
  ///
  /// In en, this message translates to:
  /// **'Original comment deleted'**
  String get replyChainDeletedComment;

  /// No description provided for @replyChainMissingComment.
  ///
  /// In en, this message translates to:
  /// **'Replied comment not loaded or deleted'**
  String get replyChainMissingComment;

  /// No description provided for @replyChainUnloadedSummary.
  ///
  /// In en, this message translates to:
  /// **'Original comment not loaded'**
  String get replyChainUnloadedSummary;

  /// No description provided for @replyChainLoadMoreContext.
  ///
  /// In en, this message translates to:
  /// **'Load more replies for context'**
  String get replyChainLoadMoreContext;

  /// No description provided for @replyChainFootnote.
  ///
  /// In en, this message translates to:
  /// **'Showing replies found among loaded comments'**
  String get replyChainFootnote;

  /// No description provided for @settingsStripPhotoExif.
  ///
  /// In en, this message translates to:
  /// **'Remove photo EXIF data on upload'**
  String get settingsStripPhotoExif;

  /// No description provided for @bottomTabCurrentIconTap.
  ///
  /// In en, this message translates to:
  /// **'Tapping active bottom tab'**
  String get bottomTabCurrentIconTap;

  /// No description provided for @bottomTabTapSingleTopDoubleRefresh.
  ///
  /// In en, this message translates to:
  /// **'Single tap to top, double tap to refresh'**
  String get bottomTabTapSingleTopDoubleRefresh;

  /// No description provided for @bottomTabTapDoubleTopOnly.
  ///
  /// In en, this message translates to:
  /// **'Double tap to top only'**
  String get bottomTabTapDoubleTopOnly;

  /// No description provided for @segmentSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get segmentSystem;

  /// No description provided for @segmentExtraLarge.
  ///
  /// In en, this message translates to:
  /// **'XL'**
  String get segmentExtraLarge;

  /// No description provided for @settingsFollowSystemTextSize.
  ///
  /// In en, this message translates to:
  /// **'Use system text size'**
  String get settingsFollowSystemTextSize;

  /// No description provided for @settingsGroupAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get settingsGroupAccount;

  /// No description provided for @settingsGroupFeedMediaControls.
  ///
  /// In en, this message translates to:
  /// **'Feed, media & controls'**
  String get settingsGroupFeedMediaControls;

  /// No description provided for @settingsGroupNotificationsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Notifications & privacy'**
  String get settingsGroupNotificationsPrivacy;

  /// No description provided for @settingsGroupDataSupportAbout.
  ///
  /// In en, this message translates to:
  /// **'Data, support & about'**
  String get settingsGroupDataSupportAbout;

  /// No description provided for @settingsFeedCardPreferences.
  ///
  /// In en, this message translates to:
  /// **'Feed cards & reading options'**
  String get settingsFeedCardPreferences;

  /// No description provided for @settingsVideoPlaybackPreferences.
  ///
  /// In en, this message translates to:
  /// **'Video & Live Photo options'**
  String get settingsVideoPlaybackPreferences;

  /// No description provided for @settingsNavigationGesturePreferences.
  ///
  /// In en, this message translates to:
  /// **'Navigation & gesture options'**
  String get settingsNavigationGesturePreferences;

  /// No description provided for @settingsFilterHideContentTypes.
  ///
  /// In en, this message translates to:
  /// **'Hide content types'**
  String get settingsFilterHideContentTypes;

  /// No description provided for @settingsOfficialBlockingGroup.
  ///
  /// In en, this message translates to:
  /// **'Synced Weibo blocks'**
  String get settingsOfficialBlockingGroup;

  /// No description provided for @settingsPendingOfflineSaves.
  ///
  /// In en, this message translates to:
  /// **'Pending offline saves'**
  String get settingsPendingOfflineSaves;

  /// No description provided for @settingsPermissionsAndGuide.
  ///
  /// In en, this message translates to:
  /// **'Permissions & setup guide'**
  String get settingsPermissionsAndGuide;

  /// No description provided for @settingsEnabledCountValue.
  ///
  /// In en, this message translates to:
  /// **'{enabled}/{total} on'**
  String settingsEnabledCountValue(int enabled, int total);

  /// No description provided for @officialBlockingRemoveKeywordQuestion.
  ///
  /// In en, this message translates to:
  /// **'Remove Weibo keyword filter \"{keyword}\"? Local filters will stay.'**
  String officialBlockingRemoveKeywordQuestion(String keyword);

  /// No description provided for @officialBlockingRemoveKeywordAction.
  ///
  /// In en, this message translates to:
  /// **'Remove filter'**
  String get officialBlockingRemoveKeywordAction;

  /// No description provided for @officialBlockingRemovePostQuestion.
  ///
  /// In en, this message translates to:
  /// **'Unblock this post on Weibo?'**
  String get officialBlockingRemovePostQuestion;

  /// No description provided for @officialBlockingResultUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm the change. Refresh to check.'**
  String get officialBlockingResultUnconfirmed;

  /// No description provided for @officialBlockingKeywordsTitle.
  ///
  /// In en, this message translates to:
  /// **'Weibo muted keywords'**
  String get officialBlockingKeywordsTitle;

  /// No description provided for @officialBlockingPostsTitle.
  ///
  /// In en, this message translates to:
  /// **'Weibo hidden posts'**
  String get officialBlockingPostsTitle;

  /// No description provided for @officialBlockingKeywordsNote.
  ///
  /// In en, this message translates to:
  /// **'Synced from your Weibo account. Official keyword filters expire after 30 days.'**
  String get officialBlockingKeywordsNote;

  /// No description provided for @officialBlockingPostsNote.
  ///
  /// In en, this message translates to:
  /// **'Synced from your Weibo account. Manages individual posts hidden from your feed.'**
  String get officialBlockingPostsNote;

  /// No description provided for @officialBlockingAddKeyword.
  ///
  /// In en, this message translates to:
  /// **'Add Weibo muted keyword'**
  String get officialBlockingAddKeyword;

  /// No description provided for @officialBlockingAddPost.
  ///
  /// In en, this message translates to:
  /// **'Hide a post by ID'**
  String get officialBlockingAddPost;

  /// No description provided for @officialBlockingShowingCached.
  ///
  /// In en, this message translates to:
  /// **'Showing last synced copy. Refresh to verify.'**
  String get officialBlockingShowingCached;

  /// No description provided for @officialBlockingPostTitle.
  ///
  /// In en, this message translates to:
  /// **'Post {id}'**
  String officialBlockingPostTitle(String id);

  /// No description provided for @officialBlockingScopeUnknown.
  ///
  /// In en, this message translates to:
  /// **'Scope unavailable'**
  String get officialBlockingScopeUnknown;

  /// No description provided for @officialBlockingPostUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Post content unavailable'**
  String get officialBlockingPostUnavailable;

  /// No description provided for @officialBlockingEmptyKeywords.
  ///
  /// In en, this message translates to:
  /// **'No Weibo muted keywords'**
  String get officialBlockingEmptyKeywords;

  /// No description provided for @officialBlockingEmptyPosts.
  ///
  /// In en, this message translates to:
  /// **'No Weibo hidden posts'**
  String get officialBlockingEmptyPosts;

  /// No description provided for @officialBlockingKeywordLabel.
  ///
  /// In en, this message translates to:
  /// **'Keyword'**
  String get officialBlockingKeywordLabel;

  /// No description provided for @officialBlockingPostIdLabel.
  ///
  /// In en, this message translates to:
  /// **'Numeric post ID'**
  String get officialBlockingPostIdLabel;

  /// No description provided for @officialBlockingScopePosts.
  ///
  /// In en, this message translates to:
  /// **'Feed posts'**
  String get officialBlockingScopePosts;

  /// No description provided for @officialBlockingExpires30Days.
  ///
  /// In en, this message translates to:
  /// **'Active for 30 days'**
  String get officialBlockingExpires30Days;

  /// No description provided for @officialBlockingScopeInteractions.
  ///
  /// In en, this message translates to:
  /// **'Interactions'**
  String get officialBlockingScopeInteractions;

  /// No description provided for @officialBlockingScopeInteractionsHint.
  ///
  /// In en, this message translates to:
  /// **'Comments, reposts, and message requests'**
  String get officialBlockingScopeInteractionsHint;

  /// No description provided for @officialBlockingPostEffectHint.
  ///
  /// In en, this message translates to:
  /// **'This post will be hidden from your home feed.'**
  String get officialBlockingPostEffectHint;

  /// No description provided for @officialBlockingInputRetained.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm the change. Refresh to check; your input was kept.'**
  String get officialBlockingInputRetained;

  /// No description provided for @officialBlockingConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get officialBlockingConfirmAction;

  /// No description provided for @officialPrefsTitle.
  ///
  /// In en, this message translates to:
  /// **'Weibo privacy & watermarks'**
  String get officialPrefsTitle;

  /// No description provided for @officialPrefsReadOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'Read-only summary of your Weibo web settings.'**
  String get officialPrefsReadOnlyNote;

  /// No description provided for @officialPrefsSignInRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Weibo first.'**
  String get officialPrefsSignInRequired;

  /// No description provided for @officialPrefsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load settings. Try again.'**
  String get officialPrefsLoadFailed;

  /// No description provided for @officialPrefsRefreshFailedCached.
  ///
  /// In en, this message translates to:
  /// **'Refresh failed. Showing saved copy.'**
  String get officialPrefsRefreshFailedCached;

  /// No description provided for @officialPrefsLastChecked.
  ///
  /// In en, this message translates to:
  /// **'Last synced: {time}'**
  String officialPrefsLastChecked(String time);

  /// No description provided for @officialPrefsSavedCopySuffix.
  ///
  /// In en, this message translates to:
  /// **' - Saved copy'**
  String get officialPrefsSavedCopySuffix;

  /// No description provided for @officialPrefsPrivacySection.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get officialPrefsPrivacySection;

  /// No description provided for @officialPrefsEmptySummary.
  ///
  /// In en, this message translates to:
  /// **'No preference details available.'**
  String get officialPrefsEmptySummary;

  /// No description provided for @officialPrefsWatermarkSection.
  ///
  /// In en, this message translates to:
  /// **'Watermarks'**
  String get officialPrefsWatermarkSection;

  /// No description provided for @officialPrefsWatermarkBottomCenter.
  ///
  /// In en, this message translates to:
  /// **'Bottom center'**
  String get officialPrefsWatermarkBottomCenter;

  /// No description provided for @officialPrefsWatermarkCenter.
  ///
  /// In en, this message translates to:
  /// **'Center'**
  String get officialPrefsWatermarkCenter;

  /// No description provided for @officialPrefsAvailableChoices.
  ///
  /// In en, this message translates to:
  /// **'Options: {choices}'**
  String officialPrefsAvailableChoices(String choices);

  /// No description provided for @officialPrefsReadOnlyAccount.
  ///
  /// In en, this message translates to:
  /// **'Change on Weibo web'**
  String get officialPrefsReadOnlyAccount;

  /// No description provided for @officialOptionMyFollowers.
  ///
  /// In en, this message translates to:
  /// **'My followers'**
  String get officialOptionMyFollowers;

  /// No description provided for @officialOptionAllFollowers.
  ///
  /// In en, this message translates to:
  /// **'All followers'**
  String get officialOptionAllFollowers;

  /// No description provided for @officialOptionFollowed7Days.
  ///
  /// In en, this message translates to:
  /// **'Following for 7+ days'**
  String get officialOptionFollowed7Days;

  /// No description provided for @officialOptionFollowed100Days.
  ///
  /// In en, this message translates to:
  /// **'Following for 100+ days'**
  String get officialOptionFollowed100Days;

  /// No description provided for @officialOptionCoreFans.
  ///
  /// In en, this message translates to:
  /// **'Core fans'**
  String get officialOptionCoreFans;

  /// No description provided for @officialOptionAllTime.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get officialOptionAllTime;

  /// No description provided for @officialOptionLast3Years.
  ///
  /// In en, this message translates to:
  /// **'Past 3 years'**
  String get officialOptionLast3Years;

  /// No description provided for @officialOptionLast1Year.
  ///
  /// In en, this message translates to:
  /// **'Past year'**
  String get officialOptionLast1Year;

  /// No description provided for @officialOptionLastHalfYear.
  ///
  /// In en, this message translates to:
  /// **'Past 6 months'**
  String get officialOptionLastHalfYear;

  /// No description provided for @officialOptionCustomTime.
  ///
  /// In en, this message translates to:
  /// **'Custom range'**
  String get officialOptionCustomTime;

  /// No description provided for @officialOptionCustomYear.
  ///
  /// In en, this message translates to:
  /// **'Custom range - {year}'**
  String officialOptionCustomYear(String year);

  /// No description provided for @officialProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get officialProfileTitle;

  /// No description provided for @officialProfileWebTitle.
  ///
  /// In en, this message translates to:
  /// **'Weibo web profile editor'**
  String get officialProfileWebTitle;

  /// No description provided for @officialProfileSaved.
  ///
  /// In en, this message translates to:
  /// **'Profile saved'**
  String get officialProfileSaved;

  /// No description provided for @officialProfileSaveUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm save. Refresh before trying again.'**
  String get officialProfileSaveUnconfirmed;

  /// No description provided for @officialProfileSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save changes. Check your input and try again.'**
  String get officialProfileSaveFailed;

  /// No description provided for @officialProfileOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this page. Try again.'**
  String get officialProfileOpenFailed;

  /// No description provided for @officialProfileNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get officialProfileNotSet;

  /// No description provided for @officialProfileGenderMale.
  ///
  /// In en, this message translates to:
  /// **'Male'**
  String get officialProfileGenderMale;

  /// No description provided for @officialProfileGenderFemale.
  ///
  /// In en, this message translates to:
  /// **'Female'**
  String get officialProfileGenderFemale;

  /// No description provided for @officialProfileBirthdayZodiacOnly.
  ///
  /// In en, this message translates to:
  /// **'Zodiac sign only'**
  String get officialProfileBirthdayZodiacOnly;

  /// No description provided for @officialProfileBirthdayShow.
  ///
  /// In en, this message translates to:
  /// **'Show birthday'**
  String get officialProfileBirthdayShow;

  /// No description provided for @officialProfileRelSingle.
  ///
  /// In en, this message translates to:
  /// **'Single'**
  String get officialProfileRelSingle;

  /// No description provided for @officialProfileRelLooking.
  ///
  /// In en, this message translates to:
  /// **'Looking for a relationship'**
  String get officialProfileRelLooking;

  /// No description provided for @officialProfileRelCrush.
  ///
  /// In en, this message translates to:
  /// **'Have a crush'**
  String get officialProfileRelCrush;

  /// No description provided for @officialProfileRelComplicated.
  ///
  /// In en, this message translates to:
  /// **'It\'s complicated'**
  String get officialProfileRelComplicated;

  /// No description provided for @officialProfileRelDating.
  ///
  /// In en, this message translates to:
  /// **'In a relationship'**
  String get officialProfileRelDating;

  /// No description provided for @officialProfileRelEngaged.
  ///
  /// In en, this message translates to:
  /// **'Engaged'**
  String get officialProfileRelEngaged;

  /// No description provided for @officialProfileRelMarried.
  ///
  /// In en, this message translates to:
  /// **'Married'**
  String get officialProfileRelMarried;

  /// No description provided for @officialProfileRelSeparated.
  ///
  /// In en, this message translates to:
  /// **'Separated'**
  String get officialProfileRelSeparated;

  /// No description provided for @officialProfileRelDivorced.
  ///
  /// In en, this message translates to:
  /// **'Divorced'**
  String get officialProfileRelDivorced;

  /// No description provided for @officialProfileRelWidowed.
  ///
  /// In en, this message translates to:
  /// **'Widowed'**
  String get officialProfileRelWidowed;

  /// No description provided for @officialProfileLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load profile details. Refresh and try again.'**
  String get officialProfileLoadFailed;

  /// No description provided for @officialProfileStaleBanner.
  ///
  /// In en, this message translates to:
  /// **'Showing cached profile. Refresh to edit.'**
  String get officialProfileStaleBanner;

  /// No description provided for @officialProfileNickname.
  ///
  /// In en, this message translates to:
  /// **'Nickname'**
  String get officialProfileNickname;

  /// No description provided for @officialProfileBio.
  ///
  /// In en, this message translates to:
  /// **'Bio'**
  String get officialProfileBio;

  /// No description provided for @officialProfileGender.
  ///
  /// In en, this message translates to:
  /// **'Gender'**
  String get officialProfileGender;

  /// No description provided for @officialProfileBirthday.
  ///
  /// In en, this message translates to:
  /// **'Birthday'**
  String get officialProfileBirthday;

  /// No description provided for @officialProfileBirthdayVisibility.
  ///
  /// In en, this message translates to:
  /// **'Birthday visibility'**
  String get officialProfileBirthdayVisibility;

  /// No description provided for @officialProfileLocation.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get officialProfileLocation;

  /// No description provided for @officialProfileHometown.
  ///
  /// In en, this message translates to:
  /// **'Hometown'**
  String get officialProfileHometown;

  /// No description provided for @officialProfileRelationship.
  ///
  /// In en, this message translates to:
  /// **'Relationship'**
  String get officialProfileRelationship;

  /// No description provided for @officialProfileMoreFields.
  ///
  /// In en, this message translates to:
  /// **'More profile details'**
  String get officialProfileMoreFields;

  /// No description provided for @officialProfileMoreFieldsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Edit education, work, and verification on Weibo web'**
  String get officialProfileMoreFieldsSubtitle;

  /// No description provided for @officialProfileAccountChangedTitle.
  ///
  /// In en, this message translates to:
  /// **'Account changed'**
  String get officialProfileAccountChangedTitle;

  /// No description provided for @officialProfileAccountChangedBody.
  ///
  /// In en, this message translates to:
  /// **'Go back and reopen Edit profile.'**
  String get officialProfileAccountChangedBody;

  /// No description provided for @officialProfileProvince.
  ///
  /// In en, this message translates to:
  /// **'Province / region'**
  String get officialProfileProvince;

  /// No description provided for @officialProfileCity.
  ///
  /// In en, this message translates to:
  /// **'City / district'**
  String get officialProfileCity;

  /// No description provided for @keepAliveNotificationTitle.
  ///
  /// In en, this message translates to:
  /// **'Weibo notifications'**
  String get keepAliveNotificationTitle;

  /// No description provided for @keepAliveNotificationSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Checking for new messages in the background'**
  String get keepAliveNotificationSubtitle;

  /// No description provided for @noFollowingYet.
  ///
  /// In en, this message translates to:
  /// **'Not following anyone yet'**
  String get noFollowingYet;

  /// No description provided for @noFollowersYet.
  ///
  /// In en, this message translates to:
  /// **'No followers yet'**
  String get noFollowersYet;

  /// No description provided for @unableToLoadBookmarks.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load bookmarks. Try again.'**
  String get unableToLoadBookmarks;

  /// No description provided for @unableToReadBookmarks.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read bookmarks. Try again.'**
  String get unableToReadBookmarks;

  /// No description provided for @unableToLoadLikedPosts.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load liked posts. Try again.'**
  String get unableToLoadLikedPosts;

  /// No description provided for @unableToReadLikedPosts.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read liked posts. Try again.'**
  String get unableToReadLikedPosts;

  /// No description provided for @weiboLiveFallbackTitle.
  ///
  /// In en, this message translates to:
  /// **'Weibo Live'**
  String get weiboLiveFallbackTitle;

  /// No description provided for @weiboLiveAuthorTitle.
  ///
  /// In en, this message translates to:
  /// **'{author}\'s Weibo Live'**
  String weiboLiveAuthorTitle(String author);

  /// No description provided for @weiboVideoFallbackTitle.
  ///
  /// In en, this message translates to:
  /// **'Weibo video'**
  String get weiboVideoFallbackTitle;

  /// No description provided for @profileSectionPosts.
  ///
  /// In en, this message translates to:
  /// **'Posts'**
  String get profileSectionPosts;

  /// No description provided for @profileSectionFeatured.
  ///
  /// In en, this message translates to:
  /// **'Featured'**
  String get profileSectionFeatured;

  /// No description provided for @profileSectionVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get profileSectionVideos;

  /// No description provided for @profileSectionAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get profileSectionAlbum;

  /// No description provided for @profileSectionSuperTopics.
  ///
  /// In en, this message translates to:
  /// **'Super Topics'**
  String get profileSectionSuperTopics;

  /// No description provided for @profileSectionArticles.
  ///
  /// In en, this message translates to:
  /// **'Articles'**
  String get profileSectionArticles;

  /// No description provided for @emojiCategoryDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get emojiCategoryDefault;

  /// No description provided for @emojiCategoryPopular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get emojiCategoryPopular;

  /// No description provided for @emojiCategoryMood.
  ///
  /// In en, this message translates to:
  /// **'Mood'**
  String get emojiCategoryMood;

  /// No description provided for @emojiCategoryAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get emojiCategoryAnime;

  /// No description provided for @emojiCategoryOthers.
  ///
  /// In en, this message translates to:
  /// **'Others'**
  String get emojiCategoryOthers;

  /// No description provided for @emojiCategoryThemes.
  ///
  /// In en, this message translates to:
  /// **'Themes'**
  String get emojiCategoryThemes;

  /// No description provided for @emojiCategoryMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get emojiCategoryMore;

  /// No description provided for @emojiSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search emoji'**
  String get emojiSearchHint;

  /// No description provided for @emojiSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matching emoji'**
  String get emojiSearchEmpty;

  /// No description provided for @feedGapLoadFailedTapRetry.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load gap. Tap to retry'**
  String get feedGapLoadFailedTapRetry;

  /// No description provided for @detailFoldedLoadFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load - Tap to retry'**
  String get detailFoldedLoadFailedRetry;

  /// No description provided for @returnToReadingUpdated.
  ///
  /// In en, this message translates to:
  /// **'Previous position was updated'**
  String get returnToReadingUpdated;

  /// No description provided for @pollMoreOptionsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} options'**
  String pollMoreOptionsCount(int count);

  /// No description provided for @detailJumpToTargetComment.
  ///
  /// In en, this message translates to:
  /// **'View target comment'**
  String get detailJumpToTargetComment;

  /// No description provided for @chatJumpToLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get chatJumpToLatest;

  /// No description provided for @chatNewMessagesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new message} other{{count} new messages}}'**
  String chatNewMessagesCount(int count);

  /// No description provided for @chatLocateInContext.
  ///
  /// In en, this message translates to:
  /// **'Show in chat'**
  String get chatLocateInContext;

  /// No description provided for @chatAttachmentClearsReply.
  ///
  /// In en, this message translates to:
  /// **'Attachment sent separately; quote reply kept for your text'**
  String get chatAttachmentClearsReply;

  /// No description provided for @chatQuotedMessageNotFound.
  ///
  /// In en, this message translates to:
  /// **'Original message not found'**
  String get chatQuotedMessageNotFound;

  /// No description provided for @searchLookupByUidTitle.
  ///
  /// In en, this message translates to:
  /// **'Open profile for user ID {uid}'**
  String searchLookupByUidTitle(String uid);

  /// No description provided for @searchClearActiveFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get searchClearActiveFilters;

  /// No description provided for @viewEditHistory.
  ///
  /// In en, this message translates to:
  /// **'View edit history'**
  String get viewEditHistory;

  /// No description provided for @editHistoryAddedMedia.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get editHistoryAddedMedia;

  /// No description provided for @editHistoryRemovedMedia.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get editHistoryRemovedMedia;

  /// No description provided for @postAuthorBadge.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get postAuthorBadge;

  /// No description provided for @settingsMuteLiveStream.
  ///
  /// In en, this message translates to:
  /// **'Mute live streams by default'**
  String get settingsMuteLiveStream;

  /// No description provided for @liveMenuDefaultMuteEnabled.
  ///
  /// In en, this message translates to:
  /// **'Mute live streams by default: On'**
  String get liveMenuDefaultMuteEnabled;

  /// No description provided for @liveMenuDefaultMuteDisabled.
  ///
  /// In en, this message translates to:
  /// **'Mute live streams by default: Off'**
  String get liveMenuDefaultMuteDisabled;

  /// No description provided for @liveDefaultMuteEnabledToast.
  ///
  /// In en, this message translates to:
  /// **'Live streams will start muted by default'**
  String get liveDefaultMuteEnabledToast;

  /// No description provided for @liveDefaultMuteDisabledToast.
  ///
  /// In en, this message translates to:
  /// **'Live streams will start with sound on'**
  String get liveDefaultMuteDisabledToast;

  /// No description provided for @chatStartNew.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get chatStartNew;

  /// No description provided for @chatStartConversation.
  ///
  /// In en, this message translates to:
  /// **'Start chat'**
  String get chatStartConversation;

  /// No description provided for @chatPinConversation.
  ///
  /// In en, this message translates to:
  /// **'Pin chat'**
  String get chatPinConversation;

  /// No description provided for @chatUnpinConversation.
  ///
  /// In en, this message translates to:
  /// **'Unpin chat'**
  String get chatUnpinConversation;

  /// No description provided for @chatMuteConversation.
  ///
  /// In en, this message translates to:
  /// **'Mute notifications'**
  String get chatMuteConversation;

  /// No description provided for @chatUnmuteConversation.
  ///
  /// In en, this message translates to:
  /// **'Unmute notifications'**
  String get chatUnmuteConversation;

  /// No description provided for @chatMarkConversationRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get chatMarkConversationRead;

  /// No description provided for @chatDeleteConversation.
  ///
  /// In en, this message translates to:
  /// **'Delete chat'**
  String get chatDeleteConversation;

  /// No description provided for @chatDeleteConversationConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove this chat and clear its message history?'**
  String get chatDeleteConversationConfirm;

  /// No description provided for @chatRemoveFromListConfirm.
  ///
  /// In en, this message translates to:
  /// **'Hide this group from the chat list on this device without leaving the group?'**
  String get chatRemoveFromListConfirm;

  /// No description provided for @chatGroupDescription.
  ///
  /// In en, this message translates to:
  /// **'Group description'**
  String get chatGroupDescription;

  /// No description provided for @chatGroupEditDescription.
  ///
  /// In en, this message translates to:
  /// **'Edit group description'**
  String get chatGroupEditDescription;

  /// No description provided for @chatGroupDescriptionEmpty.
  ///
  /// In en, this message translates to:
  /// **'No description'**
  String get chatGroupDescriptionEmpty;

  /// No description provided for @chatGroupTransferOwner.
  ///
  /// In en, this message translates to:
  /// **'Transfer ownership'**
  String get chatGroupTransferOwner;

  /// No description provided for @chatGroupTransferOwnerConfirm.
  ///
  /// In en, this message translates to:
  /// **'Transfer group ownership to {name}? You will no longer be the group owner'**
  String chatGroupTransferOwnerConfirm(String name);

  /// No description provided for @chatSelectText.
  ///
  /// In en, this message translates to:
  /// **'Select text'**
  String get chatSelectText;

  /// No description provided for @chatMentionMember.
  ///
  /// In en, this message translates to:
  /// **'Mention member'**
  String get chatMentionMember;

  /// No description provided for @chatMentionAll.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get chatMentionAll;

  /// No description provided for @chatTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get chatTakePhoto;

  /// No description provided for @chatForwardImage.
  ///
  /// In en, this message translates to:
  /// **'Forward image'**
  String get chatForwardImage;

  /// No description provided for @notificationHideDetails.
  ///
  /// In en, this message translates to:
  /// **'Hide message details in notifications'**
  String get notificationHideDetails;

  /// No description provided for @notificationHideDetailsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Show unread counts only without sender names or message previews'**
  String get notificationHideDetailsSubtitle;

  /// No description provided for @mediaSaveAllOriginals.
  ///
  /// In en, this message translates to:
  /// **'Save all originals'**
  String get mediaSaveAllOriginals;

  /// No description provided for @mediaSaveAllOriginalsCount.
  ///
  /// In en, this message translates to:
  /// **'Save all originals ({count})'**
  String mediaSaveAllOriginalsCount(int count);

  /// No description provided for @mediaSaveUnsavedOnlyCount.
  ///
  /// In en, this message translates to:
  /// **'Save unsaved only ({count})'**
  String mediaSaveUnsavedOnlyCount(int count);

  /// No description provided for @mediaResaveAllCount.
  ///
  /// In en, this message translates to:
  /// **'Save all again ({count})'**
  String mediaResaveAllCount(int count);

  /// No description provided for @mediaBatchAlreadySavedMessage.
  ///
  /// In en, this message translates to:
  /// **'All {count} original images are already saved to Photos. Save them again?'**
  String mediaBatchAlreadySavedMessage(int count);

  /// No description provided for @mediaBatchSavingProgress.
  ///
  /// In en, this message translates to:
  /// **'Saving originals ({current}/{total})'**
  String mediaBatchSavingProgress(int current, int total);

  /// No description provided for @mediaBatchSavedAll.
  ///
  /// In en, this message translates to:
  /// **'Saved all {count} original images'**
  String mediaBatchSavedAll(int count);

  /// No description provided for @mediaBatchSavedPartial.
  ///
  /// In en, this message translates to:
  /// **'Saved {saved} of {total}; {failed} failed'**
  String mediaBatchSavedPartial(int saved, int total, int failed);

  /// No description provided for @videoQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get videoQuality;

  /// No description provided for @videoQualityAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get videoQualityAuto;

  /// No description provided for @videoQualitySwitched.
  ///
  /// In en, this message translates to:
  /// **'Quality: {quality}'**
  String videoQualitySwitched(String quality);

  /// No description provided for @videoQualityUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No other quality options available'**
  String get videoQualityUnavailable;

  /// No description provided for @videoQualityFailedFallback.
  ///
  /// In en, this message translates to:
  /// **'Selected quality unavailable; switched back to Auto'**
  String get videoQualityFailedFallback;

  /// No description provided for @videoSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get videoSubtitles;

  /// No description provided for @videoSubtitlesOff.
  ///
  /// In en, this message translates to:
  /// **'Subtitles off'**
  String get videoSubtitlesOff;

  /// No description provided for @videoSubtitlesOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original subtitles'**
  String get videoSubtitlesOriginal;

  /// No description provided for @videoSubtitlesTranslated.
  ///
  /// In en, this message translates to:
  /// **'Translated subtitles'**
  String get videoSubtitlesTranslated;

  /// No description provided for @videoSubtitlesTranslatedLang.
  ///
  /// In en, this message translates to:
  /// **'Translated subtitles ({language} to Chinese)'**
  String videoSubtitlesTranslatedLang(String language);

  /// No description provided for @videoSubtitlesEnabledToast.
  ///
  /// In en, this message translates to:
  /// **'Subtitles enabled'**
  String get videoSubtitlesEnabledToast;

  /// No description provided for @videoSubtitlesDisabledToast.
  ///
  /// In en, this message translates to:
  /// **'Subtitles disabled'**
  String get videoSubtitlesDisabledToast;

  /// No description provided for @videoSubtitlesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load subtitles'**
  String get videoSubtitlesLoadFailed;

  /// No description provided for @pollVoteAction.
  ///
  /// In en, this message translates to:
  /// **'Vote'**
  String get pollVoteAction;

  /// No description provided for @pollVoteSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Vote submitted'**
  String get pollVoteSubmitted;

  /// No description provided for @pollVoteCancel.
  ///
  /// In en, this message translates to:
  /// **'Withdraw vote'**
  String get pollVoteCancel;

  /// No description provided for @pollVoteCancelConfirm.
  ///
  /// In en, this message translates to:
  /// **'Withdraw your vote from this poll?'**
  String get pollVoteCancelConfirm;

  /// No description provided for @pollVoteCancelled.
  ///
  /// In en, this message translates to:
  /// **'Vote withdrawn'**
  String get pollVoteCancelled;

  /// No description provided for @pollSelectAtLeast.
  ///
  /// In en, this message translates to:
  /// **'Select at least {count} options'**
  String pollSelectAtLeast(int count);

  /// No description provided for @pollSelectAtMost.
  ///
  /// In en, this message translates to:
  /// **'Select at most {count} options'**
  String pollSelectAtMost(int count);

  /// No description provided for @pollVotedSelectionBadge.
  ///
  /// In en, this message translates to:
  /// **'Voted'**
  String get pollVotedSelectionBadge;

  /// No description provided for @webPageOriginalColors.
  ///
  /// In en, this message translates to:
  /// **'Show original page colors'**
  String get webPageOriginalColors;

  /// No description provided for @webPageDarkAdaptation.
  ///
  /// In en, this message translates to:
  /// **'Enable dark page adaptation'**
  String get webPageDarkAdaptation;

  /// No description provided for @chatSendFailedTapToRetry.
  ///
  /// In en, this message translates to:
  /// **'Failed to send. Tap ! to retry or delete'**
  String get chatSendFailedTapToRetry;

  /// No description provided for @chatRetrySend.
  ///
  /// In en, this message translates to:
  /// **'Resend'**
  String get chatRetrySend;

  /// No description provided for @chatDeleteFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete unsent message'**
  String get chatDeleteFailedMessage;

  /// No description provided for @systemShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share to flutterweibo'**
  String get systemShareTitle;

  /// No description provided for @systemShareToNewPost.
  ///
  /// In en, this message translates to:
  /// **'New post'**
  String get systemShareToNewPost;

  /// No description provided for @systemShareToChat.
  ///
  /// In en, this message translates to:
  /// **'Send in chat'**
  String get systemShareToChat;

  /// No description provided for @systemShareOpenWeiboLink.
  ///
  /// In en, this message translates to:
  /// **'Open Weibo link'**
  String get systemShareOpenWeiboLink;

  /// No description provided for @iosUpdateInstallSideStore.
  ///
  /// In en, this message translates to:
  /// **'Install with SideStore'**
  String get iosUpdateInstallSideStore;

  /// No description provided for @iosUpdateInstallAltStore.
  ///
  /// In en, this message translates to:
  /// **'Install with AltStore'**
  String get iosUpdateInstallAltStore;

  /// No description provided for @iosUpdateDownloadIpa.
  ///
  /// In en, this message translates to:
  /// **'Download IPA in browser'**
  String get iosUpdateDownloadIpa;

  /// No description provided for @iosUpdateCopyIpaLink.
  ///
  /// In en, this message translates to:
  /// **'Copy IPA download link'**
  String get iosUpdateCopyIpaLink;

  /// No description provided for @iosUpdateLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied IPA download link'**
  String get iosUpdateLinkCopied;

  /// No description provided for @tabletSelectChatPrompt.
  ///
  /// In en, this message translates to:
  /// **'Select a conversation to start chatting'**
  String get tabletSelectChatPrompt;

  /// No description provided for @tabletCloseDetailPane.
  ///
  /// In en, this message translates to:
  /// **'Close detail pane'**
  String get tabletCloseDetailPane;

  /// No description provided for @detailWriteCommentPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Write a comment...'**
  String get detailWriteCommentPlaceholder;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
