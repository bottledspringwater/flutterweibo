import '../update/app_updater.dart';
import '../update/app_update_sheet.dart';
import '../settings/app_preferences_store.dart';
import '../settings/background_blur_settings.dart';
import '../settings/photo_exif_settings.dart';
import 'package:clock/clock.dart';
import 'home_top_bar_glass_settings.dart';
import 'top_tab_double_tap_settings.dart';
import '../detail/detail_action_bar_settings.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import 'tab_page_controller.dart';
import 'tab_swipe_settings.dart';
import 'glass_bottom_navigation.dart';
import 'scroll_chrome_scaffold.dart';
import 'home_board_navigation.dart';
import '../emoji/emoji_text.dart';
import '../feed/repost_grouping_settings.dart';
import '../feed/feed_actions_settings.dart';
import '../feed/feed_refresh_settings.dart';
import '../feed/ip_location_settings.dart';
import '../feed/media_system_control.dart';
import '../feed/video_playback_settings.dart';
import '../feed/video_viewer.dart'
    show pickVideoExitBehavior, videoExitBehaviorLabel;
import '../reading/reading_position_settings.dart';
import '../reading/reading_position.dart';
import '../messages/notifications/notification_settings.dart';
import '../settings/official_blocking.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../reading/reading_text_settings.dart';
import '../feed/keyword_filters.dart';
import '../profile/subscription_store.dart';
import '../settings/backup/backup_payload.dart';
import '../settings/backup/backup_restore_page.dart';
import '../settings/backup/backup_settings.dart';
import '../reading/reading_store.dart';
import '../reading/storage_page.dart';
import '../l10n/app_localizations.dart';
import '../l10n/app_language.dart';
import '../l10n/ui_text.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../diagnostics/diagnostic_log.dart';
import '../diagnostics/diagnostic_report_page.dart';
import '../messages/messages_api.dart';
import '../messages/messages_page.dart';
import '../feed/home_boards.dart';
import '../feed/timeline_image_settings.dart';
import '../messages/unread_counts.dart';
import '../messages/notifications/notification_types.dart';
import '../messages/notifications/weibo_notification_preferences.dart';
import '../messages/notifications/weibo_notification_display.dart';
import '../identity/identity_display_settings.dart';
import '../identity/user_identity.dart';
import '../identity/user_name.dart';
import '../profile/profile_api.dart';
import '../reading/cached_image.dart';
import '../ui/app_ui.dart';

enum ShellNavigationDestination { messages, account }

class ShellNavigationRequest {
  const ShellNavigationRequest.messages(this.id, {this.messageKind})
      : destination = ShellNavigationDestination.messages;
  const ShellNavigationRequest.account(this.id)
      : destination = ShellNavigationDestination.account,
        messageKind = null;

  final int id;
  final ShellNavigationDestination destination;
  final MessageKind? messageKind;
}

class ClientShell extends StatefulWidget {
  static double homeFeedTopInsetOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_HomeFeedTopInset>()?.value ??
      0;

  static double homeFeedBottomInsetOf(BuildContext context) => math.max(
        MediaQuery.paddingOf(context).bottom,
        MediaQuery.viewPaddingOf(context).bottom +
            GlassBottomNavigation.overlayClearance,
      );

  const ClientShell(
      {super.key,
      this.appUpdater,
      required this.feedBuilder,
      required this.onFeedSelected,
      required this.accountStatus,
      this.accountRestoring = false,
      this.accountUnavailable = false,
      this.onRetryVerify,
      required this.authenticated,
      required this.onLogin,
      required this.onSearch,
      required this.onProfile,
      required this.onClearSession,
      this.accountName,
      this.accountProfile,
      this.defaultHomeFeed,
      this.boards = homeBoards,
      this.homeFeedOwner,
      this.homeBoardCatalogPending = false,
      this.homeNavigationRequest = 0,
      this.navigationRequest,
      this.homeFeedSessionRevision = 0,
      this.themeMode = ThemeMode.system,
      this.onThemeChanged,
      this.pureBlackDark = false,
      this.onPureBlackChanged,
      this.onMessages,
      this.onMarkNotificationsRead,
      this.onNotificationSettings,
      this.onOpenSetupWizard,
      this.onOfficialSettings,
      this.onEditProfile,
      this.officialBlocking,
      this.backgroundNotifications,
      this.onClearSearchHistory,
      this.onMentions,
      this.chatsBuilder,
      this.notificationFeedBuilder,
      this.unread = const UnreadCounts(),
      this.notificationPreferences,
      this.preferences,
      this.onAccountLibrary,
      this.onOfflineLibrary,
      this.timelinePageLimit,
      this.onRestoreTimelinePageLimit,
      this.backupSubscriptions,
      this.backupSessionGeneration,
      this.readingStore,
      this.onPeople,
      this.onFollowGroups,
      this.onBoardPanelOpened,
      this.onSubscriptions,
      this.onCompose,
      this.onNewPost,
      this.onSwitchAccount,
      this.onRefreshPage,
      this.onExitApp,
      this.accountPageBuilder,
      this.searchBuilder});

  /// Builds the signed-in user's unified profile for the 「我的」 destination.
  /// It owns its top bar and receives the shell's scroll controller and
  /// settings action.
  final Widget Function(BuildContext context, ScrollController scroll,
      VoidCallback openSettings)? accountPageBuilder;
  final Widget Function(BuildContext, TabPageController, bool showHotSearch)?
      searchBuilder;
  final ValueChanged<MessageKind>? onMessages;
  final Future<bool?> Function()? onMarkNotificationsRead;
  final VoidCallback? onMentions,
      onNotificationSettings,
      onOpenSetupWizard,
      onOfficialSettings,
      onEditProfile;
  final OfficialBlockingSettings? officialBlocking;
  final NotificationSettings? backgroundNotifications;
  final Future<void> Function()? onClearSearchHistory;
  final VoidCallback? onFollowGroups;
  final VoidCallback? onBoardPanelOpened;
  final Widget Function(
    BuildContext context,
    ScrollController? scroll,
    List<Widget> leadingItems,
  )? chatsBuilder;
  final Widget Function(
    BuildContext context,
    MessageKind kind,
    ScrollController scroll,
    int category,
  )? notificationFeedBuilder;
  final UnreadCounts unread;
  final WeiboNotificationPreferences? notificationPreferences;
  final ClientShellPreferences? preferences;
  final VoidCallback? onOfflineLibrary;
  final ValueNotifier<int>? timelinePageLimit;
  final Future<void> Function(int)? onRestoreTimelinePageLimit;
  final SubscriptionStore? backupSubscriptions;
  final int Function()? backupSessionGeneration;
  final ReadingStore? readingStore;
  final VoidCallback? onAccountLibrary, onPeople, onCompose;

  /// Opens the composer and reports whether it closed empty without sending.
  final Future<bool> Function()? onNewPost;
  final VoidCallback? onSwitchAccount;
  final VoidCallback? onSubscriptions;
  final Widget Function(int index, ScrollController scroll) feedBuilder;
  final Future<void> Function(int? activeFeed)? onRefreshPage;
  final Future<void> Function()? onExitApp;
  final ValueChanged<int?> onFeedSelected;
  final Object accountStatus;
  final bool accountRestoring, accountUnavailable;
  final VoidCallback? onRetryVerify;
  final String? accountName;
  final UserProfile? accountProfile;
  final int? defaultHomeFeed;
  final Map<int, HomeBoard> boards;
  final String? homeFeedOwner;
  final bool homeBoardCatalogPending;
  final int homeNavigationRequest, homeFeedSessionRevision;
  final ShellNavigationRequest? navigationRequest;
  final bool authenticated;
  final AppUpdateController? appUpdater;
  final VoidCallback onLogin, onProfile;
  final void Function(String query, bool showHotSearch) onSearch;
  final Future<void> Function() onClearSession;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode)? onThemeChanged;
  final bool pureBlackDark;
  final Future<void> Function(bool)? onPureBlackChanged;
  @override
  State<ClientShell> createState() => _ClientShellState();
}

enum _AccountAction { login, logout }

enum _ShellPage { home, messages, account, search }

enum _NavigationOption {
  hideBarsOnScroll('hide_bars_on_scroll', Copy.hideNavigationWhileScrolling),
  bannerTop('banner_tap_top', Copy.tapTheHeaderToScrollToTop),
  bottomTop('bottom_tap_top', Copy.tapTheCurrentTabToScrollTo),
  bottomRefresh('bottom_double_refresh', Copy.doubleTapTheCurrentTabToRefresh),
  bottomDoubleTapTopOnly(
      'bottom_double_tap_top_only', Copy.tapTheCurrentTabToScrollTo),
  searchHotFeed('search_hot_feed', Copy.showHotSearchFeed);

  const _NavigationOption(this.key, this.label);
  bool get enabledByDefault =>
      this != hideBarsOnScroll && this != bottomDoubleTapTopOnly;
  final String key;
  final Copy label;
  String get storageKey => 'weibo.appearance.$key';
}

Set<_NavigationOption> get _defaultNavigation =>
    _NavigationOption.values.where((option) => option.enabledByDefault).toSet();

const _defaultBoards = {'latest', 'following', 'recommended'};

final _builtInBoardKeys = homeBoards.values.map((board) => board.key).toSet();

