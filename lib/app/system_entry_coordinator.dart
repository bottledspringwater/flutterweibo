import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../detail/original_post_draft.dart';
import '../feed/post_embed_cards.dart';
import '../l10n/app_localizations.dart';
import '../navigation/client_shell.dart';
import '../navigation/shell/client_shell_controller.dart';
import '../reading/offline_library_page.dart';
import '../ui/app_ui.dart';
import 'discovery_coordinator.dart';
import 'feed_probe_state.dart';
import 'home_actions_coordinator.dart';
import 'messages_coordinator.dart';

const _hosts = {
  'weibo.com',
  'www.weibo.com',
  'm.weibo.cn',
  'share.api.weibo.cn',
  'card.weibo.com'
};
final _links = RegExp(r'https?://[^\s<>"，。！？、【】（）]+', caseSensitive: false);
final _punctuation = RegExp(r'[.,!?;:)\]]+$');

Uri? _weiboUri(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !{'https', 'http'}.contains(uri.scheme) ||
      !_hosts.contains(uri.host) ||
      uri.userInfo.isNotEmpty) return null;
  return uri;
}

Uri? systemWeiboLink(String text) {
  for (final match in _links.allMatches(text)) {
    final uri = _weiboUri(match[0]!.replaceFirst(_punctuation, ''));
    if (uri != null) return uri;
  }
  return null;
}

String? systemShortcut(Map entry) {
  final uri = Uri.tryParse(entry['url']?.toString() ?? '');
  final id = entry['type'] == 'shortcut'
      ? entry['id']
      : uri?.scheme == 'flutterweibo' &&
              uri?.host == 'shortcut' &&
              uri!.pathSegments.length == 1
          ? uri.pathSegments.single
          : null;
  return id is String &&
          const {'compose', 'search', 'messages', 'saved'}.contains(id)
      ? id
      : null;
}

enum SystemShareAction { post, chat, link }

Future<SystemShareAction?> showSystemShareSheet(BuildContext context,
    {required bool hasLink}) {
  final s = AppLocalizations.of(context)!;
  return showAppBottomSheet<SystemShareAction>(context,
      title: s.systemShareTitle, builder: (context) {
    Widget tile(SystemShareAction action, IconData icon, String label) =>
        AppRow(
            key: ValueKey(action),
            icon: icon,
            title: label,
            showChevron: false,
            onTap: () => Navigator.pop(context, action));
    return SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
      tile(SystemShareAction.post, Icons.edit_outlined, s.systemShareToNewPost),
      tile(SystemShareAction.chat, Icons.chat_outlined, s.systemShareToChat),
      if (hasLink)
        tile(SystemShareAction.link, Icons.link, s.systemShareOpenWeiboLink),
    ]));
  });
}

Future<void> _cleanupSharedImportEntry(Map entry) async {
  final images = entry['images'];
  if (images is! Iterable) return;
  for (final path in images.whereType<String>()) {
    final image = File(path);
    if (image.parent.uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull !=
        'shared_imports') continue;
    try {
      await image.delete();
    } on FileSystemException {/* Cache already evicted. */}
  }
}

