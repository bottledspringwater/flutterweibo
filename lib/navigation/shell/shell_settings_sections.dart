import 'package:material_ui/material_ui.dart';

import '../../feed/feed_actions_settings.dart';
import '../../feed/feed_refresh_settings.dart';
import '../../feed/ip_location_settings.dart';
import '../../feed/media_system_control.dart';
import '../../feed/repost_grouping_settings.dart';
import '../../feed/timeline_image_settings.dart';
import '../../feed/video_playback_settings.dart';
import '../../feed/video_viewer.dart'
    show pickVideoExitBehavior, videoExitBehaviorLabel;
import '../../identity/identity_display_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/app_ui.dart';
import '../home_board_navigation.dart';
import 'client_shell_controller.dart';
import 'client_shell_preferences.dart';
import 'shell_board_controller.dart';
import 'shell_home_tab.dart';
import 'shell_settings_sheets.dart';

extension ShellSettingsSections on ClientShellController {
  static final _feedFlags = [
    FeedRefreshSettings.autoRefreshOnColdStart,
    RepostGroupingSettings.enabled,
    FeedActionsSettings.enabled,
    IpLocationSettings.enabled,
  ];
  static final _videoFlags = [
    VideoPlaybackSettings.autoPlayVideo,
    VideoPlaybackSettings.muteVideo,
    VideoPlaybackSettings.muteLiveStream,
    VideoPlaybackSettings.loopVideo,
    VideoPlaybackSettings.muteLivePhoto,
    VideoPlaybackSettings.gesturesEnabled,
  ];
  static final _videoChanges = Listenable.merge(_videoFlags);

  (String, List<(String, Widget)>) feedMediaSection(
      BuildContext context,
      AppLocalizations strings,
      StateSetter update,
      TimelineImageSettings? imageSettings,
      {required bool searching}) {
    final identity = IdentityDisplayScope.of(context);
    final feedRows = feedSettingsRows(context, strings);
    final videoRows = videoSettingsRows(strings);
    final navigationRows = navigationSettingsRows(strings);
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

    return (
      strings.settingsGroupFeedMediaControls,
      [
        (
          '${strings.homeDefaultBoard} default home board 默认 首页 板块 分组',
          AppRow(
            icon: Icons.star_outline_rounded,
            title: strings.homeDefaultBoard,
            value: homeBoardLabel(context, widget.boards[defaultPinnedFeed]!),
            haptic: false,
            onTap: () async {
              await pickDefaultHomeBoard(context);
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
                final picked = await showAppActionSheet<FeedRefreshOrder>(
                  context,
                  title: strings.settingsFeedRefreshOrder,
                  subtitle: strings.settingsFeedRefreshOrderHint,
                  selectionFeedback: true,
                  actions: [
                    AppSheetAction(
                      value: FeedRefreshOrder.newestFirst,
                      label: strings.feedRefreshOrderNewestFirst,
                      selected: order == FeedRefreshOrder.newestFirst,
                    ),
                    AppSheetAction(
                      value: FeedRefreshOrder.oldestFirst,
                      label: strings.feedRefreshOrderOldestFirst,
                      selected: order == FeedRefreshOrder.oldestFirst,
                    ),
                  ],
                );
                if (context.mounted && picked != null && picked != order) {
                  await saveSettings(
                      context,
                      () => FeedRefreshSettings.setRefreshOrder(picked),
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
                  final value = await chooseSetting(
                      context,
                      strings.settingsRefreshPages,
                      const {1: '1', 3: '3', 5: '5'},
                      pages);
                  if (context.mounted && value != null) limit.value = value;
                },
              ),
            )
          ),
        (
          '${strings.settingsFeedCardPreferences} feed cards reading 信息流 卡片 阅读',
          ListenableBuilder(
              listenable: Listenable.merge(
                  [..._feedFlags, identity, imageSettings, navigationOptions]),
              builder: (_, __) {
                var enabled = 0;
                for (final flag in _feedFlags) {
                  if (flag.value) enabled++;
                }
                if (identity.showMembership) enabled++;
                if (imageSettings?.squareSingleImage == true) enabled++;
                if (navigationOptions.value
                    .contains(NavigationOption.searchHotFeed)) enabled++;
                final total =
                    _feedFlags.length + (imageSettings == null ? 2 : 3);
                return preferencesRow(strings.settingsFeedCardPreferences,
                    Icons.view_agenda_outlined, feedRows,
                    value: strings.settingsEnabledCountValue(enabled, total));
              })
        ),
        if (searching) ...feedRows,
        if (imageSettings != null)
          (
            '${strings.settingsImageLoading} image loading wifi data 图片 加载 流量 图片自动加载',
            timelineImageOptions(imageSettings)
          ),
        (
          '${strings.settingsVideoPlaybackPreferences} video playback live photo live stream 视频 播放 实况 直播',
          ListenableBuilder(
              listenable: _videoChanges,
              builder: (_, __) => preferencesRow(
                  strings.settingsVideoPlaybackPreferences,
                  Icons.play_circle_outline_rounded,
                  videoRows,
                  value: strings.settingsEnabledCountValue(
                      _videoFlags.where((flag) => flag.value).length,
                      _videoFlags.length)))
        ),
        if (searching) ...videoRows,
        (
          '${strings.settingsVideoBackgroundExit} video background exit pip floating audio playback 视频 直播 退出 后台 悬浮窗 画中画 仅音频 播放 熄屏 锁屏',
          ValueListenableBuilder<VideoExitBehavior>(
            valueListenable: VideoPlaybackSettings.backgroundExitBehavior,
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
                await VideoPlaybackSettings.setBackgroundExitBehavior(picked);
                await MediaSystemControl.setBackgroundPlaybackEnabled(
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
            valueListenable: VideoPlaybackSettings.pageExitBehavior,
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
                await VideoPlaybackSettings.setPageExitBehavior(picked);
                if (context.mounted) update(() {});
              },
            ),
          )
        ),
        (
          '${strings.settingsNavigationGesturePreferences} navigation gestures 导航 手势',
          preferencesRow(strings.settingsNavigationGesturePreferences,
              Icons.touch_app_outlined, navigationRows)
        ),
        if (searching) ...navigationRows,
        (
          '${strings.settingsHaptics} haptics vibration feedback 震动 触感 触觉 反馈 四级分级规范 4-tier',
          hapticsSetting()
        ),
      ]
    );
  }
}
