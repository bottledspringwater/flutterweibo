import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import '../widgets/auto_pagination.dart';
import 'account_library_api.dart';
import 'favorite_tags_controller.dart';
import 'feed_controller.dart';
import 'feed_data.dart';

enum _View { manage, actions, chooseBookmark, rename, delete, assign }

class _DuplicateTag implements Exception {
  const _DuplicateTag();
}

class FavoriteTagEditor extends StatefulWidget {
  const FavoriteTagEditor({
    super.key,
    required this.catalog,
    required this.onWritten,
    this.post,
  });

  final FavoriteTagsController catalog;
  final void Function(String? replacedId, List<FavoriteTag> confirmed)
      onWritten;
  final WeiboPost? post;

  @override
  State<FavoriteTagEditor> createState() => _FavoriteTagEditorState();
}

class _FavoriteTagEditorState extends State<FavoriteTagEditor> {
  final _name = EmojiSafeTextEditingController();
  final _selected = <String, FavoriteTag>{};
  late final _catalog = widget.catalog;
  late _View _view = widget.post == null ? _View.manage : _View.assign;
  FeedController? _bookmarks;
  FavoriteTag? _tag;
  WeiboPost? _post;
  String? _error;
  bool _saving = false;
  bool _needsRefresh = false;

  bool get _canEdit => !_saving && !_needsRefresh;
  bool get _creating => widget.post == null && _view == _View.assign;
  AppLocalizations get _strings => AppLocalizations.of(context)!;

  @override
  void initState() {
    super.initState();
    if (!_catalog.attempted) unawaited(_catalog.refresh());
    if (widget.post case final post?) _selectPost(post);
  }

  @override
  void dispose() {
    _bookmarks?.dispose();
    _name.dispose();
    super.dispose();
  }

  void _selectPost(WeiboPost post) {
    _post = post;
    _selected
      ..clear()
      ..addEntries((post.favoriteTags ?? const <FavoriteTag>[])
          .map((tag) => MapEntry(tag.id, tag)));
  }

