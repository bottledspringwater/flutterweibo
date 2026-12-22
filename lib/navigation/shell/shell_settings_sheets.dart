import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../detail/detail_action_bar_settings.dart';
import '../../emoji/emoji_text.dart';
import '../../feed/feed_actions_settings.dart';
import '../../feed/feed_refresh_settings.dart';
import '../../feed/ip_location_settings.dart';
import '../../feed/keyword_filters.dart';
import '../../feed/repost_grouping_settings.dart';
import '../../feed/timeline_image_settings.dart';
import '../../feed/video_playback_settings.dart';
import '../../identity/identity_display_settings.dart';
import '../../l10n/app_language.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/reading_position_settings.dart';
import '../../reading/reading_text_settings.dart';
import '../../settings/backup/backup_restore_page.dart';
import '../../settings/backup/backup_settings.dart';
import '../../ui/app_ui.dart';
import '../../update/app_updater.dart';
import '../tab_swipe_settings.dart';
import '../top_tab_double_tap_settings.dart';
import 'client_shell_controller.dart';
import 'client_shell_preferences.dart';
import 'shell_board_controller.dart';
import 'shell_support_widgets.dart';

extension ShellSettingsSheets on ClientShellController {
  Widget _navigationSwitch(NavigationOption option, {String? title}) =>
      ValueListenableBuilder<Set<NavigationOption>>(
        valueListenable: navigationOptions,
        builder: (context, enabled, _) => AppSwitchRow(
          icon: Icons.trending_up_rounded,
          title: title ?? ui(context, option.label),
          value: enabled.contains(option),
          onChanged: (value) => setNavigationOption(option, value),
        ),
      );

  Future<void> openSettingsPage(BuildContext context, Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  Future<void> saveSettings(BuildContext context, Future<void> Function() write,
      String failure) async {
    try {
      await write();
    } catch (_) {
      if (context.mounted)
        showAppToast(context, failure, tone: AppToastTone.error);
    }
  }

  Widget deviceSwitch(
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
          onChanged: (next) => saveSettings(
            context,
            () => write(next),
            shellStrings(context).settingsSaveFailed,
          ),
        ),
      );

  Widget _bottomTabTapSetting() =>
      ValueListenableBuilder<Set<NavigationOption>>(
        valueListenable: navigationOptions,
        builder: (context, options, _) {
          final strings = shellStrings(context);
          final doubleTapTopOnly =
              options.contains(NavigationOption.bottomDoubleTapTopOnly);
          final title = strings.bottomTabCurrentIconTap;
          final choices = {
            false: strings.bottomTabTapSingleTopDoubleRefresh,
            true: strings.bottomTabTapDoubleTopOnly,
          };
          return AppRow(
            icon: Icons.touch_app_outlined,
            title: title,
            value: choices[doubleTapTopOnly],
            haptic: false,
            onTap: () async {
              final next = await chooseSetting(
                  context, title, choices, doubleTapTopOnly);
              if (!context.mounted ||
                  next == null ||
                  next == doubleTapTopOnly) {
                return;
              }
              setNavigationOption(
                  NavigationOption.bottomDoubleTapTopOnly, next);
            },
          );
        },
      );

