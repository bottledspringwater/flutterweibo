import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../diagnostics/diagnostic_log.dart';
import '../../diagnostics/diagnostic_report_page.dart';
import '../../feed/feed_actions_settings.dart';
import '../../feed/feed_refresh_settings.dart';
import '../../feed/ip_location_settings.dart';
import '../../feed/keyword_filters.dart';
import '../../feed/media_system_control.dart';
import '../../feed/repost_grouping_settings.dart';
import '../../feed/timeline_image_settings.dart';
import '../../feed/video_playback_settings.dart';
import '../../feed/video_viewer.dart'
    show pickVideoExitBehavior, videoExitBehaviorLabel;
import '../../identity/identity_display_settings.dart';
import '../../l10n/ui_text.dart';
import '../../reading/reading_store.dart';
import '../../reading/reading_text_settings.dart';
import '../../reading/storage_page.dart';
import '../../settings/background_blur_settings.dart';
import '../../settings/photo_exif_settings.dart';
import '../../ui/app_ui.dart';
import '../../update/app_update_sheet.dart';
import '../../update/app_updater.dart';
import '../home_board_navigation.dart';
import '../home_top_bar_glass_settings.dart';
import 'client_shell_controller.dart';
import 'client_shell_preferences.dart';
import 'shell_board_controller.dart';
import 'shell_home_tab.dart';
import 'shell_me_tab.dart';
import 'shell_settings_sheets.dart';
import 'shell_support_widgets.dart';

extension ShellSettingsPage on ClientShellController {
  Future<void> openSettings() async {
    cancelBottomTap();
    var mode = widget.themeMode;
    var pureBlack = widget.pureBlackDark;
    var savingTheme = false;
    final version = appVersion();
    if (widget.readingStore case final store?) {
      unawaited(store.refreshStorage().catchError((Object _) {}));
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => TextControllerOwner(
        builder: (_, searchController) =>
            StatefulBuilder(builder: (context, update) {
          final strings = shellStrings(context);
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

          final feedFlags = [
            FeedRefreshSettings.autoRefreshOnColdStart,
            RepostGroupingSettings.enabled,
            FeedActionsSettings.enabled,
            IpLocationSettings.enabled,
          ];
          final videoFlags = [
            VideoPlaybackSettings.autoPlayVideo,
            VideoPlaybackSettings.muteVideo,
            VideoPlaybackSettings.muteLiveStream,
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
                settingsSearchField(
                    context, searchController, strings, (_) => update(() {})),
                ...settingsSections(strings, searchController.text, [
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
                          switchAccountRow(strings,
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
                              onTap: showAccount)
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
                        deviceSwitch(
                          strings.homeTopBarGlass,
                          HomeTopBarGlassSettings.enabled,
                          HomeTopBarGlassSettings.setEnabled,
                          icon: Icons.blur_on_rounded,
                        )
                      ),
                      if (readingText != null)
                        (
                          '${strings.settingsBodyTextSize} font text size 字号 字体 正文 ${strings.settingsFollowSystemTextSize} ${strings.readingTextSmall} ${strings.readingTextStandard} ${strings.readingTextLarge} ${strings.readingTextExtraLarge} XL system 跟随系统',
                          textSizeSettings(readingText)
                        ),
                      (
                        '${strings.settingsInterfaceLanguage} language 语言 界面语言',
                        languageSetting(context)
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
                              context, widget.boards[defaultPinnedFeed]!),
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
                                await saveSettings(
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
                                final value = await chooseSetting(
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
                              navigationOptions
                            ]),
                            builder: (_, __) {
                              final flags = [
                                for (final flag in feedFlags) flag.value,
                                identity.showMembership,
                                if (imageSettings != null)
                                  imageSettings.squareSingleImage,
                                navigationOptions.value
                                    .contains(NavigationOption.searchHotFeed),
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
                          timelineImageOptions(imageSettings)
                        ),
                      (
                        '${strings.settingsVideoPlaybackPreferences} video playback live photo live stream 视频 播放 实况 直播',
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
                        hapticsSetting()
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
                              : () => openSettingsPage(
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
                        deviceSwitch(
                          strings.settingsStripPhotoExif,
                          PhotoExifSettings.enabled,
                          PhotoExifSettings.setEnabled,
                          icon: Icons.no_photography_outlined,
                        )
                      ),
                      (
                        '${strings.settingsBackgroundBlur} 后台 模糊 多任务 隐私 blur privacy switcher recents',
                        deviceSwitch(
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
                              onTap: () => openSettingsPage(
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
                              await openBackup(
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
                          onTap: () => openSettingsPage(context,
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
                                          formatDisplayAppVersion(
                                              updater.release!.version))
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
                              onTap: () => confirmLogout(context))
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
}