  void _go(_View view) {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _view = view;
    });
  }

  void _chooseBookmark() {
    _bookmarks ??= FeedController(
      load: (cursor) =>
          _catalog.api.fetch(AccountLibraryTab.favorites, _catalog.uid, cursor),
    );
    unawaited(_bookmarks!.refresh());
    _go(_View.chooseBookmark);
  }

  void _back() {
    switch (_view) {
      case _View.actions || _View.chooseBookmark:
        _go(_View.manage);
      case _View.rename || _View.delete:
        _go(_View.actions);
      case _View.assign when _creating:
        _go(_View.chooseBookmark);
      case _View.manage || _View.assign:
        Navigator.of(context).pop();
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _error = message);
    showAppToast(context, message, tone: AppToastTone.error);
  }

  String? _validate(String value) => switch (favoriteTagNameError(value)) {
        FavoriteTagNameError.empty => _strings.favoriteTagNameRequired,
        FavoriteTagNameError.tooLong => _strings.favoriteTagNameTooLong,
        FavoriteTagNameError.characters => _strings.favoriteTagNameCharacters,
        null => null,
      };

  void _toggle(FavoriteTag tag) {
    if (!_selected.containsKey(tag.id) && _selected.length >= 2) {
      _showError(_strings.favoriteTagLimit);
      return;
    }
    setState(() {
      _error = null;
      if (_selected.remove(tag.id) == null) _selected[tag.id] = tag;
    });
  }

  Future<void> _submit() async {
    if (!_canEdit) return;
    final view = _view, tag = _tag, post = _post;
    final name = _name.text.trim();
    final nameNeeded = view == _View.rename || _creating;
    final checkName = nameNeeded || view == _View.assign && name.isNotEmpty;
    if ((checkName ? _validate(name) : null) case final String error) {
      _showError(error);
      return;
    }
    if (view == _View.assign && _selected.length + (name.isEmpty ? 0 : 1) > 2) {
      _showError(_strings.favoriteTagLimit);
      return;
    }

    final api = _catalog.api, uid = _catalog.uid;
    final onWritten = widget.onWritten;
    final generation = api.generation?.call();
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final changed = await _catalog.write(() async {
        if (checkName &&
            await _catalog.nameExists(name,
                exceptId: view == _View.rename ? tag?.id : null)) {
          throw const _DuplicateTag();
        }
        if (!mounted || ModalRoute.of(context)?.isCurrent == false)
          return false;
        if (generation != api.generation?.call()) {
          throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck);
        }
        switch (view) {
          case _View.rename:
            final id = await api.renameTag(uid, tag!.id, name);
            onWritten(tag.id, [
              FavoriteTag(id: id, name: name, count: tag.count),
            ]);
          case _View.delete:
            unawaited(AppHaptics.heavy(context));
            await api.deleteTag(uid, tag!.id);
            onWritten(tag.id, const []);
          case _View.assign:
            final names = [
              for (final tag in _selected.values) tag.name,
              if (name.isNotEmpty) name,
            ];
            final confirmed = await api.updatePostTags(uid, post!.id, names);
            onWritten(null, confirmed);
          default:
            return false;
        }
        return true;
      });
      if (!mounted || !changed || ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      if (widget.post == null) {
        _bookmarks?.reset();
        _go(_View.manage);
      } else {
        Navigator.of(context).pop();
      }
    } on _DuplicateTag {
      if (mounted) _showError(_strings.favoriteTagDuplicate);
    } on FeedException catch (error) {
      if (error.displayMessage == Copy.unableToConfirmTheResultRefreshBefore ||
          error.displayMessage == Copy.yourLoginHasChangedRefreshToCheck ||
          error.displayMessage == Copy.yourLoginHasChangedRefreshToCheck2) {
        onWritten(null, const []);
        if (!mounted) return;
        _needsRefresh = true;
        _showError(ui(context, error.displayMessage));
      } else if (mounted) {
        _showError(error.needsSession
            ? ui(context, error.displayMessage)
            : _strings.favoriteTagWriteFailed);
      }
    } catch (_) {
      if (mounted) _showError(_strings.favoriteTagWriteFailed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _section(List<Widget> children) => Padding(
        padding: const EdgeInsets.fromLTRB(appPageGutter, 0, appPageGutter, 6),
        child: AppSection(children: children),
      );

  Widget _nameField(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(appPageGutter, 4, appPageGutter, 12),
        child: AppTextField(
          controller: _name,
          label: label,
          enabled: _canEdit,
          onSubmitted: (_) => _submit(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
      );

  Widget _catalogList() {
    final assigning = _view == _View.assign;
    return AnimatedBuilder(
      animation: _catalog,
      builder: (context, _) {
        final rows = [
          if (assigning)
            for (final tag in _selected.values)
              if (!_catalog.tags.any((item) => item.id == tag.id)) tag,
          ..._catalog.tags,
        ];
        return AutoPagination(
          key: ValueKey(_view),
          enabled: _canEdit &&
              !_catalog.loading &&
              _catalog.error == null &&
              _catalog.hasMore,
          progress: (_catalog.uid, _catalog.next?.parameters['page']),
          onLoadMore: _catalog.loadMore,
          child: ListView.builder(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            key: PageStorageKey(_view),
            itemCount: rows.length + 2,
            itemBuilder: (context, index) {
              if (index == 0) {
                return assigning
                    ? _nameField(_strings.favoriteTagCreate)
                    : _section([
                        AppRow(
                          key: const ValueKey('create-favorite-tag'),
                          title: _strings.favoriteTagCreate,
                          icon: Icons.add,
                          onTap: _canEdit ? _chooseBookmark : null,
                        ),
                      ]);
              }
              if (index == rows.length + 1) {
                return PaginationFooter(
                  loading: _catalog.loading,
                  hasMore: _catalog.hasMore,
                  error: _catalog.error?.displayMessage,
                  onLoadMore: _catalog.loadMore,
                  onRetry: _catalog.retry,
                  showEnd: false,
                );
              }
              final tag = rows[index - 1];
              return assigning
                  ? _section([
                      AppCheckboxRow(
                        key: ValueKey('assign-favorite-tag-${tag.id}'),
                        title: tag.name,
                        value: _selected.containsKey(tag.id),
                        onChanged: _canEdit ? (_) => _toggle(tag) : null,
                      ),
                    ])
                  : _section([
                      AppRow(
                        key: ValueKey('manage-favorite-tag-${tag.id}'),
                        title: tag.name,
                        value: tag.count?.toString(),
                        onTap: _canEdit
                            ? () {
                                _tag = tag;
                                _go(_View.actions);
                              }
                            : null,
                      ),
                    ]);
            },
          ),
        );
      },
    );
  }

  Widget _bookmarkList() {
    final bookmarks = _bookmarks!;
    return AnimatedBuilder(
      animation: bookmarks,
      builder: (context, _) => AutoPagination(
        enabled:
            !bookmarks.loading && bookmarks.error == null && bookmarks.hasMore,
        progress: (_catalog.uid, bookmarks.nextCursor?.parameters['page']),
        onLoadMore: bookmarks.loadMore,
        child: ListView.builder(
          key: const PageStorageKey(_View.chooseBookmark),
          itemCount: bookmarks.posts.length + 1,
          itemBuilder: (context, index) {
            if (index == bookmarks.posts.length) {
              return Column(children: [
                if (!bookmarks.loading &&
                    bookmarks.error == null &&
                    bookmarks.posts.isEmpty)
                  const UiText(Copy.noBookmarksYet),
                PaginationFooter(
                  loading: bookmarks.loading,
                  hasMore: bookmarks.hasMore,
                  error: bookmarks.error?.displayMessage,
                  onLoadMore: bookmarks.loadMore,
                  onRetry: bookmarks.retry,
                  showEnd: false,
                ),
              ]);
            }
            final post = bookmarks.posts[index];
            final preview = post.text.trim().split('\n').first.characters;
            final title = preview.length > 80
                ? '${preview.take(80)}…'
                : preview.toString();
            return _section([
              AppRow(
                key: ValueKey('favorite-tag-post-${post.id}'),
                title: title.isEmpty ? post.author : title,
                icon: Icons.bookmark_outline,
                onTap: () {
                  if (post.favoriteTags == null) {
                    _showError(_strings.favoriteTagAssignmentUnavailable);
                    return;
                  }
                  _selectPost(post);
                  _name.clear();
                  _go(_View.assign);
                },
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _actions() => _section([
        AppRow(
          key: const ValueKey('rename-favorite-tag'),
          title: _strings.favoriteTagRename,
          icon: Icons.edit_outlined,
          onTap: () {
            _name.text = _tag!.name;
            _go(_View.rename);
          },
        ),
        AppRow(
          key: const ValueKey('delete-favorite-tag'),
          title: _strings.favoriteTagDelete,
          icon: Icons.delete_outline,
          destructive: true,
          onTap: () => _go(_View.delete),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final theme = Theme.of(context);
    final title = switch (_view) {
      _View.manage => strings.manageFavoriteTags,
      _View.actions => _tag!.name,
      _View.chooseBookmark => strings.favoriteTagChooseBookmark,
      _View.rename => strings.favoriteTagRename,
      _View.delete => strings.favoriteTagDelete,
      _View.assign =>
        _creating ? strings.favoriteTagCreate : strings.editFavoriteTags,
    };
    final editor = switch (_view) {
      _View.manage || _View.assign => _catalogList(),
      _View.chooseBookmark => _bookmarkList(),
      _View.actions => ListView(shrinkWrap: true, children: [_actions()]),
      _View.rename => ListView(
          shrinkWrap: true, children: [_nameField(strings.favoriteTagName)]),
      _View.delete => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(appPageGutter),
            children: [
              SafeEmojiText(_tag!.name, style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(strings.favoriteTagDeleteEffect),
            ]),
    };
    final canSave = _view == _View.assign || _view == _View.rename;
    final delete = _view == _View.delete;
    final paged = _view == _View.manage ||
        _view == _View.chooseBookmark ||
        _view == _View.assign;
    final body = Column(
      mainAxisSize: paged ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding:
              const EdgeInsets.fromLTRB(appPageGutter, 0, appPageGutter, 8),
          child: Text(title, style: theme.textTheme.titleLarge),
        ),
        Flexible(fit: paged ? FlexFit.tight : FlexFit.loose, child: editor),
        if (_error case final message?)
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                  horizontal: appPageGutter, vertical: 4),
              child: Semantics(
                liveRegion: true,
                child: Text(message,
                    style: TextStyle(color: theme.colorScheme.error)),
              ),
            ),
          ),
        if (canSave || delete || _view != _View.manage)
          Padding(
            padding:
                const EdgeInsets.fromLTRB(appPageGutter, 4, appPageGutter, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              children: [
                AppPillButton(
                  label: Text(delete ? strings.cancel : strings.back),
                  onPressed: _saving ? null : _back,
                ),
                if (canSave)
                  AppPillButton(
                    key: const ValueKey('save-favorite-tags'),
                    label: Text(strings.saveChanges),
                    prominent: true,
                    onPressed: _canEdit ? _submit : null,
                  ),
                if (delete)
                  AppPillButton(
                      key: const ValueKey('confirm-delete-favorite-tag'),
                      label: Text(strings.favoriteTagDelete),
                      destructive: true,
                      onPressed: _canEdit ? _submit : null),
              ],
            ),
          ),
      ],
    );
    return paged
        ? SizedBox(height: MediaQuery.sizeOf(context).height * .72, child: body)
        : body;
  }
}