  Widget _topTabDoubleTapSetting() =>
      ValueListenableBuilder<TopTabDoubleTapMode>(
        valueListenable: TopTabDoubleTapSettings.mode,
        builder: (context, mode, _) {
          final strings = shellStrings(context);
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
              final next = await chooseSetting(context, title, choices, mode);
              if (!context.mounted || next == null || next == mode) return;
              await saveSettings(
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
          final strings = shellStrings(context);
          final title = strings.detailActionBarPosition;
          final choices = {
            DetailActionBarSide.right: strings.detailActionBarBottomRight,
            DetailActionBarSide.left: strings.detailActionBarBottomLeft,
          };
          return AppRow(
            icon: Icons.dock_outlined,
            title: title,
            value: choices[side],
            haptic: false,
            onTap: () async {
              final next = await chooseSetting(context, title, choices, side);
              if (!context.mounted || next == null || next == side) return;
              await saveSettings(
                context,
                () => DetailActionBarSettings.setSide(next),
                strings.settingsSaveFailed,
              );
            },
          );
        },
      );

  Widget hapticsSetting() => ValueListenableBuilder<AppHapticMode>(
        valueListenable: AppHaptics.mode,
        builder: (context, mode, _) {
          final strings = shellStrings(context);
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
                await saveSettings(context, () => AppHaptics.setMode(next),
                    strings.settingsSaveFailed);
              }
            },
          );
        },
      );

  Widget textSizeSettings(ReadingTextSettings settings) =>
      ValueListenableBuilder<ReadingTextSize>(
        valueListenable: settings,
        builder: (context, size, _) {
          final strings = shellStrings(context);

          final followsSystem = size == ReadingTextSize.system;
          void select(ReadingTextSize next) {
            unawaited(saveSettings(context, () => settings.select(next),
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

  Widget timelineImageOptions(TimelineImageSettings settings) =>
      ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final strings = shellStrings(context);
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
              final next = await chooseSetting(
                context,
                strings.settingsImageLoading,
                choices,
                settings.loading,
              );
              if (context.mounted && next != null) {
                await saveSettings(context, () => settings.setLoading(next),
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
          final strings = shellStrings(context);
          return AppSwitchRow(
            icon: Icons.crop_square_rounded,
            title: strings.settingsSquareSingleImage,
            value: settings.squareSingleImage,
            onChanged: (value) => saveSettings(
                context,
                () => settings.setSquareSingleImage(value),
                strings.timelineImageLayoutSaveFailed),
          );
        },
      );

  Widget languageSetting(BuildContext context) {
    final strings = shellStrings(context);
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
            final value = await chooseSetting(
                context, strings.settingsInterfaceLanguage, choices, current);
            if (context.mounted && value != null && value != current) {
              await saveSettings(
                  context,
                  () => AppLanguage.instance.select(value),
                  ui(context, Copy.couldNotSaveLanguagePreferencePleaseTry));
            }
          },
        );
      },
    );
  }

  Future<void> openBackup(
    BuildContext settingsContext,
    KeywordFilters filters,
    ReadingTextSettings readingText,
    TimelineImageSettings images,
    ValueNotifier<int> limit,
    Future<void> Function(int) writeLimit,
  ) async {
    final owner = boardOwner;
    final generation = widget.backupSessionGeneration?.call();
    final service = BackupSettings(
      subscriptions: widget.backupSubscriptions,
      filters: filters,
      readingText: readingText,
      images: images,
      readBoards: () => backupBoards(owner),
      writeBoards: (boards) => restoreBackupBoards(boards, owner),
      readPageLimit: () => limit.value,
      writePageLimit: writeLimit,
      isCurrent: () =>
          mounted &&
          owner == boardOwner &&
          generation == widget.backupSessionGeneration?.call(),
    );
    await openSettingsPage(
        settingsContext, BackupRestorePage(settings: service));
  }

  Widget settingsSearchField(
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

  List<Widget> settingsSections(AppLocalizations strings, String query,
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

  Future<String?> appVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) return formatDisplayAppVersion(info.version);
    } catch (_) {
      // The app can be used without platform package metadata.
    }
    return null;
  }

  Future<T?> chooseSetting<T>(BuildContext context, String title,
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

  List<(String, Widget)> feedSettingsRows(
      BuildContext context, AppLocalizations strings) {
    final imageSettings = TimelineImageScope.of(context);
    final identity = IdentityDisplayScope.of(context);
    return <(String, Widget)>[
      (
        '${strings.settingsAutoRefreshOnColdStart} 冷启动 启动 打开 自动 刷新 不自动刷新 手动 cold start auto refresh',
        deviceSwitch(
          strings.settingsAutoRefreshOnColdStart,
          FeedRefreshSettings.autoRefreshOnColdStart,
          FeedRefreshSettings.setAutoRefreshOnColdStart,
          icon: Icons.refresh_rounded,
        )
      ),
      (
        '${strings.settingsGroupReposts} repost group 转发 合并 分组',
        deviceSwitch(
          strings.settingsGroupReposts,
          RepostGroupingSettings.enabled,
          RepostGroupingSettings.setEnabled,
          icon: Icons.repeat_rounded,
        )
      ),
      (
        '${strings.settingsShowFeedActions} 转评赞 转发 评论 点赞 actions buttons',
        deviceSwitch(
          strings.settingsShowFeedActions,
          FeedActionsSettings.enabled,
          FeedActionsSettings.setEnabled,
          icon: Icons.favorite_border_rounded,
        )
      ),
      (
        '${strings.settingsShowIpLocation} ip location 属地 归属地',
        deviceSwitch(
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
            onChanged: (show) => saveSettings(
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
        _navigationSwitch(NavigationOption.searchHotFeed,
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
                  deviceSwitch(
                      label,
                      ReadingPositionSettings.enabled(option),
                      (value) =>
                          ReadingPositionSettings.setEnabled(option, value)),
              ]),
            ),
          ),
        )
      ),
    ];
  }

  List<(String, Widget)> videoSettingsRows(AppLocalizations strings) {
    return <(String, Widget)>[
      (
        '${strings.settingsAutoPlayVideo} video autoplay auto play start 点进 打开 视频 自动 播放 不自动播放 手动',
        deviceSwitch(
          strings.settingsAutoPlayVideo,
          VideoPlaybackSettings.autoPlayVideo,
          VideoPlaybackSettings.setAutoPlayVideo,
          icon: Icons.play_arrow_rounded,
        )
      ),
      (
        '${strings.settingsMuteVideo} video mute silent 视频 静音 播放',
        deviceSwitch(
          strings.settingsMuteVideo,
          VideoPlaybackSettings.muteVideo,
          VideoPlaybackSettings.setMuteVideo,
          icon: Icons.volume_off_outlined,
        )
      ),
      (
        '${strings.settingsMuteLiveStream} live stream mute silent sound audio 直播 静音 默认 声音 播放',
        deviceSwitch(
          strings.settingsMuteLiveStream,
          VideoPlaybackSettings.muteLiveStream,
          VideoPlaybackSettings.setMuteLiveStream,
          icon: Icons.live_tv_rounded,
        )
      ),
      (
        '${strings.settingsLoopVideo} video loop repeat 视频 循环 重复 播放',
        deviceSwitch(
          strings.settingsLoopVideo,
          VideoPlaybackSettings.loopVideo,
          VideoPlaybackSettings.setLoopVideo,
          icon: Icons.loop_rounded,
        )
      ),
      (
        '${strings.settingsMuteLivePhoto} live photo mute silent 实况 照片 动态图 静音',
        deviceSwitch(
          strings.settingsMuteLivePhoto,
          VideoPlaybackSettings.muteLivePhoto,
          VideoPlaybackSettings.setMuteLivePhoto,
          icon: Icons.motion_photos_off_outlined,
        )
      ),
      (
        '${strings.settingsVideoGestures} video gesture brightness volume seek 视频 手势 亮度 音量 快进 倍速',
        deviceSwitch(
          strings.settingsVideoGestures,
          VideoPlaybackSettings.gesturesEnabled,
          VideoPlaybackSettings.setGesturesEnabled,
          icon: Icons.gesture_rounded,
        )
      ),
    ];
  }

  List<(String, Widget)> navigationSettingsRows(AppLocalizations strings) {
    return <(String, Widget)>[
      (
        '${strings.tabHorizontalSwipe} home messages profile me search detail tab horizontal swipe 首页 消息 个人主页 我的 搜索 详情 标签 横滑 滑动切换',
        deviceSwitch(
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
        deviceSwitch(
          strings.longPressToCompose,
          composeGuard,
          setLongPressToCompose,
          icon: Icons.edit_outlined,
        )
      ),
      (
        '${strings.longPressToRepostAndComment} long press repost comment like feed 长按 转发 评论 点赞 转评赞 信息流 误触',
        deviceSwitch(
          strings.longPressToRepostAndComment,
          FeedActionsSettings.longPressActions,
          FeedActionsSettings.setLongPressActions,
          icon: Icons.comment_outlined,
        )
      ),
    ];
  }
}
