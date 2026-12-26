import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import 'follow_groups.dart';
import 'groups_page/follow_group_errors.dart';

export 'groups_page/add_group_members_sheet.dart' show showAddGroupMembersSheet;
export 'groups_page/follow_group_errors.dart' show followGroupErrorMessage;

/// Prompts for a custom follow-group name (1..8 characters) and visibility.
Future<({String name, bool isPublic})?> showFollowGroupNameDialog(
  BuildContext context, {
  String? initialName,
  bool initialPublic = false,
  required bool editing,
}) =>
    showAppDialog<({String name, bool isPublic})>(
      context,
      builder: (_) => _FollowGroupNameDialog(
        initialName: initialName,
        initialPublic: initialPublic,
        editing: editing,
      ),
    );

class _FollowGroupNameDialog extends StatefulWidget {
  const _FollowGroupNameDialog({
    this.initialName,
    required this.initialPublic,
    required this.editing,
  });

  final String? initialName;
  final bool initialPublic;
  final bool editing;

  @override
  State<_FollowGroupNameDialog> createState() => _FollowGroupNameDialogState();
}

class _FollowGroupNameDialogState extends State<_FollowGroupNameDialog> {
  late final _controller =
      EmojiSafeTextEditingController(text: widget.initialName ?? '');
  late bool _isPublic = widget.initialPublic;
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _validate(BuildContext context, String raw) {
    final strings = AppLocalizations.of(context)!;
    return switch (followGroupNameError(raw)) {
      null => null,
      FollowGroupNameError.empty => strings.followGroupsNameEmpty,
      FollowGroupNameError.tooLong => strings.followGroupsNameTooLong,
    };
  }

  void _submit() {
    final error = _validate(context, _controller.text);
    if (error != null) {
      setState(() => _errorText = error);
      return;
    }
    Navigator.of(context).pop((
      name: _controller.text.trim(),
      isPublic: _isPublic,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    return AppDialog(
      title: Text(widget.editing
          ? strings.followGroupsRename
          : strings.followGroupsCreate),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 8,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            textInputAction: TextInputAction.done,
            onChanged: (value) {
              if (_errorText != null ||
                  followGroupNameError(value) == FollowGroupNameError.tooLong) {
                setState(() => _errorText = _validate(context, value));
              }
            },
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: strings.followGroupsNameLabel,
              hintText: strings.followGroupsNameHint,
              errorText: _errorText,
            ),
          ),
          const SizedBox(height: 8),
          AppSwitchRow(
            padding: EdgeInsets.zero,
            value: _isPublic,
            onChanged: (value) => setState(() => _isPublic = value),
            title: strings.followGroupsPublicToggle,
            subtitle: strings.followGroupsPublicHint,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(foregroundColor: colors.onSurfaceVariant),
          child: Text(ui(context, Copy.cancel)),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(strings.saveChanges),
        ),
      ],
    );
  }
}

/// Presents a bottom sheet to assign [targetUid] to custom groups and close-friends.
Future<({Set<String> memberListIds, bool? specialFollow, bool changed})?>
    showUserFollowGroupsSheet(
  BuildContext context, {
  required FollowGroups groups,
  required FollowGroupsOwner owner,
  required String targetUid,
  required String targetName,
}) async {
  // Membership committed by the sheet before a later step failed (e.g. groups
  // saved but special-follow failed). Reported even when the sheet is
  // dismissed so callers never keep stale membership.
  ({Set<String> memberListIds, bool? specialFollow, bool changed})? committed;
  final result = await showAppBottomSheet<
      ({Set<String> memberListIds, bool? specialFollow, bool changed})>(
    context,
    title: AppLocalizations.of(context)!.followGroupsSetGroup,
    subtitle: targetName,
    builder: (_) => _UserFollowGroupsSheet(
      groups: groups,
      owner: owner,
      targetUid: targetUid,
      onCommitted: (value) => committed = value,
    ),
  );
  if (result == null) return committed;
  if (result.changed && context.mounted) {
    showAppToast(
      context,
      AppLocalizations.of(context)!.followGroupsSaved,
      tone: AppToastTone.success,
    );
  }
  return result;
}

class _UserFollowGroupsSheet extends StatefulWidget {
  const _UserFollowGroupsSheet({
    required this.groups,
    required this.owner,
    required this.targetUid,
    this.onCommitted,
  });

  final FollowGroups groups;
  final FollowGroupsOwner owner;
  final String targetUid;
  final ValueChanged<
          ({Set<String> memberListIds, bool? specialFollow, bool changed})>?
      onCommitted;

  @override
  State<_UserFollowGroupsSheet> createState() => _UserFollowGroupsSheetState();
}

