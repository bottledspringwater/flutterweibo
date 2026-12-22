import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'page/profile_page_controller.dart';
import 'page/profile_reading_controller.dart';
import 'page/profile_tab_body.dart';
import 'profile_people_page.dart';

/// A tab on the signed-in user's own profile (the 「我的」 destination).
///
/// [posts] and [album] reuse the profile's native timeline and album section;
/// other tabs supply their own embedded page through [builder].
class ProfileSelfTab {
  const ProfileSelfTab({required this.id, required this.label, this.builder});
  static const posts = 'feed', album = 'album';
  final String id, label;
  final Widget Function(BuildContext context, bool active)? builder;
}

/// Opens a direct-message thread with a profile owner.
class ProfileDirectMessageScope extends InheritedWidget {
  const ProfileDirectMessageScope(
      {super.key, required this.onOpen, required super.child});
  final Future<void> Function(
      BuildContext context, String uid, String name, String? avatar) onOpen;

  static ProfileDirectMessageScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProfileDirectMessageScope>();

  @override
  bool updateShouldNotify(ProfileDirectMessageScope oldWidget) =>
      onOpen != oldWidget.onOpen;
}

class ProfilePage extends StatefulWidget {
  const ProfilePage(
      {super.key,
      required this.uid,
      required this.getJson,
      this.initialName,
      this.initialAvatar,
      this.onOpenPeople,
      this.selfTabs = const [],
      this.onSwitchAccount,
      this.onOpenSettings,
      this.onEditProfile,
      this.onFollowGroups,
      this.onOpenOfflineSaves,
      this.newFollowers = 0,
      this.scrollController,
      this.refreshRevision = 0,
      this.revisitRefreshInterval = const Duration(minutes: 3)});
  final String uid;
  final String? initialName, initialAvatar;
  final ValueChanged<ProfilePeopleKind>? onOpenPeople;
  final Future<Map<String, dynamic>> Function(Uri) getJson;

  /// Non-empty when embedded as the signed-in user's 「我的」 destination.
  final List<ProfileSelfTab> selfTabs;
  final VoidCallback? onSwitchAccount,
      onOpenSettings,
      onEditProfile,
      onFollowGroups,
      onOpenOfflineSaves;
  final int newFollowers;
  final ScrollController? scrollController;
  final int refreshRevision;
  final Duration revisitRefreshInterval;
  bool get embedded => selfTabs.isNotEmpty;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> with WidgetsBindingObserver {
  late final ProfilePageController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ProfilePageController(this)..addListener(_rebuild);
    WidgetsBinding.instance.addObserver(this);
    _controller.initState();
  }

  void _rebuild() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.didChangeDependencies();
  }

  @override
  void didUpdateWidget(ProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.didUpdateWidget(oldWidget);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _controller.didChangeAppLifecycleState(state);

  @override
  void deactivate() {
    _controller.deactivate();
    super.deactivate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_rebuild);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _controller.buildPage(context);
}
