import 'package:material_ui/material_ui.dart';
import '../emoji/safe_emoji_text.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import 'chat_remote_api.dart';
import '../ui/app_ui.dart';

typedef ChatGroupComposeResult = ({
  ChatGroupInfo? group,
  ChatGroupMember? directMember
});

class ChatGroupComposer extends StatefulWidget {
  const ChatGroupComposer(
      {super.key,
      required this.api,
      this.group,
      this.allowSingleDirectChat = false});
  final bool allowSingleDirectChat;

  static Future<ChatGroupComposeResult?> openComposer(
      BuildContext context, ChatRemoteApi api) async {
    final result =
        await Navigator.of(context).push<Object?>(MaterialPageRoute<Object?>(
      builder: (_) => ChatGroupComposer(api: api, allowSingleDirectChat: true),
    ));
    return switch (result) {
      ChatGroupMember member => (group: null, directMember: member),
      ChatGroupInfo group => (group: group, directMember: null),
      _ => null,
    };
  }

  final ChatRemoteApi api;
  final ChatGroupInfo? group;
  @override
  State<ChatGroupComposer> createState() => _ChatGroupComposerState();
}

class _ChatGroupComposerState extends State<ChatGroupComposer> {
  final _search = EmojiSafeTextEditingController();
  final _name = EmojiSafeTextEditingController();
  final _selected = <String>{};
  List<ChatGroupMember> _friends = [];
  String _query = '';
  bool _loading = true, _sending = false;
  Object? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final members = await widget.api.bilateralFriends();
      if (!mounted) return;
      final existing =
          widget.group?.members.map((m) => m.id).toSet() ?? <String>{};
      setState(() =>
          _friends = members.where((m) => !existing.contains(m.id)).toList());
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is ChatRemoteException
            ? error.messageKey
            : Copy.unableToLoadPleaseTryAgainLater);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool get _nameValid =>
      _name.text.trim().isNotEmpty &&
      _name.text
              .trim()
              .runes
              .fold<int>(0, (count, char) => count + (char <= 255 ? 1 : 2)) <=
          30;
  bool get _newChat => widget.group == null && widget.allowSingleDirectChat;
  bool get _direct => _newChat && _selected.length == 1;
  bool get _canSubmit =>
      !_loading &&
      !_sending &&
      _selected.isNotEmpty &&
      (widget.group != null ||
          _direct ||
          (_selected.length >= 2 && _nameValid));

  Future<void> _submit() async {
    if (!_canSubmit) return;
    if (_direct) {
      Navigator.pop(
          context, _friends.firstWhere((m) => m.id == _selected.single));
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final ChatGroupInfo info;
      if (widget.group == null) {
        info =
            await widget.api.createGroup(_name.text.trim(), _selected.toList());
      } else {
        final result = await widget.api
            .inviteMembers(widget.group!.id, _selected.toList());
        info = result.info;
        if (mounted && result.pendingIds.isNotEmpty)
          showAppToast(context, AppLocalizations.of(context)!.chatInvitePending,
              tone: AppToastTone.neutral);
      }
      if (mounted) Navigator.pop(context, info);
    } catch (error) {
      if (mounted)
        setState(() => _error = error is ChatRemoteException
            ? error.messageKey
            : Copy.unableToLoadPleaseTryAgainLater);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final title = _newChat && _selected.length < 2
        ? strings.chatStartNew
        : widget.group == null
            ? strings.chatCreateGroup
            : strings.chatInviteMembers;
    final friends = _friends
        .where((m) => m.name.toLowerCase().contains(_query) || m.id == _query);
    return Scaffold(
        appBar: AppPageBar(title: Text(title), actions: [
          IconButton(
              tooltip: _direct ? strings.chatStartConversation : title,
              onPressed: _canSubmit ? _submit : null,
              icon: _sending
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.check)),
        ]),
        body: Column(children: [
          if (widget.group == null && (!_newChat || _selected.length >= 2))
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                    controller: _name,
                    textInputAction: TextInputAction.next,
                    enabled: !_sending,
                    maxLength: 30,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                        labelText: strings.chatGroupName,
                        errorText: _name.text.isNotEmpty && !_nameValid
                            ? strings.chatGroupNameInvalid
                            : null))),
          Padding(
              key: const ValueKey('chat-composer-search'),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: AppSearchField(
                  controller: _search,
                  enabled: !_sending,
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                  hintText: strings.chatSearchContacts,
                  clearTooltip: strings.chatClearSearch)),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
              child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                if (_error case final error?)
                  AppStateView(
                      padding: const EdgeInsets.all(12),
                      title: error,
                      actions: [
                        IconButton(
                            tooltip: strings.retry,
                            onPressed: _loading || _sending ? null : _load,
                            icon: const Icon(Icons.refresh))
                      ]),
                for (final member in friends)
                  Semantics(
                    checked: _selected.contains(member.id),
                    child: AppRow(
                      padding: const EdgeInsets.symmetric(
                          horizontal: appPageGutter, vertical: 8),
                      onTap: _sending
                          ? null
                          : () => setState(() {
                                if (!_selected.remove(member.id))
                                  _selected.add(member.id);
                              }),
                      leading: CachedAvatar(
                          url: member.avatar,
                          child: const Icon(Icons.person_outline)),
                      titleWidget: UserName(name: member.name),
                      trailing: Icon(_selected.contains(member.id)
                          ? Icons.check_box
                          : Icons.check_box_outline_blank),
                    ),
                  ),
                if (!_loading && _error == null && friends.isEmpty)
                  AppStateView(title: strings.chatSearchNoMatches),
              ])),
        ]));
  }
}