/// In-memory appearance preferences loaded before the first shell is mounted.
class ClientShellPreferences {
  ClientShellPreferences._(this._values);

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      storageNamespace: 'weibo_ui',
    ),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _boardPreference = 'weibo.appearance.home_boards';
  static const _boardOrderPreference = 'weibo.appearance.home_board_order';
  static const _defaultBoardPreference = 'weibo.appearance.home_default_boards';
  static const _lastBoardPreference = 'weibo.appearance.home_last_boards';
  static const _notificationCategoriesPreference =
      'weibo.appearance.notification_categories';
  static const _longPressToComposeKey =
      'weibo.appearance.long_press_to_compose';

  final Map<String, String?> _values;

  static Future<ClientShellPreferences> load() async {
    final keys = [
      for (final option in _NavigationOption.values) option.storageKey,
      _longPressToComposeKey,
      _boardPreference,
      _boardOrderPreference,
      _defaultBoardPreference,
      _lastBoardPreference,
      _notificationCategoriesPreference,
    ];
    final entries = await Future.wait(keys.map((key) async {
      try {
        return MapEntry(key,
            await AppPreferencesStore.instance.read(key, legacy: _storage));
      } catch (_) {
        return MapEntry<String, String?>(key, null);
      }
    }));
    return ClientShellPreferences._(Map.fromEntries(entries));
  }

  Set<_NavigationOption> get _navigation => {
        for (final option in _NavigationOption.values)
          if ((_values[option.storageKey] ?? '${option.enabledByDefault}') ==
              'true')
            option,
      };

  bool get longPressToCompose => _values[_longPressToComposeKey] == 'true';

  List<String> _readBoardList(String key) {
    try {
      final decoded = jsonDecode(_values[key] ?? '[]');
      if (decoded is List) {
        return decoded
            .whereType<String>()
            .where(isPersistableHomeBoardKey)
            .toSet()
            .toList();
      }
    } on FormatException {
      // Use the built-in catalog when the stored value is malformed.
    }
    return const [];
  }

  Set<String>? get _boards {
    final saved = _readBoardList(_boardPreference).toSet();
    return saved.isEmpty ? null : saved;
  }

  List<String> get _boardOrder => _readBoardList(_boardOrderPreference);

  Map<String, String> _readOwnerBoards(String preferenceKey) {
    try {
      final decoded = jsonDecode(_values[preferenceKey] ?? '{}');
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.key is String &&
                entry.value is String &&
                isPersistableHomeBoardKey(entry.value as String))
              entry.key as String: entry.value as String,
        };
      }
    } on FormatException {
      // Older or malformed preferences preserve the normal landing.
    }
    return {};
  }

  Map<String, String> get _defaultHomeBoards =>
      _readOwnerBoards(_defaultBoardPreference);

  Map<String, String> get _lastHomeBoards =>
      _readOwnerBoards(_lastBoardPreference);

  static int? _validNotificationCategory(MessageKind kind, Object? raw) {
    if (raw is! int || raw < 0) return null;
    return switch (kind) {
      MessageKind.reposts => raw < MentionCategory.values.length ? raw : null,
      MessageKind.comments => raw < CommentCategory.values.length ? raw : null,
      MessageKind.likes => null,
    };
  }

  static Map<MessageKind, int> _parseNotificationCategories(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final parsed = <MessageKind, int>{};
        for (final kind in const [MessageKind.reposts, MessageKind.comments]) {
          final valid = _validNotificationCategory(kind, decoded[kind.name]);
          if (valid != null) parsed[kind] = valid;
        }
        return parsed;
      }
    } on FormatException {
      // Ignore malformed stored filter state and fall back to defaults.
    }
    return {};
  }

  Map<MessageKind, int> get _notificationCategories =>
      _parseNotificationCategories(_values[_notificationCategoriesPreference]);

  static Future<int> readNotificationCategory(MessageKind kind) async {
    if (kind == MessageKind.likes) return 0;
    try {
      final raw = await AppPreferencesStore.instance
          .read(_notificationCategoriesPreference, legacy: _storage);
      return _parseNotificationCategories(raw)[kind] ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> writeNotificationCategory(
      MessageKind kind, int category) async {
    if (_validNotificationCategory(kind, category) == null) return;
    try {
      final raw = await AppPreferencesStore.instance
          .read(_notificationCategoriesPreference, legacy: _storage);
      final map = _parseNotificationCategories(raw);
      map[kind] = category;
      final encoded = jsonEncode({
        for (final entry in map.entries) entry.key.name: entry.value,
      });
      await AppPreferencesStore.instance.write(
        _notificationCategoriesPreference,
        encoded,
        legacy: _storage,
      );
    } catch (_) {
      // Non-critical persistence failure should not disrupt reading.
    }
  }

  bool needsHomeBoardCatalog(String owner) {
    final key = _lastHomeBoards[owner] ?? _defaultHomeBoards[owner];
    if (key == null || _builtInBoardKeys.contains(key)) return false;
    return _lastHomeBoards[owner] != null || (_boards?.contains(key) ?? false);
  }
}

// Nested destinations can forward a shell gesture to their visible indicator.
class _NestedPageRefreshController extends AppRefreshController {
  Future<void> Function()? nestedRefresh;

  @override
  void setFallback(Future<void> Function()? fallback) {
    nestedRefresh = fallback;
    super.setFallback(fallback);
  }
}

class _ClientShellState extends State<ClientShell> with RestorationMixin {
  late ClientShellPreferences? _preferences = widget.preferences;
  late Set<String>? _storedPins = _preferences?._boards;
  late List<String> _boardOrder = _preferences?._boardOrder ?? const [];
  late Map<String, String> _defaultHomeBoards =
      _preferences?._defaultHomeBoards ?? {};
  late Map<String, String> _lastHomeBoards =
      _preferences?._lastHomeBoards ?? {};
  bool _awaitingDefaultBoard = false;
  String get _boardOwner => widget.homeFeedOwner ?? 'guest';
  String? get _savedDefaultBoard => _defaultHomeBoards[_boardOwner];
  String? get _savedLastBoard => _lastHomeBoards[_boardOwner];
  String? get _landingBoardKey => _savedLastBoard ?? _savedDefaultBoard;
  bool _showBoardPanel = false;
  bool _editingBoards = false;
  final _boardSheetRevision = ValueNotifier<int>(0);
  BuildContext? _boardSheetContext;
  final _visitedFeeds = <int>{};
  final _selectedTabKey = GlobalKey();
  late final _homePages = PageController(
      initialPage: _homeFeedIds.indexOf(_currentFeed), keepPage: false);
  final _homePageProgress = ValueNotifier<double?>(null);
  final _selectedMessageTabKey = GlobalKey();
  final _messagePageProgress = ValueNotifier<double?>(null);
  bool _syncingHomePage = false;
  int _homeSyncRevision = 0;
  bool _animatingHomePage = false;
  int? _handledNavigationRequestId;
  int? _temporaryFeed;
  final _visitedPages = <_ShellPage>{};
  final _searchTab = TabPageController();
  TabPageController? get _activeTab =>
      _destination == _ShellPage.search ? _searchTab : null;

  bool _available(_ShellPage page) =>
      page != _ShellPage.search || widget.searchBuilder != null;
  late final _navigationOptions =
      ValueNotifier(widget.preferences?._navigation ?? _defaultNavigation);
  final _editedOptions = <_NavigationOption>{};
  bool _navigationRestored = false;
  late final _longPressToCompose =
      ValueNotifier(widget.preferences?.longPressToCompose ?? false);
  bool _editedComposeGuard = false;
  bool _showedComposeHint = false;
  bool _showedBottomTapGuardHint = false;
  DateTime? _lastSingleTapTopAt;
  (_ShellPage, int?)? _lastSingleTapTopPage;
  late final _appearance = Listenable.merge([
    _navigationOptions,
    _longPressToCompose,
    HomeTopBarGlassSettings.enabled,
  ]);
  MessageKind _notificationKind = MessageKind.reposts;
  final _feedScrolls = <int, ScrollController>{};
  ScrollController _feedScroll(int id) =>
      _feedScrolls.putIfAbsent(id, ScrollController.new);
  final _homeRefreshControllers = <int, AppRefreshController>{};
  AppRefreshController _homeRefresh(int id) =>
      _homeRefreshControllers.putIfAbsent(id, AppRefreshController.new);
  final _chatsRefreshController = AppRefreshController();
  final _notificationRefreshControllers = {
    for (final kind in MessageKind.values) kind: AppRefreshController(),
  };
  final _accountRefreshController = _NestedPageRefreshController();
  final _searchRefreshController = _NestedPageRefreshController();
  final _notificationScrolls = {
    for (final kind in MessageKind.values) kind: ScrollController(),
  };
  final _chatsScroll = ScrollController();
  bool _showChats = false;
  bool _openedMessages = false;
  final _accountScroll = ScrollController();
  Timer? _pendingBottomTap;
  (_ShellPage, int?)? _refreshingPage;
  Future<void> _pendingPreferenceWrite = Future.value();
  static int _landingFeed(ClientShell shell) =>
      shell.defaultHomeFeed ?? (shell.authenticated ? 3 : 1);
  late int _currentFeed;

  List<int> get _pinnedFeeds {
    final byKey = {
      for (final entry in widget.boards.entries) entry.value.key: entry.key
    };
    final saved = _storedPins ?? _defaultBoards;
    final pins = [
      for (final key in {..._boardOrder, ...saved})
        if (byKey[key] case final id? when saved.contains(key)) id,
    ];
    if (pins.isNotEmpty) return pins;
    // Restore saved custom keys when their account groups are discovered.
    return [
      for (final key in _defaultBoards)
        if (byKey[key] case final id?) id,
    ];
  }

  List<int> get _homeFeedIds {
    final pins = _pinnedFeeds;
    final temporary = _temporaryFeed;
    return [
      ...pins,
      if (temporary != null &&
          !pins.contains(temporary) &&
          widget.boards.containsKey(temporary))
        temporary,
    ];
  }

  int get _defaultPinnedFeed {
    final pins = _pinnedFeeds;
    final saved = _savedDefaultBoard;
    if (saved != null) {
      return pins.where((id) => widget.boards[id]?.key == saved).firstOrNull ??
          pins.first;
    }
    final landing = _landingFeed(widget);
    return pins.contains(landing) ? landing : pins.first;
  }

  void _resetHomeLanding() {
    final landing = _landingFeed(widget);
    final desiredKey = _landingBoardKey;
    final desiredId = desiredKey == null
        ? null
        : widget.boards.entries
            .where((entry) => entry.value.key == desiredKey)
            .firstOrNull
            ?.key;
    _awaitingDefaultBoard = widget.homeBoardCatalogPending &&
        widget.homeFeedOwner != null &&
        desiredKey != null &&
        !_builtInBoardKeys.contains(desiredKey) &&
        desiredId == null &&
        (_savedLastBoard != null ||
            _preferences?.needsHomeBoardCatalog(widget.homeFeedOwner!) == true);
    if (desiredId != null) {
      _temporaryFeed = _pinnedFeeds.contains(desiredId) ? null : desiredId;
      _setCurrentFeed(desiredId, visited: !_awaitingDefaultBoard);
      return;
    }
    // Hot remains the legacy guest landing until a board is explicitly chosen.
    _temporaryFeed = _storedPins == null && desiredKey == null && landing == 1
        ? landing
        : null;
    _setCurrentFeed(_temporaryFeed ?? _defaultPinnedFeed,
        visited: !_awaitingDefaultBoard);
  }

  void _rememberLastHomeBoard(String key) {
    if (!isPersistableHomeBoardKey(key)) return;
    final owner = _boardOwner;
    if (_lastHomeBoards[owner] == key) return;
    final next = {..._lastHomeBoards, owner: key};
    _lastHomeBoards = next;
    final encoded = jsonEncode(next);
    widget.preferences?._values[ClientShellPreferences._lastBoardPreference] =
        encoded;
    _pendingPreferenceWrite = _pendingPreferenceWrite.then((_) async {
      try {
        await AppPreferencesStore.instance.write(
          ClientShellPreferences._lastBoardPreference,
          encoded,
          legacy: ClientShellPreferences._storage,
        );
      } catch (_) {
        // Non-critical persistence failure should not disrupt reading.
      }
    });
  }

  void _setCurrentFeed(int id, {bool visited = true}) {
    _currentFeed = id;
    if (visited) _visitedFeeds.add(id);
    _barsHidden = false;
    _scrollTravel = 0;
  }

  void _syncHomePage({bool animate = false}) {
    final revision = ++_homeSyncRevision;
    _syncingHomePage = true;
    _animatingHomePage = false;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || revision != _homeSyncRevision) return;
      final index = _homeFeedIds.indexOf(_currentFeed);
      try {
        if (!_awaitingDefaultBoard &&
            _homePages.hasClients &&
            index >= 0 &&
            (_homePages.page != index ||
                _homePages.position.isScrollingNotifier.value)) {
          final position = _homePages.position;
          final targetPixels = position.hasViewportDimension
              ? index * position.viewportDimension
              : null;
          final staleExtent = targetPixels != null &&
              position.hasContentDimensions &&
              targetPixels > position.maxScrollExtent + 0.5;
          if (animate && !appReduceMotion(context) && !staleExtent) {
            _animatingHomePage = true;
            await _homePages.animateToPage(index,
                duration: snappySpringDuration, curve: snappySpringCurve);
          } else {
            _homePages.jumpToPage(index);
          }
        }
      } finally {
        if (mounted && revision == _homeSyncRevision) {
          _syncingHomePage = false;
          _animatingHomePage = false;
          if (!_awaitingDefaultBoard && index >= 0) {
            _homePageProgress.value = index.toDouble();
          }
          _revealHomeTab();
        }
      }
    });
  }

  void _onHomePageScroll() {
    if ((_syncingHomePage && !_animatingHomePage) || !_homePages.hasClients)
      return;
    _homePageProgress.value = _homePages.page;
  }

  void _revealHomeTab() {
    final tab = _selectedTabKey.currentContext;
    if (tab == null) return;
    final duration = appReduceMotion(tab)
        ? Duration.zero
        : const Duration(milliseconds: 140);
    unawaited(Scrollable.ensureVisible(tab,
        alignment: .5, duration: duration, curve: Curves.easeOutCubic));
  }

  bool _barsHidden = false;
  double _scrollTravel = 0;
  bool _wheelInput = false;
  final _restoredDestination = RestorableInt(_ShellPage.home.index);
  DateTime? _lastExitBackPressAt;
  Timer? _exitBackTimer;
  bool _autoRetriedAccountVerify = false;

  void _maybeRetryAccountVerify() {
    if (_destination != _ShellPage.account ||
        widget.authenticated ||
        !widget.accountUnavailable ||
        widget.accountRestoring ||
        widget.onRetryVerify == null ||
        _autoRetriedAccountVerify) return;
    _autoRetriedAccountVerify = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _destination == _ShellPage.account &&
          !widget.authenticated &&
          widget.accountUnavailable &&
          !widget.accountRestoring) {
        widget.onRetryVerify?.call();
      }
    });
  }

  _ShellPage get _destination => _ShellPage.values[_restoredDestination.value];

  @override
  String get restorationId => 'client_shell';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    _resetExitBack();
    registerForRestoration(_restoredDestination, 'destination');
    if (_restoredDestination.value < 0 ||
        _restoredDestination.value >= _ShellPage.values.length ||
        (_navigationRestored && !_available(_destination))) {
      _restoredDestination.value = _ShellPage.home.index;
    }
    final appliedRequest = _applyNavigationRequest(fromDidUpdateWidget: false);
    if (_destination == _ShellPage.messages) _openedMessages = true;
    _visitedPages.add(_destination);
    _maybeRetryAccountVerify();
    if (appliedRequest) {
      _postNavigationRequest(widget.navigationRequest!.destination);
    } else if (!initialRestore) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reportFeed();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _resetHomeLanding();
    _homePages.addListener(_onHomePageScroll);
    _navigationRestored = widget.preferences != null;
    if (_navigationRestored) {
      _syncHomePage();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reportFeed();
      });
    } else {
      unawaited(_restorePreferences());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
  }

  @override
  void didUpdateWidget(covariant ClientShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final needsHome = _navigationRestored && !_available(_destination);
    final goHome =
        widget.homeNavigationRequest != oldWidget.homeNavigationRequest;
    final ownerChanged = widget.homeFeedOwner != oldWidget.homeFeedOwner;
    final sessionChanged =
        widget.homeFeedSessionRevision != oldWidget.homeFeedSessionRevision;
    final landingChanged = _landingFeed(widget) != _landingFeed(oldWidget);
    final catalogChanged = oldWidget.boards != widget.boards;
    final oldFeed = _currentFeed;
    final wasAwaiting = _awaitingDefaultBoard;
    final catalogResolved = wasAwaiting &&
        (!widget.homeBoardCatalogPending ||
            widget.boards.values.any((board) => board.key == _landingBoardKey));
    if (goHome || needsHome) {
      _resetExitBack();
      _restoredDestination.value = _ShellPage.home.index;
      _visitedPages.add(_ShellPage.home);
    }
    final appliedRequest = _applyNavigationRequest(fromDidUpdateWidget: true);
    // A failed retry passes through restoring before returning to unavailable.
    if (widget.authenticated ||
        oldWidget.authenticated != widget.authenticated ||
        ownerChanged ||
        (!widget.accountRestoring &&
            (!widget.accountUnavailable ||
                (!oldWidget.accountRestoring &&
                    oldWidget.accountStatus != widget.accountStatus)))) {
      _autoRetriedAccountVerify = false;
    }
    _maybeRetryAccountVerify();
    if (ownerChanged) {
      _visitedFeeds.clear();
      _homeRefreshControllers.clear();
      _chatsRefreshController.reset();
      for (final controller in _notificationRefreshControllers.values) {
        controller.reset();
      }
      _accountRefreshController.reset();
      _searchRefreshController.reset();
    }
    if (catalogChanged) {
      _visitedFeeds.removeWhere((id) => !widget.boards.containsKey(id));
      _homeRefreshControllers
          .removeWhere((id, _) => !widget.boards.containsKey(id));
    }
    if (goHome ||
        ownerChanged ||
        landingChanged ||
        catalogResolved ||
        !_homeFeedIds.contains(_currentFeed)) {
      _cancelBottomTap();
      // didUpdateWidget runs during build: never pop the sheet route here.
      _closeBoardPanel(deferSheet: true);
      _resetHomeLanding();
    }
    if (catalogChanged || oldFeed != _currentFeed || ownerChanged || goHome) {
      _syncHomePage();
    }
    if (catalogChanged ||
        ownerChanged ||
        widget.authenticated != oldWidget.authenticated) {
      // Sibling-route ValueListenableBuilders must not rebuild mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _boardSheetContext != null) _notifyBoardSheet();
      });
    }
    if (appliedRequest) {
      _postNavigationRequest(widget.navigationRequest!.destination);
    } else if (oldFeed != _currentFeed ||
        needsHome ||
        goHome ||
        ownerChanged ||
        wasAwaiting != _awaitingDefaultBoard ||
        sessionChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reportFeed();
      });
    }
  }

  Future<void> _restorePreferences() async {
    final preferences = await ClientShellPreferences.load();
    if (!mounted) return;
    final savedOptions = preferences._navigation;
    final next = {
      for (final option in _NavigationOption.values)
        if (_editedOptions.contains(option)
            ? _enabled(option)
            : savedOptions.contains(option))
          option,
    };
    _applyOptions(next);
    if (!_editedComposeGuard) {
      _longPressToCompose.value = preferences.longPressToCompose;
    }
    setState(() {
      _navigationRestored = true;
      _preferences = preferences;
      _boardOrder = preferences._boardOrder;
      _storedPins = preferences._boards;
      _defaultHomeBoards = preferences._defaultHomeBoards;
      _lastHomeBoards = preferences._lastHomeBoards;
      for (final entry in preferences._notificationCategories.entries) {
        if (!_editedNotificationCategories.contains(entry.key)) {
          _notificationCategories[entry.key] = entry.value;
        }
      }
      _visitedFeeds.clear();
      _resetHomeLanding();
    });
    _syncHomePage();
    _notifyBoardSheet();
    _reportFeed();
  }

  void _setNavigationOption(_NavigationOption option, bool enabled) {
    _updateNavigationOption(option, enabled);
    _savePreference(option.storageKey, '$enabled',
        isCurrent: () => _enabled(option) == enabled);
  }

  void _updateNavigationOption(_NavigationOption option, bool enabled) {
    _editedOptions.add(option);
    if (option == _NavigationOption.hideBarsOnScroll) {
      _barsHidden = false;
      _scrollTravel = 0;
    }
    _cancelBottomTap();
    final next = {..._navigationOptions.value};
    if (enabled) {
      next.add(option);
    } else {
      next.remove(option);
    }
    _applyOptions(next);
  }

  void _savePreference(String key, String value,
      {required bool Function() isCurrent}) {
    widget.preferences?._values[key] = value;
    _pendingPreferenceWrite = _pendingPreferenceWrite.then((_) async {
      try {
        await AppPreferencesStore.instance.write(
          key,
          value,
          legacy: ClientShellPreferences._storage,
        );
      } catch (_) {
        if (mounted && isCurrent()) {
          showAppToast(
              context, ui(context, Copy.couldNotSaveSettingsChangesApplyUntil),
              tone: AppToastTone.error);
        }
      }
    });
  }

  void _applyOptions(Set<_NavigationOption> options) {
    _navigationOptions.value = options;
    if (!_available(_destination)) _select(_ShellPage.home);
  }

  bool _enabled(_NavigationOption option) =>
      _navigationOptions.value.contains(option);

  Widget _navigationSwitch(_NavigationOption option, {String? title}) =>
      ValueListenableBuilder<Set<_NavigationOption>>(
        valueListenable: _navigationOptions,
        builder: (context, enabled, _) => AppSwitchRow(
          icon: Icons.trending_up_rounded,
          title: title ?? ui(context, option.label),
          value: enabled.contains(option),
          onChanged: (value) => _setNavigationOption(option, value),
        ),
      );

  (_ShellPage, int?) get _currentPage => (
        _destination,
        _destination == _ShellPage.home ? _currentFeed : null,
      );

  ScrollController? get _activeDestinationScroll => switch (_destination) {
        _ShellPage.home => _feedScroll(_currentFeed),
        _ShellPage.messages => _selectedMessageTab == null
            ? _chatsScroll
            : _notificationScrolls[_selectedMessageTab],
        _ShellPage.account => _accountScroll,
        _ShellPage.search => _searchTab.scroll,
      };

  AppRefreshController get _activeRefreshController => switch (_destination) {
        _ShellPage.home => _homeRefresh(_currentFeed),
        _ShellPage.messages => _selectedMessageTab == null
            ? _chatsRefreshController
            : _notificationRefreshControllers[_selectedMessageTab]!,
        _ShellPage.account => _accountRefreshController,
        _ShellPage.search => _searchRefreshController,
      };

  Future<void> _handleTopTabDoubleTap() => performTopTabDoubleTap(
        scroll: _activeDestinationScroll,
        scrollToTop: _scrollToTopAsync,
        onRefresh: _refreshPage,
      );

  void _scrollToTop() => scrollControllerToTop(_activeDestinationScroll);

  Future<void> _scrollToTopAsync() =>
      scrollControllerToTopAsync(_activeDestinationScroll);

  void _cancelBottomTap() {
    _pendingBottomTap?.cancel();
    _pendingBottomTap = null;
  }

  void _recordSingleTapScrollToTop() {
    if (_enabled(_NavigationOption.bottomDoubleTapTopOnly)) return;
    _lastSingleTapTopAt = clock.now();
    _lastSingleTapTopPage = _currentPage;
  }

  void _onReturnToReadingTapped() {
    final tappedAt = _lastSingleTapTopAt;
    final tappedPage = _lastSingleTapTopPage;
    _lastSingleTapTopAt = null;
    _lastSingleTapTopPage = null;
    if (tappedAt == null ||
        tappedPage != _currentPage ||
        _enabled(_NavigationOption.bottomDoubleTapTopOnly) ||
        _showedBottomTapGuardHint ||
        clock.now().difference(tappedAt) > const Duration(seconds: 3) ||
        !mounted) {
      return;
    }
    _showedBottomTapGuardHint = true;
    final strings = _strings(context);
    showAppToast(
      context,
      strings.bottomTabTopAccidentalTap,
      actionLabel: strings.bottomTabTopGuardSwitch,
      persist: false,
      onAction: () {
        if (!mounted) return;
        _setNavigationOption(_NavigationOption.bottomDoubleTapTopOnly, true);
        showAppToast(
          context,
          strings.settingsEnabled,
          tone: AppToastTone.success,
        );
      },
    );
  }

  void _onBottomTap(_ShellPage destination) {
    if (destination != _destination) {
      unawaited(AppHaptics.selection(context));
      _select(destination);
      return;
    }
    if (_enabled(_NavigationOption.bottomDoubleTapTopOnly)) {
      if (_pendingBottomTap != null) {
        _cancelBottomTap();
        _scrollToTop();
        return;
      }
      _pendingBottomTap = Timer(kDoubleTapTimeout, () {
        _pendingBottomTap = null;
      });
      return;
    }
    final canRefresh = _enabled(_NavigationOption.bottomRefresh) &&
        (widget.onRefreshPage != null ||
            _activeTab != null ||
            _activeRefreshController.hasIndicator ||
            (_destination == _ShellPage.account &&
                _accountRefreshController.nestedRefresh != null));
    if (!canRefresh) {
      if (_enabled(_NavigationOption.bottomTop)) {
        _recordSingleTapScrollToTop();
        _scrollToTop();
      }
      return;
    }
    if (_pendingBottomTap != null) {
      _cancelBottomTap();
      unawaited(_handleBottomDoubleTap());
      return;
    }
    final page = _currentPage;
    _pendingBottomTap = Timer(kDoubleTapTimeout, () {
      _pendingBottomTap = null;
      if (mounted &&
          page == _currentPage &&
          ModalRoute.of(context)?.isCurrent != false &&
          _enabled(_NavigationOption.bottomTop)) {
        _recordSingleTapScrollToTop();
        _scrollToTop();
      }
    });
  }

  Future<void> _handleBottomDoubleTap() async {
    final page = _currentPage;
    final scroll = _activeDestinationScroll;
    final displaced = scroll != null &&
        scroll.hasClients &&
        scroll.positions.length == 1 &&
        scroll.position.hasContentDimensions &&
        (scroll.position.pixels - scroll.position.minScrollExtent).abs() >= 2.0;
    if (_enabled(_NavigationOption.bottomTop)) await _scrollToTopAsync();
    if (displaced) await WidgetsBinding.instance.endOfFrame;
    if (mounted && page == _currentPage) await _refreshPage();
  }

  Future<void> _refreshPage() async {
    if (!mounted) return;
    final tab = _activeTab;
    final refresh = widget.onRefreshPage;
    final activeController = _activeRefreshController;
    if (activeController.isRefreshing || _refreshingPage != null) return;
    final useNativeIndicator = activeController.hasIndicator;
    final nestedRefresh = activeController is _NestedPageRefreshController
        ? activeController.nestedRefresh
        : null;
    final showProgress = !useNativeIndicator && nestedRefresh == null;
    if (showProgress && refresh == null && tab == null) return;
    final page = _currentPage;
    if (showProgress) setState(() => _refreshingPage = page);
    try {
      if (useNativeIndicator) {
        await activeController.trigger();
      } else if (nestedRefresh != null) {
        await nestedRefresh();
      } else if (tab != null) {
        await tab.refresh();
      } else if (refresh != null) {
        await refresh(page.$2);
      }
    } catch (_) {
      if (mounted && _currentPage == page) {
        showAppToast(context, ui(context, Copy.unableToRefreshTryAgain),
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted && showProgress) setState(() => _refreshingPage = null);
    }
  }

  void _saveBoardPreference(String key, Object values) {
    final value = jsonEncode(values);
    _preferences?._values[key] = value;
    _pendingPreferenceWrite = _pendingPreferenceWrite.then((_) async {
      try {
        await AppPreferencesStore.instance.write(
          key,
          value,
          legacy: ClientShellPreferences._storage,
        );
      } catch (_) {
        if (mounted) {
          showAppToast(
              context, ui(context, Copy.couldNotSaveYourHomeFeedPreferences),
              tone: AppToastTone.error);
        }
      }
    });
  }

  void _toggleBoard(String key) {
    final pins = _pinnedFeeds.map((id) => widget.boards[id]!.key).toSet();
    if (pins.length == 1 && pins.contains(key)) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      showAppToast(context, strings.homeBoardsKeepOne,
          tone: AppToastTone.neutral);
      return;
    }
    final next = {...?_storedPins, ...pins};
    final current = _currentFeed;
    final removingDefault = pins.contains(key) && key == _savedDefaultBoard;
    setState(() {
      if (!next.remove(key)) next.add(key);
      _storedPins = next;
      if (removingDefault) {
        _defaultHomeBoards[_boardOwner] =
            widget.boards[_defaultPinnedFeed]!.key;
      }
      if (widget.boards[_temporaryFeed]?.key == key) _temporaryFeed = null;
      if (!_homeFeedIds.contains(current)) _resetHomeLanding();
    });
    _syncHomePage();
    if (current != _currentFeed) _reportFeed();
    _notifyBoardSheet();
    _saveBoardPreference(
        ClientShellPreferences._boardPreference, next.toList());
    if (removingDefault) _saveDefaultHomeBoard();
  }

  void _saveDefaultHomeBoard() => _saveBoardPreference(
      ClientShellPreferences._defaultBoardPreference, _defaultHomeBoards);

  void _setDefaultHomeBoard(String key) {
    if (_savedDefaultBoard == key ||
        !_pinnedFeeds.any((id) => widget.boards[id]!.key == key)) return;
    unawaited(AppHaptics.selection(context));
    setState(() => _defaultHomeBoards[_boardOwner] = key);
    _notifyBoardSheet();
    _saveDefaultHomeBoard();
  }

  Future<void> _pickDefaultHomeBoard(BuildContext context) async {
    final owner = _boardOwner;
    final defaultBoard = widget.boards[_defaultPinnedFeed]!.key;
    final key = await showAppActionSheet<String>(
      context,
      title: _strings(context).homeDefaultBoard,
      selectionFeedback: false,
      actions: [
        for (final id in _pinnedFeeds)
          AppSheetAction(
            value: widget.boards[id]!.key,
            label: homeBoardLabel(context, widget.boards[id]!),
            selected: widget.boards[id]!.key == defaultBoard,
            hapticOnSelect: false,
          ),
      ],
    );
    if (mounted && _boardOwner == owner && key != null) {
      _setDefaultHomeBoard(key);
    }
  }

  void _reorderBoards(int from, int to) {
    if (from == to) return;
    final pins = _pinnedFeeds.map((id) => widget.boards[id]!.key).toList();
    if (from < 0 || from >= pins.length || to < 0 || to >= pins.length) return;
    final moved = pins.removeAt(from);
    pins.insert(to, moved);
    final next = {...pins, ..._boardOrder}.toList();
    setState(() => _boardOrder = next);
    _syncHomePage();
    _notifyBoardSheet();
    _saveBoardPreference(ClientShellPreferences._boardOrderPreference, next);
  }

  void _notifyBoardSheet() => _boardSheetRevision.value++;

  void _popBoardSheet() {
    final sheetContext = _boardSheetContext;
    _boardSheetContext = null;
    if (sheetContext != null && sheetContext.mounted) {
      final route = ModalRoute.of(sheetContext);
      if (route != null && route.isCurrent) {
        Navigator.of(sheetContext).pop();
      }
    }
  }

  void _closeBoardPanel({bool deferSheet = false}) {
    _showBoardPanel = false;
    _editingBoards = false;
    if (!deferSheet) {
      _popBoardSheet();
      return;
    }
    final sheetContext = _boardSheetContext;
    if (sheetContext == null) return;
    _boardSheetContext = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !sheetContext.mounted) return;
      final route = ModalRoute.of(sheetContext);
      if (route != null && route.isCurrent) {
        Navigator.of(sheetContext).pop();
      }
    });
  }

  void _toggleBoardPanel() {
    if (_showBoardPanel) {
      setState(_closeBoardPanel);
      return;
    }
    _cancelBottomTap();
    _resetExitBack();
    unawaited(AppHaptics.tap(context));
    setState(() {
      _showBoardPanel = true;
      _editingBoards = false;
    });
    widget.onBoardPanelOpened?.call();
    unawaited(_presentBoardSheet());
  }

  Future<void> _presentBoardSheet() async {
    try {
      await showAppBottomSheet<void>(
        context,
        builder: (sheetContext) {
          _boardSheetContext = sheetContext;
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * .82,
            ),
            child: ValueListenableBuilder<int>(
              valueListenable: _boardSheetRevision,
              builder: (context, _, __) => HomeBoardPanel(
                key: const ValueKey('home-board-panel'),
                boards: widget.boards.values.toList(),
                pinned: [for (final id in _pinnedFeeds) widget.boards[id]!],
                selected: widget.boards[_currentFeed]!.key,
                editing: _editingBoards,
                defaultBoard: widget.boards[_defaultPinnedFeed]!.key,
                onDefaultBoard: _setDefaultHomeBoard,
                onToggleEditing: () {
                  setState(() => _editingBoards = !_editingBoards);
                  _notifyBoardSheet();
                },
                onBoardPressed: (key) =>
                    _editingBoards ? _toggleBoard(key) : _selectHomeBoard(key),
                onReorder: _reorderBoards,
                onFollowGroups:
                    widget.authenticated && widget.onFollowGroups != null
                        ? () {
                            setState(_closeBoardPanel);
                            widget.onFollowGroups!();
                          }
                        : null,
              ),
            ),
          );
        },
      );
    } finally {
      _boardSheetContext = null;
      if (mounted && (_showBoardPanel || _editingBoards)) {
        setState(() {
          _showBoardPanel = false;
          _editingBoards = false;
        });
      }
    }
  }

  void _selectHomeBoard(String key) {
    final id = widget.boards.entries
        .where((entry) => entry.value.key == key)
        .firstOrNull
        ?.key;
    if (id == null) return;
    final changed = id != _currentFeed;
    _cancelBottomTap();
    setState(() {
      _closeBoardPanel();
      if (!_pinnedFeeds.contains(id)) _temporaryFeed = id;
      if (changed) _setCurrentFeed(id);
    });
    if (changed) {
      _rememberLastHomeBoard(key);
      _syncHomePage(animate: true);
      _reportFeed();
      unawaited(AppHaptics.selection(context));
    }
  }

  void _homePageChanged(int index, List<int> ids) {
    if (_destination != _ShellPage.home ||
        _syncingHomePage ||
        index >= ids.length ||
        ids[index] == _currentFeed) {
      return;
    }
    _cancelBottomTap();
    final nextId = ids[index];
    setState(() => _setCurrentFeed(nextId));
    if (widget.boards[nextId]?.key case final key?) {
      _rememberLastHomeBoard(key);
    }
    unawaited(AppHaptics.selection(context));
    _reportFeed();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealHomeTab();
    });
  }

  bool _onFeedScroll(int feed, ScrollNotification notification) {
    if (_destination != _ShellPage.home ||
        feed != _currentFeed ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        ModalRoute.of(context)?.isCurrent == false ||
        !_enabled(_NavigationOption.hideBarsOnScroll)) return false;
    if (notification is ScrollStartNotification ||
        notification is ScrollEndNotification) {
      if (!_wheelInput) _scrollTravel = 0;
      return false;
    }
    if (notification is! ScrollUpdateNotification) return false;
    final metrics = notification.metrics;
    if (metrics.pixels <= metrics.minScrollExtent + 1) {
      _scrollTravel = 0;
      if (_barsHidden) setState(() => _barsHidden = false);
      return false;
    }
    // Inertial reversals and edge bounce are not a request to reveal chrome.
    if ((notification.dragDetails == null && !_wheelInput) ||
        metrics.outOfRange) {
      return false;
    }
    final delta = notification.scrollDelta ?? 0;
    if (delta == 0) return false;
    _scrollTravel = _scrollTravel * delta < 0 ? delta : _scrollTravel + delta;
    final hide = !_barsHidden &&
        _scrollTravel >= 32 &&
        metrics.pixels - metrics.minScrollExtent > kToolbarHeight;
    final show = _barsHidden && _scrollTravel <= -16;
    if (hide || show) {
      _scrollTravel = 0;
      _cancelBottomTap();
      setState(() => _barsHidden = hide);
    }
    return false;
  }

  Widget _homeBody() {
    if (!_navigationRestored || _awaitingDefaultBoard) {
      return const SizedBox.expand();
    }
    final ids = _homeFeedIds;
    return ValueListenableBuilder<bool>(
      valueListenable: TabSwipeSettings.enabled,
      builder: (context, enabled, _) =>
          NotificationListener<ScrollEndNotification>(
        onNotification: (event) {
          if (event.metrics case PageMetrics(:final page?)
              when !_syncingHomePage && event.depth == 0 && enabled) {
            final index = page.round();
            if ((page - index).abs() < .01 &&
                index >= 0 &&
                index < ids.length) {
              _homePageProgress.value = index.toDouble();
              _homePageChanged(index, ids);
            }
          }
          return false;
        },
        child: PageView.builder(
          key: const ValueKey('home-board-pages'),
          controller: _homePages,
          physics: enabled
              ? const SnappyPageScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          itemCount: ids.length,
          findChildIndexCallback: (key) {
            final (owner, id) = (key as ValueKey<(String?, int)>).value;
            if (owner != widget.homeFeedOwner) return null;
            final index = ids.indexOf(id);
            return index < 0 ? null : index;
          },
          itemBuilder: (context, index) {
            final id = ids[index];
            final active =
                _destination == _ShellPage.home && id == _currentFeed;
            return _HomeFeedPage(
              key: ValueKey((widget.homeFeedOwner, id)),
              visited: _visitedFeeds.contains(id),
              child: () => TickerMode(
                enabled: active,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) =>
                      _onFeedScroll(id, notification),
                  child: Listener(
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        _wheelInput = true;
                        // Scrollable resolves the signal after hit-test dispatch.
                        scheduleMicrotask(() => _wheelInput = false);
                      }
                    },
                    child: AppRefreshSlot(
                      controller: _homeRefresh(id),
                      child: widget.feedBuilder(id, _feedScroll(id)),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _homeTabs() => HomeBoardTabs(
        boards: [for (final id in _homeFeedIds) widget.boards[id]!],
        selected: widget.boards[_currentFeed]!.key,
        selectedTabKey: _selectedTabKey,
        onSelected: _selectHomeBoard,
        onDoubleTapSelected:
            _showBoardPanel ? null : () => unawaited(_handleTopTabDoubleTap()),
        page: _homePageProgress,
      );

  void _reportFeed() {
    if (_destination != _ShellPage.home || _navigationRestored) {
      widget.onFeedSelected(
          _destination == _ShellPage.home && !_awaitingDefaultBoard
              ? _currentFeed
              : null);
    }
  }

  void _select(_ShellPage page) {
    _cancelBottomTap();
    _resetExitBack();
    FocusScope.of(context).unfocus();
    setState(() {
      _restoredDestination.value = page.index;
      _visitedPages.add(page);
      _closeBoardPanel();
      if (page == _ShellPage.messages) _openedMessages = true;
      _barsHidden = false;
      _scrollTravel = 0;
    });
    _maybeRetryAccountVerify();
    _reportFeed();
  }

  void _resetExitBack() {
    _exitBackTimer?.cancel();
    _exitBackTimer = null;
    _lastExitBackPressAt = null;
  }

  void _handleRootBack() {
    if (_destination != _ShellPage.home) {
      _select(_ShellPage.home);
      return;
    }
    if (_showBoardPanel) {
      _resetExitBack();
      setState(_closeBoardPanel);
      return;
    }
    const window = Duration(seconds: 2);
    final now = DateTime.now();
    final last = _lastExitBackPressAt;
    _resetExitBack();
    if (last != null && now.difference(last) <= window) {
      unawaited((widget.onExitApp ?? SystemNavigator.pop)());
      return;
    }
    _lastExitBackPressAt = now;
    _exitBackTimer = Timer(window, _resetExitBack);
    unawaited(AppHaptics.selection(context));
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    showAppToast(context, strings.pressBackAgainToExit);
  }

  void _openSearch() {
    if (widget.searchBuilder != null) {
      _onBottomTap(_ShellPage.search);
    } else {
      unawaited(AppHaptics.selection(context));
      widget.onSearch('', _enabled(_NavigationOption.searchHotFeed));
    }
  }

  bool get _embeddedAccount =>
      widget.authenticated && widget.accountPageBuilder != null;

  bool _usesOuterBar(_ShellPage page) => switch (page) {
        _ShellPage.search => widget.searchBuilder == null,
        _ShellPage.account => !_embeddedAccount,
        _ => true,
      };

  Widget _searchBody() => TickerMode(
        enabled: _destination == _ShellPage.search,
        child: !_visitedPages.contains(_ShellPage.search)
            ? const SizedBox.shrink()
            : AppRefreshSlot(
                controller: _searchRefreshController,
                child: Builder(
                  builder: (context) =>
                      widget.searchBuilder?.call(
                        context,
                        _searchTab,
                        _enabled(_NavigationOption.searchHotFeed),
                      ) ??
                      const SizedBox.shrink(),
                ),
              ),
      );

  @override
  void dispose() {
    _homePages.removeListener(_onHomePageScroll);
    _homePageProgress.dispose();
    _messagePageProgress.dispose();
    _boardSheetRevision.dispose();
    _resetExitBack();
    _restoredDestination.dispose();
    _searchTab.dispose();
    _cancelBottomTap();
    _navigationOptions.dispose();
    _longPressToCompose.dispose();
    for (final scroll in _feedScrolls.values) {
      scroll.dispose();
    }
    for (final scroll in _notificationScrolls.values) {
      scroll.dispose();
    }
    _chatsScroll.dispose();
    _accountScroll.dispose();
    _homePages.dispose();
    super.dispose();
  }

  AppLocalizations _strings(BuildContext context) =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

  Future<void> _openSettingsPage(BuildContext context, Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  Future<void> _saveSettings(BuildContext context,
      Future<void> Function() write, String failure) async {
    try {
      await write();
    } catch (_) {
      if (context.mounted)
        showAppToast(context, failure, tone: AppToastTone.error);
    }
  }

  Widget _deviceSwitch(
    String title,
    ValueListenable<bool> setting,
    Future<void> Function(bool) write, {
    IconData? icon,
  }) =>
      ValueListenableBuilder<bool>(
        valueListenable: setting,
        builder: (context, enabled, _) => AppSwitchRow(
          icon: icon,
          title: title,
          value: enabled,
          onChanged: (next) => _saveSettings(
            context,
            () => write(next),
            _strings(context).settingsSaveFailed,
          ),
        ),
      );

  Widget _bottomTabTapSetting() =>
      ValueListenableBuilder<Set<_NavigationOption>>(
        valueListenable: _navigationOptions,
        builder: (context, options, _) {
          final strings = _strings(context);
          final doubleTapTopOnly =
              options.contains(_NavigationOption.bottomDoubleTapTopOnly);
          final title = strings.bottomTabCurrentIconTap;
          final choices = {
            false: strings.bottomTabTapSingleTopDoubleRefresh,
            true: strings.bottomTabTapDoubleTopOnly,
          };
          return AppRow(
            icon: Icons.touch_app_outlined,
            title: title,
            value: choices[doubleTapTopOnly],
            showChevron: true,
            haptic: false,
            onTap: () async {
              final next = await _chooseSetting(
                  context, title, choices, doubleTapTopOnly);
              if (!context.mounted ||
                  next == null ||
                  next == doubleTapTopOnly) {
                return;
              }
              _setNavigationOption(
                  _NavigationOption.bottomDoubleTapTopOnly, next);
            },
          );
        },
      );

  Widget _topTabDoubleTapSetting() =>
      ValueListenableBuilder<TopTabDoubleTapMode>(
        valueListenable: TopTabDoubleTapSettings.mode,
        builder: (context, mode, _) {
          final strings = _strings(context);
          final title = strings.topTabDoubleTapSetting;
          final choices = {
            TopTabDoubleTapMode.scrollAndRefresh:
                strings.topTabDoubleTapScrollAndRefresh,
            TopTabDoubleTapMode.refreshAtTopOnly:
                strings.topTabDoubleTapRefreshAtTop,
            TopTabDoubleTapMode.scrollOnly: strings.topTabDoubleTapScrollOnly,
            TopTabDoubleTapMode.off: strings.topTabDoubleTapOff,
          };
          return AppRow(
            icon: Icons.vertical_align_top_rounded,
            title: title,
            value: choices[mode],
            haptic: false,
            onTap: () async {
              final next = await _chooseSetting(context, title, choices, mode);
              if (!context.mounted || next == null || next == mode) return;
              await _saveSettings(
                context,
                () => TopTabDoubleTapSettings.setMode(next),
                strings.settingsSaveFailed,
              );
            },
          );
        },
      );

  Widget _detailActionBarSetting() =>
      ValueListenableBuilder<DetailActionBarSide>(
        valueListenable: DetailActionBarSettings.side,
        builder: (context, side, _) {
          final strings = _strings(context);
          final title = strings.detailActionBarPosition;
          final choices = {
            DetailActionBarSide.right: strings.detailActionBarBottomRight,
            DetailActionBarSide.left: strings.detailActionBarBottomLeft,
          };
          return AppRow(
            icon: Icons.dock_outlined,
            title: title,
            value: choices[side],
            showChevron: true,
            haptic: false,
            onTap: () async {
              final next = await _chooseSetting(context, title, choices, side);
              if (!context.mounted || next == null || next == side) return;
              await _saveSettings(
                context,
                () => DetailActionBarSettings.setSide(next),
                strings.settingsSaveFailed,
              );
            },
          );
        },
      );

  Widget _hapticsSetting() => ValueListenableBuilder<AppHapticMode>(
        valueListenable: AppHaptics.mode,
        builder: (context, mode, _) {
          final strings = _strings(context);
          final labels = {
            AppHapticMode.tiered: strings.hapticTiered,
            AppHapticMode.all: strings.hapticAll,
            AppHapticMode.minimal: strings.hapticMinimal,
            AppHapticMode.off: strings.hapticOff,
          };
          return AppRow(
            icon: Icons.vibration_rounded,
            title: strings.settingsHaptics,
            value: labels[mode],
            haptic: false,
            onTap: () async {
              final next = await showAppActionSheet<AppHapticMode>(
                context,
                title: strings.settingsHaptics,
                actions: [
                  for (final entry in labels.entries)
                    AppSheetAction(
                      value: entry.key,
                      label: entry.value,
                      selected: entry.key == mode,
                    ),
                ],
              );
              if (context.mounted && next != null && next != mode) {
                await _saveSettings(context, () => AppHaptics.setMode(next),
                    strings.settingsSaveFailed);
              }
            },
          );
        },
      );

  Widget _textSizeSettings(ReadingTextSettings settings) =>
      ValueListenableBuilder<ReadingTextSize>(
        valueListenable: settings,
        builder: (context, size, _) {
          final strings = _strings(context);

          final followsSystem = size == ReadingTextSize.system;
          void select(ReadingTextSize next) {
            unawaited(_saveSettings(context, () => settings.select(next),
                strings.readingTextSaveFailed));
          }

          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppRow(title: strings.settingsBodyTextSize),
                AppSwitchRow(
                    title: strings.settingsFollowSystemTextSize,
                    value: followsSystem,
                    onChanged: (enabled) => select(enabled
                        ? ReadingTextSize.system
                        : ReadingTextSize.standard)),
                Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    // Keep all four segments tappable while system scaling is active.
                    child: Opacity(
                        opacity: followsSystem ? 0.75 : 1,
                        child: AppSegmentedControl<ReadingTextSize>(
                          labelBuilder: (_, label) =>
                              FittedBox(fit: BoxFit.scaleDown, child: label),
                          value: size,
                          segmentHorizontalPadding: 4,
                          segments: {
                            ReadingTextSize.small: strings.readingTextSmall,
                            ReadingTextSize.standard:
                                strings.readingTextStandard,
                            ReadingTextSize.large: strings.readingTextLarge,
                            ReadingTextSize.extraLarge:
                                strings.segmentExtraLarge,
                          },
                          onChanged: select,
                        ))),
                Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                    child: EmojiText(strings.readingTextSample,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15))),
              ]);
        },
      );

  Widget _timelineImageOptions(TimelineImageSettings settings) =>
      ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final strings = _strings(context);
          final choices = {
            TimelineImageLoading.always: strings.settingsImagesAlways,
            TimelineImageLoading.wifiOnly: strings.settingsImagesWifi,
            TimelineImageLoading.off: strings.settingsOff,
          };
          return AppRow(
            icon: Icons.image_outlined,
            title: strings.settingsImageLoading,
            value: choices[settings.loading],
            onTap: () async {
              final next = await _chooseSetting(
                context,
                strings.settingsImageLoading,
                choices,
                settings.loading,
              );
              if (context.mounted && next != null) {
                await _saveSettings(context, () => settings.setLoading(next),
                    strings.timelineImagePreferenceFailed);
              }
            },
          );
        },
      );

  Widget _timelineImageLayout(TimelineImageSettings settings) =>
      ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final strings = _strings(context);
          return AppSwitchRow(
            icon: Icons.crop_square_rounded,
            title: strings.settingsSquareSingleImage,
            value: settings.squareSingleImage,
            onChanged: (value) => _saveSettings(
                context,
                () => settings.setSquareSingleImage(value),
                strings.timelineImageLayoutSaveFailed),
          );
        },
      );

  Widget _languageSetting(BuildContext context) {
    final strings = _strings(context);
    return ListenableBuilder(
      listenable: AppLanguage.instance,
      builder: (context, _) {
        final choices = {
          'system': ui(context, Copy.systemDefault),
          'zh': ui(context, Copy.languageChinese),
          'en': ui(context, Copy.languageEnglish),
        };
        final current = AppLanguage.instance.selection;
        return AppRow(
          icon: Icons.language,
          title: strings.settingsInterfaceLanguage,
          value: choices[current],
          onTap: () async {
            final value = await _chooseSetting(
                context, strings.settingsInterfaceLanguage, choices, current);
            if (context.mounted && value != null && value != current) {
              await _saveSettings(
                  context,
                  () => AppLanguage.instance.select(value),
                  ui(context, Copy.couldNotSaveLanguagePreferencePleaseTry));
            }
          },
        );
      },
    );
  }

  Widget _unreadIcon(IconData icon, bool show) =>
      Badge(isLabelVisible: show, child: Icon(icon));

  BackupBoards _backupBoards(String owner) {
    final pins = _storedPins?.toList() ?? _defaultBoards.toList();
    final selection = _defaultHomeBoards[owner];
    return (
      pins: pins,
      order: List.of(_boardOrder),
      defaultBoard: pins.contains(selection) ? selection : null,
    );
  }

  Future<void> _restoreBackupBoards(BackupBoards boards, String owner) async {
    final provided = mounted ? widget.preferences : null;
    final operation = _pendingPreferenceWrite.then((_) async {
      final defaults = {..._defaultHomeBoards};
      final selection = boards.defaultBoard;
      if (selection == null) {
        defaults.remove(owner);
      } else {
        defaults[owner] = selection;
      }
      final values = {
        ClientShellPreferences._boardPreference: jsonEncode(boards.pins),
        ClientShellPreferences._boardOrderPreference: jsonEncode(boards.order),
        ClientShellPreferences._defaultBoardPreference: jsonEncode(defaults),
      };
      for (final setting in values.entries) {
        await AppPreferencesStore.instance.write(
          setting.key,
          setting.value,
          legacy: ClientShellPreferences._storage,
        );
      }
      provided?._values.addAll(values);
      _preferences?._values.addAll(values);
      if (!mounted) return;
      setState(() {
        _storedPins = boards.pins.isEmpty ? null : boards.pins.toSet();
        _boardOrder = List.of(boards.order);
        _defaultHomeBoards = defaults;
        _visitedFeeds.clear();
        _resetHomeLanding();
      });
      _syncHomePage();
      _reportFeed();
    });
    _pendingPreferenceWrite = operation.catchError((Object _) {});
    await operation;
  }

  Future<void> _openBackup(
    BuildContext settingsContext,
    KeywordFilters filters,
    ReadingTextSettings readingText,
    TimelineImageSettings images,
    ValueNotifier<int> limit,
    Future<void> Function(int) writeLimit,
  ) async {
    final owner = _boardOwner;
    final generation = widget.backupSessionGeneration?.call();
    final service = BackupSettings(
      subscriptions: widget.backupSubscriptions,
      filters: filters,
      readingText: readingText,
      images: images,
      readBoards: () => _backupBoards(owner),
      writeBoards: (boards) => _restoreBackupBoards(boards, owner),
      readPageLimit: () => limit.value,
      writePageLimit: writeLimit,
      isCurrent: () =>
          mounted &&
          owner == _boardOwner &&
          generation == widget.backupSessionGeneration?.call(),
    );
    await _openSettingsPage(
        settingsContext, BackupRestorePage(settings: service));
  }

  Future<void> _settings() async {
    _cancelBottomTap();
    var mode = widget.themeMode;
    var pureBlack = widget.pureBlackDark;
    var savingTheme = false;
    final version = _appVersion();
    if (widget.readingStore case final store?) {
      unawaited(store.refreshStorage().catchError((Object _) {}));
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _TextControllerOwner(
        builder: (_, searchController) =>
            StatefulBuilder(builder: (context, update) {
          final strings = _strings(context);
          final readingText = ReadingTextScope.of(context);
          final imageSettings = TimelineImageScope.of(context);
          final filters = KeywordFilterScope.of(context);
          final identity = IdentityDisplayScope.of(context);

          Future<void> saveAppearance(Future<void> Function() write,
              {required ThemeMode nextMode, required bool nextBlack}) async {
            final previous = (mode, pureBlack);
            update(() {
              mode = nextMode;
              pureBlack = nextBlack;
              savingTheme = true;
            });
            try {
              await write();
            } catch (_) {
              if (context.mounted) {
                update(() => (mode, pureBlack) = previous);
                showAppToast(context,
                    ui(context, Copy.couldNotSaveThemePreferencePleaseTry),
                    tone: AppToastTone.error);
              }
            } finally {
              if (context.mounted) update(() => savingTheme = false);
            }
          }

          final searching = searchController.text.trim().isNotEmpty;
          final accountName = widget.accountName?.trim() ?? '';
          final feedRows = <(String, Widget)>[
            (
              '${strings.settingsAutoRefreshOnColdStart} 冷启动 启动 打开 自动 刷新 不自动刷新 手动 cold start auto refresh',
              _deviceSwitch(
                strings.settingsAutoRefreshOnColdStart,
                FeedRefreshSettings.autoRefreshOnColdStart,
                FeedRefreshSettings.setAutoRefreshOnColdStart,
                icon: Icons.refresh_rounded,
              )
            ),
            (
              '${strings.settingsGroupReposts} repost group 转发 合并 分组',
              _deviceSwitch(
                strings.settingsGroupReposts,
                RepostGroupingSettings.enabled,
                RepostGroupingSettings.setEnabled,
                icon: Icons.repeat_rounded,
              )
            ),
            (
              '${strings.settingsShowFeedActions} 转评赞 转发 评论 点赞 actions buttons',
              _deviceSwitch(
                strings.settingsShowFeedActions,
                FeedActionsSettings.enabled,
                FeedActionsSettings.setEnabled,
                icon: Icons.favorite_border_rounded,
              )
            ),
            (
              '${strings.settingsShowIpLocation} ip location 属地 归属地',
              _deviceSwitch(
                strings.settingsShowIpLocation,
                IpLocationSettings.enabled,
                IpLocationSettings.setEnabled,
                icon: Icons.location_on_outlined,
              )
            ),
            (
              '${strings.showMembershipBadges} member badge vip 会员 徽章',
              ListenableBuilder(
                listenable: identity,
                builder: (context, _) => AppSwitchRow(
                  icon: Icons.workspace_premium_outlined,
                  title: strings.showMembershipBadges,
                  value: identity.showMembership,
                  onChanged: (show) => _saveSettings(
                      context,
                      () => identity.setShowMembership(show),
                      strings.settingsSaveFailed),
                ),
              )
            ),
            if (imageSettings != null)
              (
                '${strings.settingsSquareSingleImage} square single image 图片 单图 方形',
                _timelineImageLayout(imageSettings)
              ),
            (
              '${strings.settingsShowTrending} trending hot search 热搜 热门 趋势',
              _navigationSwitch(_NavigationOption.searchHotFeed,
                  title: strings.settingsShowTrending)
            ),
            (
              '${strings.settingsReadingPosition} reading position history 阅读 位置 记录 ${strings.settingsHomeReadingPosition} ${strings.settingsProfileRecording} ${strings.settingsProfilePrompt}',
              AppRow(
                icon: Icons.history,
                title: strings.settingsReadingPosition,
                onTap: () => showAppBottomSheet<void>(
                  context,
                  title: strings.settingsReadingPosition,
                  builder: (_) => SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      for (final (option, label) in [
                        (
                          ReadingPositionOption.home,
                          strings.settingsHomeReadingPosition
                        ),
                        (
                          ReadingPositionOption.profileRecording,
                          strings.settingsProfileRecording
                        ),
                        (
                          ReadingPositionOption.profilePrompt,
                          strings.settingsProfilePrompt
                        ),
                      ])
                        _deviceSwitch(
                            label,
                            ReadingPositionSettings.enabled(option),
                            (value) => ReadingPositionSettings.setEnabled(
                                option, value)),
                    ]),
                  ),
                ),
              )
            ),
          ];
          final videoRows = <(String, Widget)>[
            (
              '${strings.settingsAutoPlayVideo} video autoplay auto play start 点进 打开 视频 自动 播放 不自动播放 手动',
              _deviceSwitch(
                strings.settingsAutoPlayVideo,
                VideoPlaybackSettings.autoPlayVideo,
                VideoPlaybackSettings.setAutoPlayVideo,
                icon: Icons.play_arrow_rounded,
              )
            ),
            (
              '${strings.settingsMuteVideo} video mute silent 视频 静音 播放',
              _deviceSwitch(
                strings.settingsMuteVideo,
                VideoPlaybackSettings.muteVideo,
                VideoPlaybackSettings.setMuteVideo,
                icon: Icons.volume_off_outlined,
              )
            ),
            (
              '${strings.settingsLoopVideo} video loop repeat 视频 循环 重复 播放',
              _deviceSwitch(
                strings.settingsLoopVideo,
                VideoPlaybackSettings.loopVideo,
                VideoPlaybackSettings.setLoopVideo,
                icon: Icons.loop_rounded,
              )
            ),
            (
              '${strings.settingsMuteLivePhoto} live photo mute silent 实况 照片 动态图 静音',
              _deviceSwitch(
                strings.settingsMuteLivePhoto,
                VideoPlaybackSettings.muteLivePhoto,
                VideoPlaybackSettings.setMuteLivePhoto,
                icon: Icons.motion_photos_off_outlined,
              )
            ),
            (
              '${strings.settingsVideoGestures} video gesture brightness volume seek 视频 手势 亮度 音量 快进 倍速',
              _deviceSwitch(
                strings.settingsVideoGestures,
                VideoPlaybackSettings.gesturesEnabled,
                VideoPlaybackSettings.setGesturesEnabled,
                icon: Icons.gesture_rounded,
              )
            ),
          ];
          final navigationRows = <(String, Widget)>[
            (
              '${strings.tabHorizontalSwipe} home messages profile me search detail tab horizontal swipe 首页 消息 个人主页 我的 搜索 详情 标签 横滑 滑动切换',
              _deviceSwitch(
                strings.tabHorizontalSwipe,
                TabSwipeSettings.enabled,
                TabSwipeSettings.setEnabled,
                icon: Icons.swipe_rounded,
              )
            ),
            (
              '${strings.bottomTabCurrentIconTap} ${strings.bottomTabTapSingleTopDoubleRefresh} ${strings.bottomTabTapDoubleTopOnly} bottom tab tap double top refresh 底栏 图标 单击 双击 返回 顶部 刷新',
              _bottomTabTapSetting()
            ),
            (
              '${strings.topTabDoubleTapSetting} top bar tab double tap scroll refresh 顶栏 顶部 导航栏 标签 tab 双击 返回 顶部 回顶 刷新',
              _topTabDoubleTapSetting()
            ),
            (
              '${strings.detailActionBarPosition} detail action bar side 详情 操作栏 左右 位置',
              _detailActionBarSetting()
            ),
            (
              '${strings.longPressToCompose} long press compose 长按 发帖 发布 长按才打开新微博',
              _deviceSwitch(
                strings.longPressToCompose,
                _longPressToCompose,
                _setLongPressToCompose,
                icon: Icons.edit_outlined,
              )
            ),
            (
              '${strings.longPressToRepostAndComment} long press repost comment like feed 长按 转发 评论 点赞 转评赞 信息流 误触',
              _deviceSwitch(
                strings.longPressToRepostAndComment,
                FeedActionsSettings.longPressActions,
                FeedActionsSettings.setLongPressActions,
                icon: Icons.comment_outlined,
              )
            ),
          ];

          Widget preferencesRow(
                  String title, IconData icon, List<(String, Widget)> rows,
                  {String? value}) =>
              AppRow(
                  icon: icon,
                  title: title,
                  value: value,
                  onTap: () => showAppBottomSheet<void>(context,
                      title: title,
                      builder: (_) => SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: AppSection(
                                children: [for (final (_, row) in rows) row]),
                          )));

          final feedFlags = [
            FeedRefreshSettings.autoRefreshOnColdStart,
            RepostGroupingSettings.enabled,
            FeedActionsSettings.enabled,
            IpLocationSettings.enabled,
          ];
          final videoFlags = [
            VideoPlaybackSettings.autoPlayVideo,
            VideoPlaybackSettings.muteVideo,
            VideoPlaybackSettings.loopVideo,
            VideoPlaybackSettings.muteLivePhoto,
            VideoPlaybackSettings.gesturesEnabled,
          ];
          return Scaffold(
            appBar: AppBar(title: const UiText(Copy.settings)),
            body: ListView(
              padding: appPagePadding(context),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                _settingsSearchField(
                    context, searchController, strings, (_) => update(() {})),
                ..._settingsSections(strings, searchController.text, [
                  (
                    strings.settingsGroupAccount,
                    [
                      if (!widget.authenticated)
                        (
                          '${ui(context, Copy.logInToWeibo)} login sign in 登录 微博',
                          AppRow(
                              icon: Icons.login_rounded,
                              title: ui(context, Copy.logInToWeibo),
                              onTap: widget.onLogin)
                        ),
                      if (widget.authenticated ||
                          widget.onSwitchAccount != null)
                        (
                          '${strings.switchAccount} switch account 切换账号 账号',
                          _switchAccountRow(strings,
                              value:
                                  widget.authenticated && accountName.isNotEmpty
                                      ? accountName
                                      : null)
                        ),
                      if (widget.authenticated) ...[
                        (
                          '${strings.settingsEditProfile} profile edit 资料 编辑',
                          AppRow(
                              icon: Icons.manage_accounts_outlined,
                              title: strings.settingsEditProfile,
                              onTap: widget.onEditProfile)
                        ),
                        (
                          '${ui(context, Copy.accountAndLogin)} account login 账号 登录',
                          AppRow(
                              icon: Icons.verified_user_outlined,
                              title: ui(context, Copy.accountAndLogin),
                              onTap: _showAccount)
                        ),
                      ],
                    ]
                  ),
                  (
                    strings.settingsAppearanceDisplay,
                    [
                      (
                        '${strings.settingsAppearanceMode} theme mode light dark system 主题 模式 浅色 深色 跟随系统 ${ui(context, Copy.systemDefault)} ${ui(context, Copy.light)} ${ui(context, Copy.dark)}',
                        Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AppRow(title: strings.settingsAppearanceMode),
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 8, 14, 10),
                                child: AppSegmentedControl<ThemeMode>(
                                  labelBuilder: (_, label) => FittedBox(
                                      fit: BoxFit.scaleDown, child: label),
                                  value: mode,
                                  segments: {
                                    ThemeMode.system: strings.segmentSystem,
                                    ThemeMode.light: ui(context, Copy.light),
                                    ThemeMode.dark: ui(context, Copy.dark),
                                  },
                                  onChanged: widget.onThemeChanged == null ||
                                          savingTheme
                                      ? null
                                      : (value) => saveAppearance(
                                          () => widget.onThemeChanged!(value),
                                          nextMode: value,
                                          nextBlack: pureBlack),
                                ),
                              )
                            ]),
                      ),
                      (
                        '${strings.pureBlackAppearance} amoled black dark 纯黑 深色',
                        AppSwitchRow(
                          icon: Icons.contrast_rounded,
                          title: strings.pureBlackAppearance,
                          value: pureBlack,
                          onChanged: widget.onPureBlackChanged == null ||
                                  savingTheme
                              ? null
                              : (enabled) => saveAppearance(
                                  () => widget.onPureBlackChanged!(enabled),
                                  nextMode: enabled && mode == ThemeMode.light
                                      ? ThemeMode.dark
                                      : mode,
                                  nextBlack: enabled),
                        )
                      ),
                      (
                        '${strings.homeTopBarGlass} glass blur top bar 毛玻璃 顶栏 玻璃',
                        _deviceSwitch(
                          strings.homeTopBarGlass,
                          HomeTopBarGlassSettings.enabled,
                          HomeTopBarGlassSettings.setEnabled,
                          icon: Icons.blur_on_rounded,
                        )
                      ),
                      if (readingText != null)
                        (
                          '${strings.settingsBodyTextSize} font text size 字号 字体 正文 ${strings.settingsFollowSystemTextSize} ${strings.readingTextSmall} ${strings.readingTextStandard} ${strings.readingTextLarge} ${strings.readingTextExtraLarge} XL system 跟随系统',
                          _textSizeSettings(readingText)
                        ),
                      (
                        '${strings.settingsInterfaceLanguage} language 语言 界面语言',
                        _languageSetting(context)
                      ),
                    ]
                  ),
                  (
                    strings.settingsGroupFeedMediaControls,
                    [
                      (
                        '${strings.homeDefaultBoard} default home board 默认 首页 板块 分组',
                        AppRow(
                          icon: Icons.star_outline_rounded,
                          title: strings.homeDefaultBoard,
                          value: homeBoardLabel(
                              context, widget.boards[_defaultPinnedFeed]!),
                          haptic: false,
                          onTap: () async {
                            await _pickDefaultHomeBoard(context);
                            if (context.mounted) update(() {});
                          },
                        )
                      ),
                      (
                        '${strings.settingsFeedRefreshOrder} ${strings.feedRefreshOrderNewestFirst} ${strings.feedRefreshOrderOldestFirst} refresh order timeline 刷新 顺序 逆序 倒序 从新到旧 从旧到新 时间线加载顺序',
                        ValueListenableBuilder<FeedRefreshOrder>(
                          valueListenable: FeedRefreshSettings.refreshOrder,
                          builder: (context, order, _) => AppRow(
                            icon: Icons.swap_vert_rounded,
                            title: strings.settingsFeedRefreshOrder,
                            value: order == FeedRefreshOrder.oldestFirst
                                ? strings.feedRefreshOrderOldestFirst
                                : strings.feedRefreshOrderNewestFirst,
                            haptic: false,
                            onTap: () async {
                              final picked =
                                  await showAppActionSheet<FeedRefreshOrder>(
                                context,
                                title: strings.settingsFeedRefreshOrder,
                                subtitle: strings.settingsFeedRefreshOrderHint,
                                selectionFeedback: true,
                                actions: [
                                  AppSheetAction(
                                    value: FeedRefreshOrder.newestFirst,
                                    label: strings.feedRefreshOrderNewestFirst,
                                    selected:
                                        order == FeedRefreshOrder.newestFirst,
                                  ),
                                  AppSheetAction(
                                    value: FeedRefreshOrder.oldestFirst,
                                    label: strings.feedRefreshOrderOldestFirst,
                                    selected:
                                        order == FeedRefreshOrder.oldestFirst,
                                  ),
                                ],
                              );
                              if (context.mounted &&
                                  picked != null &&
                                  picked != order) {
                                await _saveSettings(
                                    context,
                                    () => FeedRefreshSettings.setRefreshOrder(
                                        picked),
                                    strings.settingsSaveFailed);
                              }
                            },
                          ),
                        )
                      ),
                      if (widget.timelinePageLimit case final limit?)
                        (
                          '${strings.settingsRefreshPages} refresh pages timeline 刷新 页数',
                          ValueListenableBuilder(
                            valueListenable: limit,
                            builder: (context, pages, _) => AppRow(
                              icon: Icons.layers_outlined,
                              title: strings.settingsRefreshPages,
                              value: '$pages',
                              onTap: () async {
                                final value = await _chooseSetting(
                                    context,
                                    strings.settingsRefreshPages,
                                    const {1: '1', 3: '3', 5: '5'},
                                    pages);
                                if (context.mounted && value != null)
                                  limit.value = value;
                              },
                            ),
                          )
                        ),
                      (
                        '${strings.settingsFeedCardPreferences} feed cards reading 信息流 卡片 阅读',
                        ListenableBuilder(
                            listenable: Listenable.merge([
                              ...feedFlags,
                              identity,
                              imageSettings,
                              _navigationOptions
                            ]),
                            builder: (_, __) {
                              final flags = [
                                for (final flag in feedFlags) flag.value,
                                identity.showMembership,
                                if (imageSettings != null)
                                  imageSettings.squareSingleImage,
                                _navigationOptions.value
                                    .contains(_NavigationOption.searchHotFeed),
                              ];
                              return preferencesRow(
                                  strings.settingsFeedCardPreferences,
                                  Icons.view_agenda_outlined,
                                  feedRows,
                                  value: strings.settingsEnabledCountValue(
                                      flags.where((v) => v).length,
                                      flags.length));
                            })
                      ),
                      if (searching) ...feedRows,
                      if (imageSettings != null)
                        (
                          '${strings.settingsImageLoading} image loading wifi data 图片 加载 流量 图片自动加载',
                          _timelineImageOptions(imageSettings)
                        ),
                      (
                        '${strings.settingsVideoPlaybackPreferences} video playback live photo 视频 播放 实况',
                        ListenableBuilder(
                            listenable: Listenable.merge(videoFlags),
                            builder: (_, __) => preferencesRow(
                                strings.settingsVideoPlaybackPreferences,
                                Icons.play_circle_outline_rounded,
                                videoRows,
                                value: strings.settingsEnabledCountValue(
                                    videoFlags
                                        .where((flag) => flag.value)
                                        .length,
                                    videoFlags.length)))
                      ),
                      if (searching) ...videoRows,
                      (
                        '${strings.settingsVideoBackgroundExit} video background exit pip floating audio playback 视频 直播 退出 后台 悬浮窗 画中画 仅音频 播放 熄屏 锁屏',
                        ValueListenableBuilder<VideoExitBehavior>(
                          valueListenable:
                              VideoPlaybackSettings.backgroundExitBehavior,
                          builder: (context, mode, _) => AppRow(
                            icon: mode == VideoExitBehavior.audioOnly
                                ? Icons.headphones_rounded
                                : Icons.picture_in_picture_rounded,
                            title: strings.settingsVideoBackgroundExit,
                            value: videoExitBehaviorLabel(strings, mode),
                            haptic: false,
                            onTap: () async {
                              final picked = await pickVideoExitBehavior(
                                context,
                                title: strings.settingsVideoBackgroundExit,
                                current: mode,
                              );
                              if (picked == null) return;
                              await VideoPlaybackSettings
                                  .setBackgroundExitBehavior(picked);
                              await MediaSystemControl
                                  .setBackgroundPlaybackEnabled(
                                picked == VideoExitBehavior.audioOnly,
                              );
                              if (context.mounted) update(() {});
                            },
                          ),
                        )
                      ),
                      (
                        '${strings.settingsVideoPageExit} video page back exit floating mini audio 视频 直播 退出 前一页 返回 悬浮窗 小窗 仅音频',
                        ValueListenableBuilder<VideoExitBehavior>(
                          valueListenable:
                              VideoPlaybackSettings.pageExitBehavior,
                          builder: (context, mode, _) => AppRow(
                            icon: mode == VideoExitBehavior.audioOnly
                                ? Icons.headphones_rounded
                                : Icons.picture_in_picture_alt_rounded,
                            title: strings.settingsVideoPageExit,
                            value: videoExitBehaviorLabel(strings, mode),
                            haptic: false,
                            onTap: () async {
                              final picked = await pickVideoExitBehavior(
                                context,
                                title: strings.settingsVideoPageExit,
                                current: mode,
                              );
                              if (picked == null) return;
                              await VideoPlaybackSettings.setPageExitBehavior(
                                  picked);
                              if (context.mounted) update(() {});
                            },
                          ),
                        )
                      ),
                      (
                        '${strings.settingsNavigationGesturePreferences} navigation gestures 导航 手势',
                        preferencesRow(
                            strings.settingsNavigationGesturePreferences,
                            Icons.touch_app_outlined,
                            navigationRows)
                      ),
                      if (searching) ...navigationRows,
                      (
                        '${strings.settingsHaptics} haptics vibration feedback 震动 触感 触觉 反馈 四级分级规范 4-tier',
                        _hapticsSetting()
                      ),
                    ]
                  ),
                  (
                    strings.settingsGroupNotificationsPrivacy,
                    [
                      (
                        '${strings.settingsBackgroundNotifications} background notification push 通知 后台 推送 免打扰 quiet hours 自启动 autostart 省电 battery 私信 评论 赞 新粉丝',
                        ListenableBuilder(
                          listenable: widget.backgroundNotifications ??
                              const AlwaysStoppedAnimation(false),
                          builder: (context, _) => AppRow(
                            icon: Icons.notifications_outlined,
                            title: strings.settingsBackgroundNotifications,
                            value: widget.backgroundNotifications?.preferences
                                        ?.enabled ==
                                    true
                                ? strings.settingsEnabled
                                : strings.settingsDisabled,
                            onTap: widget.onNotificationSettings,
                          ),
                        )
                      ),
                      (
                        '${strings.settingsBlocking} filter block keyword mute 屏蔽 过滤 关键词 黑名单 blacklist 官方屏蔽 隐藏 内容类型',
                        AppRow(
                          icon: Icons.filter_alt_outlined,
                          title: strings.settingsBlocking,
                          onTap: filters == null
                              ? null
                              : () => _openSettingsPage(
                                  context,
                                  KeywordFiltersPage(
                                      filters: filters,
                                      officialBlocking: widget.authenticated
                                          ? widget.officialBlocking
                                          : null)),
                        )
                      ),
                      if (widget.authenticated)
                        (
                          '${strings.settingsPrivacyWatermark} privacy watermark official 隐私 水印 官方 隐私与水印摘要 水印位置',
                          AppRow(
                              icon: Icons.shield_outlined,
                              title: strings.settingsPrivacyWatermark,
                              onTap: widget.onOfficialSettings)
                        ),
                      (
                        '${strings.settingsStripPhotoExif} exif 隐私 图片 元数据 定位 拍摄 抹去 清除 privacy photo metadata gps 发布图片时清除 EXIF 信息',
                        _deviceSwitch(
                          strings.settingsStripPhotoExif,
                          PhotoExifSettings.enabled,
                          PhotoExifSettings.setEnabled,
                          icon: Icons.no_photography_outlined,
                        )
                      ),
                      (
                        '${strings.settingsBackgroundBlur} 后台 模糊 多任务 隐私 blur privacy switcher recents',
                        _deviceSwitch(
                          strings.settingsBackgroundBlur,
                          BackgroundBlurSettings.enabled,
                          BackgroundBlurSettings.setEnabled,
                          icon: Icons.blur_circular_rounded,
                        )
                      ),
                    ]
                  ),
                  (
                    strings.settingsGroupDataSupportAbout,
                    [
                      if (widget.readingStore case final store?)
                        (
                          '${strings.settingsStorageCache} storage cache clear 存储 缓存 清理 空间 离线保存 offline 搜索历史 search history',
                          ValueListenableBuilder(
                            valueListenable: store.usage,
                            builder: (context, usage, _) => AppRow(
                              icon: Icons.storage_outlined,
                              title: strings.settingsStorageCache,
                              value:
                                  '${(usage.usedBytes / ReadingStore.bytesPerMb).toStringAsFixed(1)} / ${usage.limitMb} MB',
                              onTap: () => _openSettingsPage(
                                  context,
                                  StoragePage(
                                    store: store,
                                    onLibrary: widget.onOfflineLibrary,
                                    onClearSearchHistory:
                                        widget.onClearSearchHistory,
                                  )),
                            ),
                          )
                        ),
                      if (filters != null &&
                          readingText != null &&
                          imageSettings != null &&
                          widget.timelinePageLimit != null &&
                          widget.onRestoreTimelinePageLimit != null)
                        (
                          '${strings.backupSettings} backup restore export import 备份 恢复 导出 导入 iCloud json',
                          AppRow(
                            icon: Icons.backup_outlined,
                            title: strings.backupSettings,
                            onTap: () async {
                              await _openBackup(
                                  context,
                                  filters,
                                  readingText,
                                  imageSettings,
                                  widget.timelinePageLimit!,
                                  widget.onRestoreTimelinePageLimit!);
                              if (context.mounted) {
                                update(() {
                                  mode = widget.themeMode;
                                  pureBlack = widget.pureBlackDark;
                                });
                              }
                            },
                          )
                        ),
                      if (widget.onOpenSetupWizard case final openWizard?)
                        (
                          '${strings.settingsSetupWizard} ${strings.settingsSetupWizardSubtitle} setup wizard onboarding welcome permission notification autostart 设置向导 启动引导 欢迎 权限 通知 自启动 ${strings.settingsPermissionsAndGuide}',
                          AppRow(
                            icon: Icons.auto_awesome_outlined,
                            title: strings.settingsPermissionsAndGuide,
                            subtitle: strings.settingsSetupWizardSubtitle,
                            onTap: openWizard,
                          )
                        ),
                      (
                        '${strings.settingsRuntimeDiagnostics} diagnostics log debug 诊断 日志 运行 运行诊断与日志 问题反馈',
                        AppRow(
                          icon: Icons.bug_report_outlined,
                          title: strings.settingsRuntimeDiagnostics,
                          onTap: () => _openSettingsPage(context,
                              DiagnosticReportPage(log: DiagnosticLog.app)),
                        )
                      ),
                      if (widget.appUpdater case final updater?
                          when updater.isSupported)
                        (
                          '${strings.appUpdateCheck} update github apk 版本 更新',
                          FutureBuilder<String?>(
                            future: version,
                            builder: (context, snapshot) => ListenableBuilder(
                              listenable: updater,
                              builder: (context, _) {
                                final current = snapshot.data;
                                final versionLabel =
                                    current != null && current.isNotEmpty
                                        ? 'v$current'
                                        : null;
                                return AppRow(
                                  key: const ValueKey('settings-check-updates'),
                                  icon: Icons.system_update_rounded,
                                  title: strings.appUpdateCheck,
                                  value: updater.hasUpdate
                                      ? strings.appUpdateAvailable(
                                          updater.release!.version)
                                      : versionLabel,
                                  onTap: () =>
                                      showAppUpdateSheet(context, updater),
                                );
                              },
                            ),
                          )
                        ),
                      (
                        '${strings.settingsAboutLicenses} about licenses version 关于 许可 版本 开源',
                        FutureBuilder<String?>(
                          future: version,
                          builder: (context, snapshot) {
                            final current = snapshot.data;
                            final versionLabel =
                                current != null && current.isNotEmpty
                                    ? 'v$current'
                                    : null;
                            return AppRow(
                              icon: Icons.info_outline,
                              title: strings.settingsAboutLicenses,
                              value: versionLabel,
                              onTap: () => showLicensePage(
                                context: context,
                                applicationName: 'FlutterWeibo',
                                applicationVersion: versionLabel,
                              ),
                            );
                          },
                        )
                      ),
                    ]
                  ),
                  if (widget.authenticated)
                    (
                      null,
                      [
                        (
                          '${strings.settingsLogoutCurrent} logout sign out 退出 登出',
                          AppRow(
                              icon: Icons.logout,
                              title: strings.settingsLogoutCurrent,
                              destructive: true,
                              onTap: () => _confirmLogout(context))
                        ),
                      ]
                    ),
                ]),
              ],
            ),
          );
        }),
      ),
    ));
  }

  Widget _settingsSearchField(
      BuildContext context,
      TextEditingController controller,
      AppLocalizations strings,
      ValueChanged<String> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AppSearchField(
          controller: controller,
          onChanged: onChanged,
          hintText: strings.settingsSearchHint,
          capsule: true,
          prefixIcon: const Icon(Icons.search, size: 20),
          clearIcon: Icons.close,
          clearTooltip: MaterialLocalizations.of(context).clearButtonTooltip),
    );
  }

  List<Widget> _settingsSections(AppLocalizations strings, String query,
      List<(String?, List<(String, Widget)>)> sections) {
    final needle = query.trim().toLowerCase();
    final tokens = needle.split(RegExp(r'\s+'));
    bool matchesSettingsSearch(String keys) {
      if (needle.isEmpty) return true;
      final haystack = keys.toLowerCase();
      return tokens.every(haystack.contains);
    }

    final result = <Widget>[];
    for (final (title, items) in sections) {
      final visible = [
        for (final (keys, row) in items)
          if (matchesSettingsSearch('${title ?? ''} $keys')) row,
      ];
      if (visible.isEmpty) continue;
      if (result.isNotEmpty) result.add(const SizedBox(height: 18));
      result.add(AppSection(title: title, children: visible));
    }
    if (result.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child: Center(child: Text(strings.settingsSearchEmpty)),
        ),
      ];
    }
    return result;
  }

  Future<String?> _appVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) return _formatShortVersion(info.version);
    } catch (_) {
      // The app can be used without platform package metadata.
    }
    return null;
  }

  static String _formatShortVersion(String raw) {
    final trimmed = raw.trim();
    final parts = trimmed.split('.');
    if (parts.length == 3 && parts[2] == '0') {
      return '${parts[0]}.${parts[1]}';
    }
    return trimmed;
  }

  Future<T?> _chooseSetting<T>(BuildContext context, String title,
          Map<T, String> choices, T current) =>
      showAppActionSheet(context,
          title: title,
          selectionFeedback: true,
          actions: [
            for (final entry in choices.entries)
              AppSheetAction(
                  value: entry.key,
                  label: entry.value,
                  selected: entry.key == current),
          ]);

  MessageKind? get _selectedMessageTab =>
      _showChats && widget.chatsBuilder != null ? null : _notificationKind;

  bool _applyNavigationRequest({required bool fromDidUpdateWidget}) {
    final request = widget.navigationRequest;
    if (request == null || request.id == _handledNavigationRequestId) {
      return false;
    }
    _handledNavigationRequestId = request.id;
    _cancelBottomTap();
    _resetExitBack();
    _closeBoardPanel(deferSheet: fromDidUpdateWidget);
    _barsHidden = false;
    _scrollTravel = 0;
    switch (request.destination) {
      case ShellNavigationDestination.messages:
        _restoredDestination.value = _ShellPage.messages.index;
        _visitedPages.add(_ShellPage.messages);
        _openedMessages = true;
        _showChats = request.messageKind == null && widget.chatsBuilder != null;
        if (request.messageKind case final kind?) _notificationKind = kind;
      case ShellNavigationDestination.account:
        _restoredDestination.value = _ShellPage.account.index;
        _visitedPages.add(_ShellPage.account);
    }
    return true;
  }

  void _postNavigationRequest(ShellNavigationDestination destination) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _reportFeed();
      if (destination == ShellNavigationDestination.messages &&
          _destination == _ShellPage.messages) {
        _ensureSelectedMessageTabVisible();
        scrollControllerToTop(_activeDestinationScroll);
      }
    });
  }

  void _ensureSelectedMessageTabVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tab = _selectedMessageTabKey.currentContext;
      if (tab == null) return;
      // The trailing filter can change the horizontal space for the tabs.
      unawaited(Scrollable.ensureVisible(
        tab,
        alignment: .5,
        duration: appReduceMotion(tab)
            ? Duration.zero
            : const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
      ));
    });
  }

  void _selectMessageTab(MessageKind? kind, {bool haptic = true}) {
    if (_selectedMessageTab == kind) return;
    if (haptic) unawaited(AppHaptics.selection(context));
    FocusManager.instance.primaryFocus?.unfocus();
    _cancelBottomTap();
    setState(() {
      _showChats = kind == null;
      if (kind != null) _notificationKind = kind;
    });
    _ensureSelectedMessageTabVisible();
  }

  Widget _notificationBody() {
    if (!_openedMessages) return const SizedBox.expand();
    return ValueListenableBuilder<bool>(
      valueListenable: TabSwipeSettings.enabled,
      builder: (context, enabled, _) => MessagesTabPages(
        selected: _selectedMessageTab,
        hasChats: widget.chatsBuilder != null,
        swipeEnabled: enabled,
        pageProgress: _messagePageProgress,
        onSelected: (kind) => _selectMessageTab(kind, haptic: false),
        pageBuilder: (context, kind) => AppRefreshSlot(
          controller: kind == null
              ? _chatsRefreshController
              : _notificationRefreshControllers[kind]!,
          child: Builder(
            builder: (context) =>
                (kind == null
                    ? widget.chatsBuilder?.call(context, _chatsScroll, const [])
                    : widget.notificationFeedBuilder?.call(
                        context,
                        kind,
                        _notificationScrolls[kind]!,
                        _notificationCategories[kind] ?? 0,
                      )) ??
                const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }

  late final Map<MessageKind, int> _notificationCategories = {
    ...?_preferences?._notificationCategories,
  };
  final _editedNotificationCategories = <MessageKind>{};

  void _setNotificationCategory(MessageKind kind, int value) {
    if (ClientShellPreferences._validNotificationCategory(kind, value) ==
        null) {
      return;
    }
    _editedNotificationCategories.add(kind);
    setState(() => _notificationCategories[kind] = value);
    final encoded = jsonEncode({
      for (final entry in _notificationCategories.entries)
        entry.key.name: entry.value,
    });
    widget.preferences?._values[
        ClientShellPreferences._notificationCategoriesPreference] = encoded;
    _preferences?._values[
        ClientShellPreferences._notificationCategoriesPreference] = encoded;
    _pendingPreferenceWrite = _pendingPreferenceWrite.then((_) async {
      try {
        await AppPreferencesStore.instance.write(
          ClientShellPreferences._notificationCategoriesPreference,
          encoded,
          legacy: ClientShellPreferences._storage,
        );
      } catch (_) {
        // Non-critical persistence failure should not disrupt reading.
      }
    });
  }

  bool _markingNotificationsRead = false;

  Widget? _markAllReadAction(BuildContext context) {
    final markRead = widget.onMarkNotificationsRead;
    if (markRead == null || !widget.authenticated) return null;
    final strings = _strings(context);
    return IconButton(
      icon: const Icon(Icons.done_all_rounded),
      tooltip: strings.notificationsMarkAllRead,
      onPressed: _markingNotificationsRead
          ? null
          : () async {
              if (_markingNotificationsRead) return;
              setState(() => _markingNotificationsRead = true);
              unawaited(AppHaptics.medium(context));
              bool? confirmed;
              try {
                confirmed = await markRead();
              } catch (_) {
                confirmed = false;
              } finally {
                if (mounted) setState(() => _markingNotificationsRead = false);
              }
              if (!context.mounted || confirmed == null) return;
              showAppToast(
                context,
                confirmed
                    ? strings.notificationsMarkedRead
                    : strings.notificationsMarkReadFailed,
                tone: confirmed ? AppToastTone.success : AppToastTone.error,
              );
            },
    );
  }

  Widget _notificationTopBar(BuildContext context) {
    final kind = _notificationKind;
    return MessagesTopBar(
      selected: _selectedMessageTab,
      selectedTabKey: _selectedMessageTabKey,
      page: _messagePageProgress,
      markAllReadAction: _markAllReadAction(context),
      hasChats: widget.chatsBuilder != null,
      category: _notificationCategories[kind] ?? 0,
      labelBuilder: (kind, label) =>
          kind == null ? _chatBadge(label) : _notificationBadge(kind, label),
      onCategoryChanged: (value) => _setNotificationCategory(kind, value),
      onSelected: _selectMessageTab,
      onDoubleTapSelected: () => unawaited(_handleTopTabDoubleTap()),
    );
  }

  Widget _notificationBadge(MessageKind kind, Widget label) =>
      WeiboNotificationBadge(
        preferences: widget.notificationPreferences,
        complete: kind != MessageKind.reposts || widget.unread.completeMentions,
        kind: switch (kind) {
          MessageKind.reposts => NotificationKind.mentions,
          MessageKind.comments => NotificationKind.comments,
          MessageKind.likes => NotificationKind.likes,
        },
        count: switch (kind) {
          MessageKind.reposts => widget.unread.mentions,
          MessageKind.comments => widget.unread.comments,
          MessageKind.likes => widget.unread.likes,
        },
        child: label,
      );

  Widget _chatBadge(Widget label) {
    final pending = [
      (NotificationKind.direct, widget.unread.direct),
      (NotificationKind.groups, widget.unread.groups),
    ].where((entry) => (entry.$2 ?? 0) > 0).toList();
    final numbers = [
      for (final entry in pending)
        widget.notificationPreferences?.badgeCount(entry.$1, entry.$2)
    ];
    final number = numbers.any((count) => count == null)
        ? null
        : numbers.fold<int>(0, (sum, count) => sum + count!);
    return Badge(
      isLabelVisible: pending.isNotEmpty,
      label: number == null ? null : Text(number > 99 ? '99+' : '$number'),
      child: label,
    );
  }

  String? get _accountDisplayName {
    final name = widget.accountProfile?.name.trim();
    if (name != null && name.isNotEmpty) return name;
    final fallback = widget.accountName?.trim();
    return fallback == null || fallback.isEmpty ? null : fallback;
  }

  Future<void> _showAccount() async {
    final action = await showAppActionSheet<_AccountAction>(
      context,
      title: _accountDisplayName ?? ui(context, Copy.accountAndLogin),
      subtitle: ui(context, widget.accountStatus),
      actions: [
        AppSheetAction(
          value: _AccountAction.login,
          label: _strings(context).signInAgain,
          icon: Icons.login,
        ),
        AppSheetAction(
          value: _AccountAction.logout,
          label: ui(context, Copy.logOut),
          icon: Icons.logout,
          destructive: true,
          hapticOnSelect: false,
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case _AccountAction.login:
        widget.onLogin();
      case _AccountAction.logout:
        await _confirmLogout(context);
      case null:
        break;
    }
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: ui(context, Copy.logOutOfWeibo),
      message: widget.onSwitchAccount == null
          ? ui(context, Copy.thisRemovesSavedLoginsForBothWeibo)
          : _strings(context).logoutSavedAccountMessage,
      cancelLabel: ui(context, Copy.cancel),
      confirmLabel: ui(context, Copy.logOut),
      destructive: true,
    );
    if (mounted && context.mounted && confirmed) await widget.onClearSession();
  }

  Widget _accountIdentity(BuildContext context) {
    final name = widget.authenticated ? _accountDisplayName : null;
    final profile = widget.authenticated ? widget.accountProfile : null;
    final url = profile?.avatar?.trim();
    final uri = url == null ? null : Uri.tryParse(url);
    final hasAvatar = uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
    final strings = _strings(context);
    final authenticated = widget.authenticated;
    final identity = AppPressable(
      onPressed: authenticated ? widget.onProfile : null,
      child: Row(children: [
        CachedAvatar(
          radius: 25,
          url: hasAvatar ? url : null,
          child:
              name == null ? null : Text(name.characters.first.toUpperCase()),
        ),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (name == null)
            UiText(authenticated ? Copy.myPosts : Copy.weiboAccount)
          else
            UserName(
                name: name,
                identity: profile?.identity ?? const UserIdentity()),
          if (authenticated || !widget.accountRestoring)
            UiText(widget.accountStatus,
                style: Theme.of(context).textTheme.bodySmall),
        ])),
      ]),
    );
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Expanded(child: identity),
        if (authenticated && widget.onEditProfile != null) ...[
          const SizedBox(width: 8),
          TextButton(
            onPressed: widget.onEditProfile,
            style: TextButton.styleFrom(
                foregroundColor: colors.onSurface,
                backgroundColor: colors.surfaceContainerHigh),
            child: Text(strings.settingsEditProfileShort),
          ),
        ],
      ]),
    );
  }

  Widget _switchAccountRow(AppLocalizations strings, {String? value}) => AppRow(
        value: value,
        icon: Icons.switch_account_outlined,
        title: strings.switchAccount,
        haptic: false,
        onTap: widget.onSwitchAccount,
      );

  /// Guest (or fallback) 「我的」: identity, account switching and login.
  /// Signed-in users get the unified profile from [ClientShell.accountPageBuilder].
  Widget _accountPage(BuildContext context) {
    final strings = _strings(context);
    final authenticated = widget.authenticated;
    return ListView(
      controller: _accountScroll,
      padding: appPagePadding(context, top: 12, bottom: 24),
      children: [
        AppSection(children: [
          _accountIdentity(context),
          if (widget.onSwitchAccount != null) _switchAccountRow(strings),
          if (!authenticated)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
              child: SizedBox(
                width: double.infinity,
                child: switch ((
                  widget.accountRestoring,
                  widget.accountUnavailable && widget.onRetryVerify != null
                )) {
                  (true, _) => Row(children: [
                      const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                      Expanded(child: UiText(widget.accountStatus)),
                    ]),
                  (false, true) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton(
                            onPressed: widget.onRetryVerify,
                            child: Text(strings.retryVerifyLogin)),
                        TextButton(
                            onPressed: widget.onLogin,
                            child: Text(strings.signInOnWeb)),
                      ],
                    ),
                  _ => FilledButton(
                      onPressed: widget.onLogin,
                      child: const UiText(Copy.logInToWeibo)),
                },
              ),
            ),
        ]),
      ],
    );
  }

  Future<void> _setLongPressToCompose(bool enabled) async {
    _editedComposeGuard = true;
    _longPressToCompose.value = enabled;
    _savePreference(ClientShellPreferences._longPressToComposeKey, '$enabled',
        isCurrent: () => _longPressToCompose.value == enabled);
    await _pendingPreferenceWrite;
  }

  Future<void> _openNewPost({required bool longPress}) async {
    final open = widget.onNewPost;
    final compose = widget.onCompose;
    if (longPress != _longPressToCompose.value ||
        (open == null && compose == null)) {
      return;
    }
    final openedAt = clock.now();
    if (_showBoardPanel) setState(_closeBoardPanel);
    _cancelBottomTap();
    unawaited(
        longPress ? AppHaptics.medium(context) : AppHaptics.light(context));
    if (open == null) {
      compose?.call();
      return;
    }
    final emptyExit = await open();
    if (!mounted ||
        !emptyExit ||
        longPress ||
        _longPressToCompose.value ||
        _showedComposeHint ||
        clock.now().difference(openedAt) > const Duration(seconds: 3)) {
      return;
    }
    _showedComposeHint = true;
    final strings = _strings(context);
    showAppToast(
      context,
      strings.composeAccidentalTap,
      actionLabel: strings.composeGuardEnable,
      persist: false,
      onAction: () {
        if (!mounted) return;
        unawaited(_setLongPressToCompose(true));
        showAppToast(context, _strings(context).settingsEnabled,
            tone: AppToastTone.success);
      },
    );
  }

  Widget _bottomNavigation(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final items = <(_ShellPage?, NavigationDestination, VoidCallback)>[
      (
        _ShellPage.home,
        NavigationDestination(
          icon: const Icon(Icons.home_outlined),
          selectedIcon: const Icon(Icons.home),
          label: ui(context, Copy.home),
        ),
        () => _onBottomTap(_ShellPage.home),
      ),
      (
        widget.searchBuilder == null ? null : _ShellPage.search,
        NavigationDestination(
          icon: const Icon(Icons.search),
          selectedIcon: const Icon(Icons.search_rounded),
          label: ui(context, Copy.search),
        ),
        _openSearch,
      ),
      (
        null,
        NavigationDestination(
          icon: const Icon(Icons.add),
          selectedIcon: const Icon(Icons.add_circle),
          label: strings.bottomCompose,
        ),
        () => unawaited(_openNewPost(longPress: false)),
      ),
      (
        _ShellPage.messages,
        NavigationDestination(
          icon: _unreadIcon(
              Icons.notifications_outlined, widget.unread.hasInteractions),
          selectedIcon:
              _unreadIcon(Icons.notifications, widget.unread.hasInteractions),
          label: strings.bottomNotifications,
        ),
        () => _onBottomTap(_ShellPage.messages),
      ),
      (
        _ShellPage.account,
        NavigationDestination(
          icon: _unreadIcon(
              Icons.person_outline, (widget.unread.followers ?? 0) > 0),
          selectedIcon:
              _unreadIcon(Icons.person, (widget.unread.followers ?? 0) > 0),
          label: ui(context, Copy.me),
        ),
        () => _onBottomTap(_ShellPage.account),
      ),
    ];
    final selectedIndex = switch (_destination) {
      _ShellPage.search => 1,
      _ShellPage.messages => 3,
      _ShellPage.account => 4,
      _ => 0,
    };
    return GlassBottomNavigation(
      destinations: [for (final item in items) item.$2],
      selectedIndex: selectedIndex,
      onLongPress: {
        if (_longPressToCompose.value)
          2: () => unawaited(_openNewPost(longPress: true)),
      },
      onLongPressShortTap: {
        if (_longPressToCompose.value)
          2: () =>
              showAppToast(context, _strings(context).longPressToComposeHint),
      },
      onDestinationSelected: (index) {
        if (items[index].$1 == null) _cancelBottomTap();
        items[index].$3();
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _appearance,
        builder: (context, _) {
          final options = _navigationOptions.value;
          final hideBars = _barsHidden &&
              _destination == _ShellPage.home &&
              options.contains(_NavigationOption.hideBarsOnScroll);
          final home = _destination == _ShellPage.home;
          final glassEnabled = HomeStyleTopBar.usesGlass(context);
          final messages = _destination == _ShellPage.messages;
          final deviceInsets = MediaQuery.of(context);
          final hasOuterBar = _usesOuterBar(_destination);
          return PopScope<void>(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) _handleRootBack();
              },
              child: StatusBarScrollToTop(
                  controller: () => _activeDestinationScroll,
                  canScroll: () => !_showBoardPanel,
                  child: ScrollChromeScaffold(
                    hidden: hideBars,
                    scope: _currentPage,
                    extendBody: true,
                    extendBodyBehindAppBar: true,
                    appBar: !hasOuterBar
                        ? null
                        : PreferredSize(
                            preferredSize:
                                const Size.fromHeight(kToolbarHeight),
                            child: Builder(builder: (context) {
                              return GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                excludeFromSemantics: true,
                                onTap: options.contains(
                                            _NavigationOption.bannerTop) &&
                                        !_showBoardPanel
                                    ? _scrollToTop
                                    : null,
                                child: messages
                                    ? _notificationTopBar(context)
                                    : home
                                        ? HomeStyleTopBar(
                                            tabs: _homeTabs(),
                                            actions: [
                                              if (home)
                                                IconButton(
                                                  key: const ValueKey(
                                                      'home-feed-menu'),
                                                  tooltip: ui(
                                                      context, Copy.switchFeed),
                                                  onPressed: _toggleBoardPanel,
                                                  icon: Icon(_showBoardPanel
                                                      ? Icons
                                                          .keyboard_arrow_up_rounded
                                                      : Icons
                                                          .keyboard_arrow_down_rounded),
                                                ),
                                            ],
                                          )
                                        : AppBar(
                                            automaticallyImplyLeading: false,
                                            title: Text(
                                              _destination == _ShellPage.account
                                                  ? (widget.authenticated
                                                          ? _accountDisplayName
                                                          : null) ??
                                                      ui(context, Copy.me)
                                                  : ui(context,
                                                      Copy.notifications),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              key: ValueKey(_destination),
                                            ),
                                            actions: [
                                              if (messages)
                                                if (_markAllReadAction(context)
                                                    case final action?)
                                                  action,
                                              if (_destination ==
                                                  _ShellPage.account)
                                                IconButton(
                                                  tooltip: ui(
                                                      context, Copy.settings),
                                                  onPressed: _settings,
                                                  icon: const Icon(
                                                      Icons.settings_outlined),
                                                ),
                                            ],
                                          ),
                              );
                            }),
                          ),
                    body: SafeArea(
                        top: false,
                        bottom: false,
                        child: Builder(builder: (context) {
                          final insets = MediaQuery.of(context);
                          final top = deviceInsets.padding.top + kToolbarHeight;
                          Widget root(_ShellPage page, Widget child) {
                            if (page == _ShellPage.home) {
                              return Padding(
                                padding: EdgeInsets.only(
                                    top: glassEnabled
                                        ? 0
                                        : deviceInsets.padding.top),
                                child: MediaQuery.removePadding(
                                  context: context,
                                  removeTop: true,
                                  child: _HomeFeedTopInset(
                                    value: glassEnabled ? top : kToolbarHeight,
                                    child: child,
                                  ),
                                ),
                              );
                            }
                            if (_usesOuterBar(page)) {
                              return Padding(
                                padding: EdgeInsets.only(top: top),
                                child: MediaQuery.removePadding(
                                    context: context,
                                    removeTop: true,
                                    child: child),
                              );
                            }
                            // Embedded bars own their status-bar inset.
                            return MediaQuery(
                              data: insets.copyWith(
                                padding: insets.padding
                                    .copyWith(top: deviceInsets.padding.top),
                                viewPadding: insets.viewPadding.copyWith(
                                    top: deviceInsets.viewPadding.top),
                              ),
                              child: child,
                            );
                          }

                          return BottomTabTapGuardScope(
                              onReturnToReading: _onReturnToReadingTapped,
                              child: Stack(fit: StackFit.expand, children: [
                                ExcludeSemantics(
                                  excluding: _showBoardPanel,
                                  child: IndexedStack(
                                      sizing: StackFit.expand,
                                      index: _destination.index,
                                      children: [
                                        root(_ShellPage.home, _homeBody()),
                                        root(
                                            _ShellPage.messages,
                                            TickerMode(
                                              enabled: messages,
                                              child: _notificationBody(),
                                            )),
                                        root(
                                            _ShellPage.account,
                                            TickerMode(
                                              enabled: _destination ==
                                                  _ShellPage.account,
                                              child: AppRefreshSlot(
                                                controller:
                                                    _accountRefreshController,
                                                child: _embeddedAccount
                                                    ? Builder(
                                                        builder: (context) => widget
                                                            .accountPageBuilder!(
                                                          context,
                                                          _accountScroll,
                                                          () => unawaited(
                                                              _settings()),
                                                        ),
                                                      )
                                                    : Builder(
                                                        builder: _accountPage),
                                              ),
                                            )),
                                        root(_ShellPage.search, _searchBody()),
                                      ]),
                                ),
                                if ((glassEnabled && (home || messages)) ||
                                    (home &&
                                        options.contains(_NavigationOption
                                            .hideBarsOnScroll)))
                                  Positioned(
                                    top: 0,
                                    left: 0,
                                    right: 0,
                                    child: MediaQuery(
                                      data: deviceInsets,
                                      child: const StatusBarScrim(),
                                    ),
                                  ),
                                if (_refreshingPage == _currentPage)
                                  Positioned(
                                    top: hasOuterBar ? top : 0,
                                    left: 0,
                                    right: 0,
                                    child: const IgnorePointer(
                                        child: LinearProgressIndicator(
                                            minHeight: 2)),
                                  ),
                              ]));
                        })),
                    bottomNavigationBar: _bottomNavigation(context),
                  )));
        },
      );
}