class _UserFollowGroupsSheetState extends State<_UserFollowGroupsSheet> {
  List<EditableFollowGroup> _groups = [];
  Set<String> _initialIds = {};
  Set<String> _selectedIds = {};
  bool? _initialSpecial;
  bool? _specialFollow;
  bool _loading = true;
  bool _saving = false;
  Object? _loadError;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _inlineError = null;
    });
    try {
      final state =
          await widget.groups.loadUserGroups(widget.owner, widget.targetUid);
      if (!mounted) return;
      setState(() {
        _groups = List<EditableFollowGroup>.of(state.groups);
        _initialIds = Set<String>.of(state.memberListIds);
        _selectedIds = Set<String>.of(state.memberListIds);
        _initialSpecial = state.isSpecialFollow;
        _specialFollow = state.isSpecialFollow;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _loadError = error);
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _createGroup() async {
    if (_saving) return;
    final input = await showFollowGroupNameDialog(context, editing: false);
    if (input == null || !mounted) return;
    setState(() {
      _saving = true;
      _inlineError = null;
    });
    try {
      final created = await widget.groups.createGroup(
        widget.owner,
        input.name,
        isPublic: input.isPublic,
      );
      if (!mounted) return;
      setState(() {
        if (!_groups.any((g) => g.listId == created.listId)) {
          _groups = [..._groups, created];
        }
        _selectedIds.add(created.listId);
      });
    } catch (error) {
      if (mounted) {
        setState(() => _inlineError = followGroupErrorMessage(context, error));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  bool get _hasChanges =>
      !_sameSet(_selectedIds, _initialIds) ||
      (_specialFollow != null &&
          _initialSpecial != null &&
          _specialFollow != _initialSpecial);

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.every(b.contains);

  Future<void> _save() async {
    if (_saving || _loading) return;
    final groupsChanged = !_sameSet(_selectedIds, _initialIds);
    final specialChanged = _specialFollow != null &&
        _initialSpecial != null &&
        _specialFollow != _initialSpecial;
    if (!groupsChanged && !specialChanged) {
      Navigator.of(context).pop((
        memberListIds: Set<String>.unmodifiable(_selectedIds),
        specialFollow: _specialFollow,
        changed: false,
      ));
      return;
    }
    setState(() {
      _saving = true;
      _inlineError = null;
    });
    try {
      if (groupsChanged) {
        await widget.groups.setUserGroups(
          widget.owner,
          uids: [widget.targetUid],
          listIds: _selectedIds.toList(),
          originListIds: _initialIds.toList(),
        );
        _initialIds = Set<String>.of(_selectedIds);
        widget.onCommitted?.call((
          memberListIds: Set<String>.unmodifiable(_initialIds),
          specialFollow: _initialSpecial,
          changed: true,
        ));
      }
      if (specialChanged) {
        await widget.groups.setSpecialFollow(
          widget.owner,
          widget.targetUid,
          _specialFollow!,
        );
        _initialSpecial = _specialFollow;
        widget.onCommitted?.call((
          memberListIds: Set<String>.unmodifiable(_initialIds),
          specialFollow: _initialSpecial,
          changed: true,
        ));
      }
      if (!mounted) return;
      Navigator.of(context).pop((
        memberListIds: Set<String>.unmodifiable(_selectedIds),
        specialFollow: _specialFollow,
        changed: true,
      ));
    } catch (error) {
      if (mounted) {
        setState(() => _inlineError = followGroupErrorMessage(context, error));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_inlineError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: AppInlineBanner(
                  message: _inlineError!, tone: AppInlineBannerTone.error),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_loadError != null)
            AppStateView(
                title: followGroupErrorMessage(context, _loadError!),
                onRetry: _load)
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  if (_specialFollow != null &&
                      widget.groups.canEditSpecialFollow)
                    AppSwitchRow(
                      key: const ValueKey('follow-group-special-toggle'),
                      value: _specialFollow!,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _specialFollow = v),
                      icon: Icons.star_outline_rounded,
                      title: strings.followGroupsSpecialFollow,
                    ),
                  if (_specialFollow != null &&
                      widget.groups.canEditSpecialFollow)
                    const Divider(height: 1),
                  if (_groups.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 24),
                      child: Text(
                        strings.followGroupsNoCustomYet,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                      ),
                    ),
                  for (final group in _groups)
                    AppCheckboxRow(
                      key: ValueKey('follow-group-check-${group.listId}'),
                      value: _selectedIds.contains(group.listId),
                      onChanged: _saving
                          ? null
                          : (checked) {
                              setState(() {
                                if (checked) {
                                  _selectedIds.add(group.listId);
                                } else {
                                  _selectedIds.remove(group.listId);
                                }
                              });
                            },
                      controlAffinity: ListTileControlAffinity.leading,
                      titleWidget: Row(
                        children: [
                          Flexible(
                            child: SafeEmojiText(
                              group.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (group.isPublic) ...[
                            const SizedBox(width: 8),
                            AppBadge(label: strings.followGroupsPublicBadge),
                          ],
                        ],
                      ),
                      secondary: group.memberCount != null
                          ? Text(
                              '${group.memberCount}',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            )
                          : null,
                    ),
                ],
              ),
            ),
          if (!_loading && _loadError == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [
                  TextButton.icon(
                    key: const ValueKey('follow-group-sheet-create'),
                    onPressed: _saving ? null : _createGroup,
                    icon: const Icon(Icons.add),
                    label: Text(strings.followGroupsCreate),
                  ),
                  const Spacer(),
                  FilledButton(
                    key: const ValueKey('follow-group-sheet-save'),
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            _hasChanges
                                ? strings.saveChanges
                                : strings.homeBoardsDone,
                          ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
