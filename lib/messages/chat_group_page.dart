import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_spans.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../profile/profile_navigation.dart';
import '../reading/cached_image.dart';
import '../ui/app_ui.dart';
import 'chat/chat_conversation_prefs.dart';
import 'chat_remote_api.dart';
import 'chat_group_composer.dart';

enum _MemberAction { remove, admin, transferOwner }

String _groupDisplayName(AppLocalizations strings, String name) =>
    switch (name.trim()) {
      '微博用户' => strings.weiboUser,
      '群聊' => strings.groupChat,
      _ => name,
    };

class ChatGroupPage extends StatefulWidget {
  const ChatGroupPage(
      {super.key,
      required this.api,
      required this.id,
      this.getJson,
      this.conversationPrefs});
  final Future<Map<String, dynamic>> Function(Uri)? getJson;
  final ChatConversationPrefs? conversationPrefs;
  final ChatRemoteApi api;
  final String id;
  @override
  State<ChatGroupPage> createState() => _ChatGroupPageState();
}

class _ChatGroupPageState extends State<ChatGroupPage> {
  late final ChatConversationPrefs _prefs =
      widget.conversationPrefs ?? ChatConversationPrefs(widget.api.uid);
  ChatGroupInfo? _info;
  bool _busy = false;
  Object? _error;
  @override
  void initState() {
    super.initState();
    _prefs.addListener(_prefsChanged);
    _prefs.load();
    _load();
  }

  void _prefsChanged() => setState(() {});

  @override
  void dispose() {
    _prefs.removeListener(_prefsChanged);
    if (widget.conversationPrefs == null) _prefs.dispose();
    super.dispose();
  }

  Future<void> _toggleMute(bool muted) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _prefs.setMuted(group: true, id: widget.id, muted: muted);
    } catch (_) {
      if (mounted)
        showAppToast(context, ui(context, Copy.unableToLoadPleaseTryAgainLater),
            tone: AppToastTone.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editDescription() async {
    final strings = AppLocalizations.of(context)!;
    final info = _info;
    if (info == null || !info.canManage || _busy) return;
    final initial = info.description?.trim() ?? '';
    var description = initial;
    final accepted = await showAppConfirmDialog(
      context,
      title: strings.chatGroupEditDescription,
      cancelLabel: strings.cancel,
      confirmLabel: strings.postVisibilityApply,
      content: _OwnedTextField(
        initialValue: initial,
        builder: (context, controller) => TextFormField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 5,
          maxLength: 200,
          decoration: InputDecoration(labelText: strings.chatGroupDescription),
          onChanged: (value) => description = value.trim(),
        ),
      ),
    );
    if (!mounted || !accepted || info != _info || description == initial)
      return;
    await _change(
        () => widget.api.updateGroupDescription(widget.id, description));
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
      content: _OwnedTextField(
          initialValue: initialName,
          builder: (dialogContext, controller) => TextFormField(
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (value) {
                  name = value.trim();
                  if (name.isNotEmpty) Navigator.of(dialogContext).pop(true);
                },
                controller: controller,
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
        if (info.role == ChatGroupRole.owner)
          AppSheetAction(
            value: _MemberAction.transferOwner,
            label: strings.chatGroupTransferOwner,
            icon: Icons.swap_horiz_rounded,
            destructive: true,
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
    final label = switch (action) {
      _MemberAction.remove => strings.chatGroupRemoveMember,
      _MemberAction.admin => adminLabel,
      _MemberAction.transferOwner => strings.chatGroupTransferOwner,
    };
    final name = _groupDisplayName(strings, member.name);
    final accepted = await showAppConfirmDialog(
      context,
      title: label,
      message: action == _MemberAction.transferOwner
          ? strings.chatGroupTransferOwnerConfirm(name)
          : name,
      cancelLabel: strings.cancel,
      confirmLabel: label,
      destructive: action != _MemberAction.admin,
    );
    if (!mounted || !accepted || _info != info) return;
    await _change(() => switch (action) {
          _MemberAction.remove => widget.api.removeMember(widget.id, member.id),
          _MemberAction.admin =>
            widget.api.setAdmin(widget.id, member.id, !member.isAdmin),
          _MemberAction.transferOwner =>
            widget.api.transferGroupOwner(widget.id, member.id),
        });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final info = _info;
    return Scaffold(
        appBar: AppPageBar(title: Text(strings.chatGroupInfo)),
        body: ListView(padding: appPagePadding(context), children: [
          if (_busy) const LinearProgressIndicator(),
          if (info != null) ...[
            AppSection(children: [
              AppRow(
                  leading: CachedAvatar(
                      url: info.avatar,
                      child: const Icon(Icons.group_outlined)),
                  title: _groupDisplayName(strings, info.name),
                  subtitle: info.canManage ? null : info.description),
              if (info.canManage)
                AppRow(
                    title: strings.chatGroupRename,
                    onTap: _busy ? null : _rename),
              if (info.canManage)
                AppRow(
                  title: strings.chatGroupEditDescription,
                  subtitle: info.description?.trim().isNotEmpty == true
                      ? info.description!
                      : strings.chatGroupDescriptionEmpty,
                  onTap: _busy ? null : _editDescription,
                ),
              AppSwitchRow(
                title: strings.chatMuteConversation,
                value: _prefs.isMutedByKey(group: true, id: widget.id),
                onChanged: _busy ? null : _toggleMute,
              ),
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
                    onTap: profileTap(context,
                        uid: member.id,
                        name: member.name,
                        avatar: member.avatar,
                        getJson: widget.getJson),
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

class _OwnedTextField extends StatefulWidget {
  const _OwnedTextField({required this.initialValue, required this.builder});

  final String initialValue;
  final Widget Function(BuildContext, EmojiSafeTextEditingController) builder;

  @override
  State<_OwnedTextField> createState() => _OwnedTextFieldState();
}

class _OwnedTextFieldState extends State<_OwnedTextField> {
  late final _controller =
      EmojiSafeTextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}
