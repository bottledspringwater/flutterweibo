import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_spans.dart';
import '../../identity/user_name.dart';
import '../../l10n/app_localizations.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../chat_remote_api.dart';

typedef ChatMentionChoice = ({String name, bool atAll});

Future<ChatMentionChoice?> showChatMentionPickerSheet(BuildContext context,
        {required Future<ChatGroupInfo?> Function() loadGroup,
        required AppLocalizations strings}) =>
    showAppBottomSheet<ChatMentionChoice>(context,
        title: strings.chatMentionMember,
        builder: (_) => _MentionPicker(loadGroup, strings));

class _MentionPicker extends StatefulWidget {
  const _MentionPicker(this.loadGroup, this.strings);
  final Future<ChatGroupInfo?> Function() loadGroup;
  final AppLocalizations strings;

  @override
  State<_MentionPicker> createState() => _MentionPickerState();
}

class _MentionPickerState extends State<_MentionPicker> {
  final search = EmojiSafeTextEditingController();
  late Future<ChatGroupInfo?> group = widget.loadGroup();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    return FutureBuilder<ChatGroupInfo?>(
      future: group,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
              padding: EdgeInsets.all(32), child: CircularProgressIndicator());
        }
        final info = snapshot.data;
        if (info == null) {
          return AppStateView(
              title: strings.chatGroupLoadFailed,
              onRetry: () => setState(() => group = widget.loadGroup()));
        }
        final query = search.text.trim().toLowerCase();
        final members = info.members
            .where((m) =>
                m.name.toLowerCase().contains(query) || m.id.contains(query))
            .toList();
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AppSearchField(
                  controller: search,
                  hintText: strings.chatSearchContacts,
                  showClear: true,
                  onChanged: (_) => setState(() {}))),
          if (info.canManage)
            AppRow(
                icon: Icons.alternate_email,
                title: '@${strings.chatMentionAll}',
                onTap: () => Navigator.pop(
                    context, (name: strings.chatMentionAll, atAll: true))),
          Flexible(
              child: members.isEmpty
                  ? AppStateView(title: strings.noResultsFound)
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: members.length,
                      itemBuilder: (context, index) {
                        final m = members[index];
                        return AppRow(
                            leading: CachedAvatar(url: m.avatar),
                            titleWidget: UserName(name: m.name),
                            onTap: () => Navigator.pop(
                                context, (name: m.name, atAll: false)));
                      })),
        ]);
      },
    );
  }
}
