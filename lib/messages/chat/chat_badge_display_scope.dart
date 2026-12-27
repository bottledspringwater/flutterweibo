import 'package:material_ui/material_ui.dart';

import '../notifications/notification_types.dart';

class ChatBadgeDisplayConfig {
  const ChatBadgeDisplayConfig({
    this.showDirectBadge = true,
    this.showGroupBadge = true,
    this.mutedStyle = MutedChatBadgeStyle.mutedGray,
  });

  final bool showDirectBadge, showGroupBadge;
  final MutedChatBadgeStyle mutedStyle;

  @override
  bool operator ==(Object other) =>
      other is ChatBadgeDisplayConfig &&
      showDirectBadge == other.showDirectBadge &&
      showGroupBadge == other.showGroupBadge &&
      mutedStyle == other.mutedStyle;

  @override
  int get hashCode => Object.hash(showDirectBadge, showGroupBadge, mutedStyle);
}

class ChatBadgeDisplayScope extends InheritedWidget {
  const ChatBadgeDisplayScope(
      {super.key, required this.config, required super.child});

  final ChatBadgeDisplayConfig config;

  static ChatBadgeDisplayConfig of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ChatBadgeDisplayScope>()
          ?.config ??
      const ChatBadgeDisplayConfig();

  @override
  bool updateShouldNotify(ChatBadgeDisplayScope oldWidget) =>
      config != oldWidget.config;
}
