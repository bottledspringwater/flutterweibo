import '../../feed/keyword_filters.dart';
import '../../feed/repost_grouping_settings.dart';
import '../../feed/timeline_image_settings.dart';
import '../../l10n/app_language.dart';
import '../../navigation/app_theme.dart';
import '../../navigation/home_top_bar_glass_settings.dart';
import '../../profile/profile_tab_swipe_settings.dart';
import '../../profile/subscription_store.dart';
import '../../reading/reading_position_settings.dart';
import '../../reading/reading_text_settings.dart';
import '../../ui/app_haptics.dart';
import 'backup_payload.dart';

enum BackupRestoreFailure { accountChanged, loginRequired, rollbackFailed }

typedef BackupWrite = Future<void> Function();

/// Connects the portable schema to the live app settings. The account closure
/// binds a settings visit to its original login and shell.
class BackupSettings {
  BackupSettings({
    required this.subscriptions,
    required this.filters,
    required this.readingText,
    required this.images,
    required this.readBoards,
    required this.writeBoards,
    required this.readPageLimit,
    required this.writePageLimit,
    required this.readHorizontalSwipe,
    required this.writeHomeHorizontalSwipe,
    required this.writeMessagesHorizontalSwipe,
    required this.isCurrent,
    AppTheme? theme,
    AppLanguage? language,
  })  : theme = theme ?? AppTheme.instance,
        language = language ?? AppLanguage.instance;

  final SubscriptionStore? subscriptions;
  final KeywordFilters filters;
  final ReadingTextSettings readingText;
  final TimelineImageSettings images;
  final BackupBoards Function() readBoards;
  final Future<void> Function(BackupBoards) writeBoards;
  final int Function() readPageLimit;
  final Future<void> Function(int) writePageLimit;
  final ({bool home, bool messages}) Function() readHorizontalSwipe;
  final Future<void> Function(bool) writeHomeHorizontalSwipe;
  final Future<void> Function(bool) writeMessagesHorizontalSwipe;
  final bool Function() isCurrent;
  final AppTheme theme;
  final AppLanguage language;

  void _checkCurrent() {
    if (!isCurrent()) throw BackupRestoreFailure.accountChanged;
  }

  Future<BackupPayload> capture() async {
    _checkCurrent();
    final store = subscriptions;
    await Future.wait([
      if (store != null) store.initialize(),
      filters.initialize(),
      readingText.initialize(),
      images.initializePreferences(),
    ]);
    _checkCurrent();
    final swipe = readHorizontalSwipe();
    return BackupPayload.capture(
      subscriptions: store == null
          ? null
          : (
              users: {for (final user in store.users) user.id: user.name},
              includeSpecial: store.includeSpecial,
            ),
      filters: (
        words: filters.value,
        accounts: filters.accounts,
        types: filters.types,
        showPlaceholder: filters.showPlaceholder,
      ),
      boards: readBoards(),
      preferences: (
        theme: theme.mode,
        pureBlack: theme.pureBlack,
        language: language.selection,
        readingText: readingText.value,
        homeGlass: HomeTopBarGlassSettings.enabled.value,
        homeHorizontalSwipe: swipe.home,
        messagesHorizontalSwipe: swipe.messages,
        profileHorizontalSwipe: ProfileTabSwipeSettings.enabled.value,
        haptics: AppHaptics.mode.value,
        groupReposts: RepostGroupingSettings.enabled.value,
        readingHome:
            ReadingPositionSettings.enabled(ReadingPositionOption.home).value,
        readingProfile: ReadingPositionSettings.enabled(
                ReadingPositionOption.profileRecording)
            .value,
        readingPrompt:
            ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
                .value,
        imagesWifi: images.enabled(TimelineImageNetwork.wifi),
        imagesMobile: images.enabled(TimelineImageNetwork.mobile),
        squareImage: images.squareSingleImage,
        timelinePages: readPageLimit(),
      ),
    );
  }

  bool _restoring = false;

  Future<void> restore(BackupPayload input, BackupRestoreMode mode) async {
    if (_restoring) throw StateError('Backup restore in progress');
    _restoring = true;
    try {
      await _restore(input, mode);
    } finally {
      _restoring = false;
    }
  }

