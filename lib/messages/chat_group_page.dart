import 'package:material_ui/material_ui.dart';

import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import '../ui/app_ui.dart';
import 'chat_remote_api.dart';
import 'chat_group_composer.dart';

enum _MemberAction { remove, admin }

String _groupDisplayName(AppLocalizations strings, String name) =>
    switch (name.trim()) {
      '微博用户' => strings.weiboUser,
      '群聊' => strings.groupChat,
      _ => name,
    };

class ChatGroupPage extends StatefulWidget {
  const ChatGroupPage({super.key, required this.api, required this.id});
  final ChatRemoteApi api;
  final String id;
  @override
  State<ChatGroupPage> createState() => _ChatGroupPageState();
}

class _ChatGroupPageState extends State<ChatGroupPage> {
  ChatGroupInfo? _info;
  bool _busy = false;
  Object? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final info = await widget.api.groupInfo(widget.id);
      if (mounted) setState(() => _info = info);
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is ChatRemoteException
            ? error.messageKey
            : Copy.unableToLoadPleaseTryAgainLater);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change(Future<ChatGroupInfo> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await action();
      if (mounted) setState(() => _info = next);
    } catch (error) {
      if (mounted)
        setState(() => _error = error is ChatRemoteException
            ? error.messageKey
            : Copy.unableToLoadPleaseTryAgainLater);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename() async {
    final strings = AppLocalizations.of(context)!;
    var name = _info == null ? '' : _groupDisplayName(strings, _info!.name);
    final initialName = name;
    final accepted = await showAppConfirmDialog(
      context,
      title: strings.chatGroupRename,
      cancelLabel: strings.cancel,
      confirmLabel: strings.postVisibilityApply,
      content: Builder(
          builder: (dialogContext) => TextFormField(
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (value) {
                  name = value.trim();
                  if (name.isNotEmpty) Navigator.of(dialogContext).pop(true);
                },
                initialValue: name,
                autofocus: true,
                maxLength: 30,
                decoration: InputDecoration(labelText: strings.chatGroupName),
                onChanged: (value) => name = value.trim(),
              )),
    );
    if (!mounted || !accepted || name.isEmpty || name == initialName) return;
    await _change(() => widget.api.renameGroup(widget.id, name));
  }

  Future<void> _invite() async {
    final info = _info;
    if (info == null || _busy) return;
    final next = await Navigator.of(context).push<ChatGroupInfo>(
        MaterialPageRoute(
            builder: (_) => ChatGroupComposer(api: widget.api, group: info)));
    if (mounted && next != null) setState(() => _info = next);
  }

  Future<void> _leave() async {
    final strings = AppLocalizations.of(context)!;
    final accepted = await showAppConfirmDialog(
      context,
      title: strings.chatGroupLeave,
      message: strings.chatGroupLeaveConfirm,
      cancelLabel: strings.cancel,
      confirmLabel: strings.chatGroupLeave,
      destructive: true,
    );
    if (!mounted || !accepted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.leaveGroup(widget.id);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted)
        setState(() => _error = error is ChatRemoteException
            ? error.messageKey
            : Copy.unableToLoadPleaseTryAgainLater);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _memberMenu(ChatGroupInfo info, ChatGroupMember member) async {
    final strings = AppLocalizations.of(context)!;
    final adminLabel = member.isAdmin
        ? strings.chatGroupRemoveAdmin
        : strings.chatGroupMakeAdmin;
    final action = await showAppActionSheet<_MemberAction>(
      context,
      title: _groupDisplayName(strings, member.name),
      actions: [
        if (info.role == ChatGroupRole.owner)
          AppSheetAction(
            value: _MemberAction.admin,
            label: adminLabel,
            icon: Icons.admin_panel_settings_outlined,
          ),
        AppSheetAction(
          value: _MemberAction.remove,
          label: strings.chatGroupRemoveMember,
          icon: Icons.person_remove_outlined,
          destructive: true,
        ),
      ],
    );
    if (!mounted || action == null || _busy || _info != info) return;
    final remove = action == _MemberAction.remove;
    final label = remove ? strings.chatGroupRemoveMember : adminLabel;
    final accepted = await showAppConfirmDialog(
      context,
      title: label,
      message: _groupDisplayName(strings, member.name),
      cancelLabel: strings.cancel,
      confirmLabel: label,
      destructive: remove,
    );
    if (!mounted || !accepted || _info != info) return;
    await _change(() => remove
        ? widget.api.removeMember(widget.id, member.id)
        : widget.api.setAdmin(widget.id, member.id, !member.isAdmin));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final info = _info;
    return Scaffold(
        appBar: AppBar(title: Text(strings.chatGroupInfo)),
        body: ListView(padding: appPagePadding(context), children: [
          if (_busy) const LinearProgressIndicator(),
          if (info != null) ...[
            AppSection(children: [
              AppRow(
                  leading: CachedAvatar(
                      url: info.avatar,
                      child: const Icon(Icons.group_outlined)),
                  title: _groupDisplayName(strings, info.name),
                  subtitle: info.description),
              if (info.canManage)
                AppRow(
                    title: strings.chatGroupRename,
                    onTap: _busy ? null : _rename),
              if (info.canInvite)
                AppRow(
                    title: strings.chatInviteMembers,
                    trailing: const Icon(Icons.person_add_outlined),
                    onTap: _busy ? null : _invite),
            ]),
            const SizedBox(height: appSectionGap),
            AppSection(title: strings.chatGroupMembers, children: [
              for (final member in info.members)
                AppRow(
                    leading: CachedAvatar(
                        url: member.avatar,
                        child: const Icon(Icons.person_outline)),
                    titleWidget: UserName(name: member.name),
                    subtitle: member.id == info.owner
                        ? strings.chatGroupOwner
                        : member.isAdmin
                            ? strings.chatGroupAdmin
                            : null,
                    trailing: !_busy &&
                            info.canManage &&
                            member.id != info.owner &&
                            member.id != widget.api.uid &&
                            (info.role == ChatGroupRole.owner ||
                                !member.isAdmin)
                        ? IconButton(
                            tooltip: strings.moreOptions,
                            icon: const Icon(Icons.more_horiz),
                            onPressed: () => _memberMenu(info, member),
                          )
                        : null),
            ]),
            if (info.isMember && info.role != ChatGroupRole.owner) ...[
              const SizedBox(height: appSectionGap),
              AppSection(children: [
                AppRow(
                    destructive: true,
                    showChevron: false,
                    icon: Icons.logout,
                    title: strings.chatGroupLeave,
                    onTap: _busy ? null : _leave)
              ])
            ],
          ],
          if (_error case final error?)
            AppStateView(title: error, actions: [
              IconButton(
                  tooltip: strings.retry,
                  onPressed: _busy ? null : _load,
                  icon: const Icon(Icons.refresh))
            ]),
        ]));
  }
}
