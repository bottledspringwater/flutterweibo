import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../feed/home_boards.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../follow_groups.dart';

String followGroupLabel(BuildContext context, FollowGroup group) =>
    group.isDefault ? ui(context, group.board.label) : group.board.label;

class GroupAccountView extends StatefulWidget {
  const GroupAccountView({
    required this.groups,
    required this.uid,
    required this.title,
    required this.builder,
  });

  final FollowGroups groups;
  final String? uid;
  final String title;
  final Widget Function(FollowGroupsOwner) builder;

  @override
  State<GroupAccountView> createState() => _GroupAccountViewState();
}

class _GroupAccountViewState extends State<GroupAccountView> {
  bool _invalidated = false;

  @override
  void initState() {
    super.initState();
    widget.groups.addListener(_accountChanged);
  }

  void _accountChanged() {
    if (widget.groups.owner?.$1 != widget.uid) _invalidated = true;
    setState(() {});
  }

  @override
  void dispose() {
    widget.groups.removeListener(_accountChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final owner = widget.groups.owner;
    if (!_invalidated && owner != null && owner.$1 == widget.uid) {
      return widget.builder(owner);
    }
    return Scaffold(
      appBar: AppPageBar(title: SafeEmojiText(widget.title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            AppLocalizations.of(context)!.followGroupsAccountChanged,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