  Future<void> _restore(BackupPayload input, BackupRestoreMode mode) async {
    final previous = await capture();
    final store = subscriptions;
    if (input.subscriptions != null && store == null) {
      throw BackupRestoreFailure.loginRequired;
    }
    final next =
        mode == BackupRestoreMode.merge ? previous.merge(input) : input;
    final previousSubscriptions = store?.users;
    final old = previous.preferences, value = next.preferences;
    final completed = <BackupWrite>[];
    Future<void> write(BackupWrite apply, BackupWrite rollback) async {
      _checkCurrent();
      completed.add(rollback);
      await apply();
    }

    try {
      if (next.subscriptions case final selections? when store != null) {
        await write(
          () => store.restoreSelections(selections.users,
              includeSpecial: selections.includeSpecial),
          () => store.restorePreviousSelections(
              previousSubscriptions!, previous.subscriptions!.includeSpecial),
        );
      }
      await write(() => _writeFilters(next.filters),
          () => _writeFilters(previous.filters));
      await write(
          () => writeBoards(next.boards), () => writeBoards(previous.boards));
      await write(() => theme.restoreAppearance(value.theme, value.pureBlack),
          () => theme.restoreAppearance(old.theme, old.pureBlack));
      await write(() => readingText.select(value.readingText),
          () => readingText.select(old.readingText));
      await write(() => HomeTopBarGlassSettings.setEnabled(value.homeGlass),
          () => HomeTopBarGlassSettings.setEnabled(old.homeGlass));
      if (value.homeHorizontalSwipe case final enabled?) {
        await write(() => writeHomeHorizontalSwipe(enabled),
            () => writeHomeHorizontalSwipe(old.homeHorizontalSwipe!));
      }
      if (value.messagesHorizontalSwipe case final enabled?) {
        await write(() => writeMessagesHorizontalSwipe(enabled),
            () => writeMessagesHorizontalSwipe(old.messagesHorizontalSwipe!));
      }
      if (value.profileHorizontalSwipe case final enabled?) {
        await write(
            () => ProfileTabSwipeSettings.setEnabled(enabled),
            () => ProfileTabSwipeSettings.setEnabled(
                old.profileHorizontalSwipe ?? false));
      }
      await write(() => AppHaptics.setMode(value.haptics),
          () => AppHaptics.setMode(old.haptics));
      await write(() => RepostGroupingSettings.setEnabled(value.groupReposts),
          () => RepostGroupingSettings.setEnabled(old.groupReposts));
      for (final (option, updated, prior) in [
        (ReadingPositionOption.home, value.readingHome, old.readingHome),
        (
          ReadingPositionOption.profileRecording,
          value.readingProfile,
          old.readingProfile
        ),
        (
          ReadingPositionOption.profilePrompt,
          value.readingPrompt,
          old.readingPrompt
        ),
      ]) {
        await write(() => ReadingPositionSettings.setEnabled(option, updated),
            () => ReadingPositionSettings.setEnabled(option, prior));
      }
      await write(() => _writeImages(value), () => _writeImages(old));
      await write(() => writePageLimit(value.timelinePages),
          () => writePageLimit(old.timelinePages));
      await write(() => language.select(value.language),
          () => language.select(old.language));
      _checkCurrent();
    } catch (_) {
      var rollbackFailed = false;
      for (final rollback in completed.reversed) {
        try {
          await rollback();
        } catch (_) {
          rollbackFailed = true;
        }
      }
      if (rollbackFailed) throw BackupRestoreFailure.rollbackFailed;
      rethrow;
    }
  }

  Future<void> _writeFilters(BackupFilters data) => filters.restoreLocalRules(
      words: data.words,
      accounts: data.accounts,
      types: data.types,
      showPlaceholder: data.showPlaceholder);

  Future<void> _writeImages(BackupPreferences data) =>
      images.restorePreferences(
          wifi: data.imagesWifi,
          mobile: data.imagesMobile,
          square: data.squareImage);
}