class _HomeFeedTopInset extends InheritedWidget {
  const _HomeFeedTopInset({required this.value, required super.child});

  final double value;

  @override
  bool updateShouldNotify(_HomeFeedTopInset previous) =>
      previous.value != value;
}

class _HomeFeedPage extends StatefulWidget {
  const _HomeFeedPage({super.key, required this.visited, required this.child});

  final bool visited;
  final Widget Function() child;

  @override
  State<_HomeFeedPage> createState() => _HomeFeedPageState();
}

class _HomeFeedPageState extends State<_HomeFeedPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.visited;

  @override
  void didUpdateWidget(covariant _HomeFeedPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visited != widget.visited) updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.visited ? widget.child() : const SizedBox.expand();
  }
}

class PlannedPage extends StatelessWidget {
  const PlannedPage(
      {super.key,
      required this.title,
      required this.description,
      required this.icon});
  final Object title, description;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: UiText(title)),
      body: SafeArea(
          child: Center(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon,
                        size: 48, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 20),
                    UiText(Copy.notAvailableYet,
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    UiText(description,
                        textAlign: TextAlign.center,
                        style: const TextStyle(height: 1.6)),
                    const SizedBox(height: 24),
                    AppPillButton(
                        onPressed: () => Navigator.of(context).pop(),
                        label: const UiText(Copy.back)),
                  ])))));
}

class _TextControllerOwner extends StatefulWidget {
  const _TextControllerOwner({required this.builder});

  final Widget Function(BuildContext context, TextEditingController controller)
      builder;

  @override
  State<_TextControllerOwner> createState() => _TextControllerOwnerState();
}

class _TextControllerOwnerState extends State<_TextControllerOwner> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}