mixin SystemEntryCoordinator
    on
        FeedProbeState,
        DiscoveryCoordinator,
        MessagesCoordinator,
        HomeActionsCoordinator {
  static const _channel = MethodChannel('weibo/system_entry');
  final systemShellKey = GlobalKey<State<ClientShell>>();
  final _queue = Queue<Map>();
  bool _loading = true, _running = false;

  int _generation = 0;

  Future<void> startSystemEntries() async {
    final generation = ++_generation;
    _loading = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSystemEntry' && call.arguments is Map) {
        if (!mounted || generation != _generation) {
          await _cleanupSharedImportEntry(call.arguments as Map);
          return;
        }
        _queue.add(call.arguments as Map);
        resumeSystemEntries();
      }
    });
    try {
      final initial =
          await _channel.invokeListMethod<Object?>('consumeInitialEntries');
      if (initial == null) return;
      if (!mounted || generation != _generation) {
        await Future.wait(
            initial.whereType<Map>().map(_cleanupSharedImportEntry));
      } else {
        for (final entry in initial.reversed.whereType<Map>()) {
          _queue.addFirst(entry);
        }
      }
    } on MissingPluginException {
      // Host tests and platforms without a native bridge.
    } on PlatformException {
      // Live events may still arrive after a failed initial read.
    } finally {
      if (generation == _generation) {
        _loading = false;
        if (mounted) resumeSystemEntries();
      }
    }
  }

  void stopSystemEntries() {
    _channel.setMethodCallHandler(null);
    _generation++;
    _loading = true;
    for (final entry in _queue) {
      unawaited(_cleanupSharedImportEntry(entry));
    }
    _queue.clear();
  }

  bool get _ready =>
      mounted &&
      !_loading &&
      landingReady &&
      !restoring &&
      !changingSession &&
      !welcomeOpen &&
      !pendingWelcomeOnStartup;
  void resumeSystemEntries() {
    if (_queue.isEmpty || _running || !_ready) return;
    _running = true;
    unawaited(_drainEntries());
  }

  Future<void> _drainEntries() async {
    try {
      while (_queue.isNotEmpty && _ready) {
        await WidgetsBinding.instance.endOfFrame;
        if (!_ready) return;
        final entry = _queue.removeFirst();
        try {
          await _route(entry);
        } catch (_) {
          if (mounted)
            showAppToast(context, AppLocalizations.of(context)!.shareFailed,
                tone: AppToastTone.error);
        } finally {
          await _cleanupSharedImportEntry(entry);
        }
      }
    } finally {
      _running = false;
    }
  }

  void openSavedLibrary() {
    final store = widget.reading;
    final uid = store?.owner.value;
    if (store == null || uid == null) {
      showAppToast(context, AppLocalizations.of(context)!.logInToContinue);
      return;
    }
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => OfflineLibraryPage(
            store: store, uid: uid, api: detailApi, includeHistory: true)));
  }

  void _openLink(Uri uri) =>
      PostEmbedScope.of(context)?.onOpenWeb(context, uri);

  Future<void> _route(Map entry) async {
    switch (systemShortcut(entry)) {
      case 'compose':
        await openComposer();
        return;
      case 'search':
        // ClientShell exposes its controller on a private State class.
        final dynamic state = systemShellKey.currentState;
        final shell = state?.controller as ClientShellController?;
        if (shell != null) {
          shell.selectDestination(ShellPage.search);
        } else {
          openSearch('', true);
        }
        return;
      case 'messages':
        openShellMessages(null);
        return;
      case 'saved':
        openSavedLibrary();
        return;
    }
    if (entry['type'] == 'url') {
      final raw = entry['url']?.toString() ?? '';
      final uri = Uri.tryParse(raw);
      final target = _weiboUri(uri?.scheme == 'flutterweibo'
          ? uri?.queryParameters['url'] ?? ''
          : raw);
      if (target != null) _openLink(target);
    } else if (entry['type'] == 'share') {
      await _share(entry);
    }
  }

  Future<void> _share(Map entry) async {
    final text = entry['text']?.toString() ?? '';
    final images = (entry['images'] as List? ?? const [])
        .whereType<String>()
        .take(OriginalPostDraft.maxPhotos)
        .map(File.new)
        .toList();
    if (text.trim().isEmpty && images.isEmpty) return;
    final link = systemWeiboLink(text);
    final owner = draftOwner;
    final generation = mobileSession.generation;
    bool current() =>
        _ready && owner == draftOwner && generation == mobileSession.generation;
    final action = await showSystemShareSheet(context, hasLink: link != null);
    if (!current()) return;
    switch (action) {
      case SystemShareAction.link:
        if (link != null) _openLink(link);
      case SystemShareAction.post:
        // DraftsBox stages each imported file as an XFile and validates its contents.
        final draft = await draftsBox.save(owner,
            kind: DraftKind.post,
            content: OriginalPostDraft(text: text, photos: images));
        if (current()) await openComposer(entry: draft);
      case SystemShareAction.chat:
        if (images.isEmpty) {
          await shareToChat(context, text);
          return;
        }
        final index = images.length == 1 && text.trim().isEmpty
            ? 0
            : await _pickChatItem(text, images);
        if (!current() || index == null) return;
        if (index < 0) {
          await shareToChat(context, text);
        } else {
          await sharePhotoToChat(context, images[index]);
        }
      case null:
        return;
    }
  }

  Future<int?> _pickChatItem(String text, List<File> images) =>
      showAppBottomSheet<int>(context,
          title: AppLocalizations.of(context)!.systemShareToChat,
          builder: (context) => ListView(shrinkWrap: true, children: [
                if (text.trim().isNotEmpty)
                  AppRow(
                      titleWidget: Text(text,
                          maxLines: 3, overflow: TextOverflow.ellipsis),
                      showChevron: false,
                      onTap: () => Navigator.pop(context, -1)),
                for (var i = 0; i < images.length; i++)
                  AppRow(
                      leading: Image.file(images[i],
                          width: 48,
                          height: 48,
                          cacheWidth: 144,
                          fit: BoxFit.cover),
                      title: '${i + 1} / ${images.length}',
                      showChevron: false,
                      onTap: () => Navigator.pop(context, i))
              ]));
}
