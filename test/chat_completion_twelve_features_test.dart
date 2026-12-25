import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat/chat_conversation_prefs.dart';
import 'package:flutterweibo/messages/chat/chat_inbox_page.dart';
import 'package:flutterweibo/messages/chat/chat_message_tile.dart';
import 'package:flutterweibo/messages/chat/chat_thread_page.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_composer.dart';
import 'package:flutterweibo/messages/chat_draft_store.dart';
import 'package:flutterweibo/messages/chat_group_composer.dart';
import 'package:flutterweibo/messages/chat_group_page.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/sharing/chat_share_page.dart';
import 'package:flutterweibo/sharing/share_menu.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

const _dm = (
  id: '2',
  group: false,
  request: false,
  title: 'Alice',
  preview: 'Hello',
  unread: 0,
  avatar: null,
  ext: null
);
const _group = (
  id: '90',
  group: true,
  request: false,
  title: 'Team',
  preview: 'Brief',
  unread: 0,
  avatar: null,
  ext: null
);
const _hello = {
  'id': '501',
  'sender_id': '2',
  'sender_screen_name': 'Alice',
  'text': 'Hello'
};
const _update = '/webim/groupchat/update.json';
const _transfer = '/webim/groupchat/set_group_owner.json';
const _create = '/webim/groupchat/create.json';
final _s = lookupAppLocalizations(const Locale('en'));

typedef _Json = Map<String, dynamic>;

/// Both real API parsers run against the same simulated account.
class _Server {
  var owner = '1', summary = 'Original', name = 'Team', preview = 'Brief';
  var unread = 0, directUnread = 0;
  var acceptTransfer = true;
  final writes = <(String, Map<String, String>)>[];
  final reads = <(String, String)>[];
  final plainTexts = <String>[];
  List<_Json> messages = [_hello];
  final photos = <(String, String, String)>[];
  final replies = <(String, String, String, String, String)>[];
  final uploadGates = <Completer<void>>[];

  Future<_Json> mobile(Uri uri) async {
    if (uri.path == '/message/msglist') {
      return {
        'ok': 1,
        'data': {
          'maxPage': 1,
          'data': [
            {
              'scheme': '/message/chat?uid=2',
              'title': 'Alice',
              'text': 'Hello',
              'unread': directUnread
            },
            {
              'scheme': '/message/chat?gid=90',
              'title': 'Team',
              'text': preview,
              'unread': unread
            },
            {
              'scheme': '/message/chat?gid=91',
              'title': 'Other',
              'text': 'Notes',
              'unread': 3
            },
          ]
        }
      };
    }
    if (uri.path.endsWith('/list')) {
      final older = uri.queryParameters.keys.any((k) => k.startsWith('max_'));
      return {
        'ok': 1,
        'data': {'msgs': older ? [] : messages}
      };
    }
    return {'ok': 0};
  }

  late final api = ChatApi(
    uid: '1',
    getJson: mobile,
    sendText: (_, text) async => plainTexts.add(text),
    sendPhoto: (chat, file, text) async {
      photos.add((chat.id, file.path, text));
      if (uploadGates.isNotEmpty) await uploadGates[photos.length - 1].future;
    },
    sendFile: (_, __, ___, ____) async => fail('Unexpected unquoted file'),
    sendPhotoWithReply: (chat, file, text, id) async =>
        replies.add((chat.id, file.path, '', text, id)),
    sendFileWithReply: (chat, file, name, text, id) async =>
        replies.add((chat.id, file.path, name, text, id)),
  );

  late final remote = ChatRemoteApi(
      uid: '1',
      get: (path, args) async {
        switch (path) {
          case '/webim/query_group.json':
            reads.add((owner, summary));
            return {
              'id': '90',
              'name': name,
              'owner': owner,
              'summary': summary,
              'admins': [if (owner == '3') '1'],
              'member_count': 3,
              'member_infos': [
                {'uid': '2', 'screen_name': 'Alice'},
                {'uid': '3', 'screen_name': 'Bob'},
                {'uid': '1', 'screen_name': 'Me'},
              ]
            };
          case '/webim/groupchat/is_members.json':
            return {'90': true};
          case '/webim/query_bilateral_friends.json':
            return {
              'friends': [
                {'id': '2', 'name': 'Alice'},
                {'id': '3', 'name': 'Bob'}
              ]
            };
          case '/webim/groupchat/query_message.json':
            return {
              'messages': [
                {
                  'mid': 501,
                  'from_user': {'id': 2}
                }
              ]
            };
          case '/webim/2/direct_messages/conversation.json':
            return {'direct_messages': []};
          default:
            throw StateError(path);
        }
      },
      post: (path, args) async {
        writes.add((path, Map.of(args)));
        if (path == _update || path == _create) summary = args['summary']!;
        if (path == _create) name = args['name']!;
        if (path == _transfer && acceptTransfer) owner = args['new_owner']!;
        return {'result': true, 'id': path == _create ? '90' : '601'};
      });

  Widget thread(
          {ChatConversation chat = _group,
          ImagePicker? picker,
          ChatDraftStore? drafts}) =>
      ChatThread(
          api: api, chat: chat, remote: remote, picker: picker, drafts: drafts);
  Widget inbox({int revision = 0, ValueChanged<int>? observe}) => Scaffold(
      body: ChatInbox(
          api: api,
          remote: remote,
          syncRevision: revision,
          onGroupUnreadObserved: observe));
  Widget info([ChatConversationPrefs? prefs]) => ChatGroupPage(
      api: remote, id: '90', getJson: mobile, conversationPrefs: prefs);
}

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _label(String text) => find.text(text, findRichText: true);

extension on WidgetTester {
  // Bounded route transitions also work with active spinners and image loads.
  Future<void> frames() async {
    await pump();
    await pump(const Duration(milliseconds: 450));
    await pump();
    await pump(const Duration(milliseconds: 450));
    await pump();
  }

  Future<void> open(Widget home) async {
    await pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: home));
    await frames();
  }

  Future<void> choose(Finder target) async {
    await tap(target);
    await frames();
  }

  Future<void> menu(Finder target, String action) async {
    await longPress(target);
    await frames();
    await choose(find.text(action));
  }

  Future<void> profile(Finder target) async {
    await ensureVisible(target);
    await choose(target);
    final page = widget<ProfilePage>(find.byType(ProfilePage));
    expect(page.uid, '2');
    expect(page.initialName, 'Alice');
  }

  ChatMessageTile get tile =>
      widget<ChatMessageTile>(find.byType(ChatMessageTile));
  ChatComposer get composer => widget<ChatComposer>(find.byType(ChatComposer));
  ChatConversation get destination =>
      widget<ChatThread>(find.byType(ChatThread)).chat;
}

class _Picker extends ImagePicker {
  final sources = <ImageSource>[];
  final limits = <int?>[];
  @override
  Future<XFile?> pickImage(
      {required ImageSource source,
      double? maxWidth,
      double? maxHeight,
      int? imageQuality,
      CameraDevice preferredCameraDevice = CameraDevice.rear,
      bool requestFullMetadata = true}) async {
    sources.add(source);
    return null;
  }

  @override
  Future<List<XFile>> pickMultiImage(
      {double? maxWidth,
      double? maxHeight,
      int? imageQuality,
      int? limit,
      bool requestFullMetadata = true}) async {
    limits.add(limit);
    // Deliberately over-return to exercise the controller's independent cap.
    return List.generate(10, (i) => XFile('/gallery/$i.png'));
  }
}

class _Photo extends Fake implements File {
  _Photo(this.path);
  @override
  final String path;
  static final _png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
  @override
  Future<int> length() async => _png.length;
  @override
  Future<Uint8List> readAsBytes() async => _png;
}

class _Drafts extends Fake implements ChatDraftStore {
  @override
  Future<OriginalPostDraft> load() async => const OriginalPostDraft();
  @override
  Future<({File file, String name})?> loadFile() async => null;
  @override
  Future<File> savePhoto(XFile picked) async => _Photo(picked.path);
  @override
  Future<void> save(OriginalPostDraft draft) async {}
  @override
  Future<bool> advanceBatch(
          OriginalPostDraft expected, OriginalPostDraft remaining) async =>
      true;
  @override
  Future<void> clearAfterSend(OriginalPostDraft expected,
      {({File file, String name})? expectedFile}) async {}
}

_Json _image(int id, {bool deleted = false}) => {
      'id': '$id',
      'deleted': deleted,
      'attachment': {
        'original_image': {'url': 'https://example.com/$id.png'}
      }
    };

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('#1 mobile and WebIM sender IDs survive cache serialization', () async {
    final server = _Server();
    final message = (await server.api.history(_group)).single;
    expect(message.senderUid, '2');
    expect(chatMessageFromCache(chatMessageToCache(message)).senderUid, '2');
    expect((await server.remote.queryGroupMessageDetails('90')).senderUids,
        {'501': '2'});
  });

  for (final avatar in [true, false]) {
    testWidgets(
        '#1 group ${avatar ? 'avatar' : 'WebIM-enriched name'} opens sender profile',
        (t) async {
      final server = _Server();
      if (!avatar)
        server.messages = [
          {..._hello}..remove('sender_id')
        ];
      await t.open(server.thread());
      expect(t.tile.message.senderUid, '2');
      expect(chatMessageFromCache(chatMessageToCache(t.tile.message)).senderUid,
          '2');
      await t.profile(avatar
          ? _key('chat-member-avatar-501')
          : _key('chat-sender-name-501'));
    });
  }
  testWidgets('#2 DM app bar opens the peer profile', (t) async {
    await t.open(_Server().thread(chat: _dm));
    await t.profile(_key('chat-appbar-profile-tap'));
  });

  testWidgets('#3 group member row opens member profile', (t) async {
    await t.open(_Server().info());
    await t.profile(_label('Alice'));
  });
  testWidgets('#3 admin edits summary and receives updated group info',
      (t) async {
    final server = _Server()..owner = '3';
    await t.open(server.info());
    await t.choose(find.text(_s.chatGroupEditDescription));
    await t.enterText(find.byType(TextFormField), '  New brief  ');
    await t.choose(find.text(_s.postVisibilityApply));
    expect(server.writes.single.$1, _update);
    expect(server.writes.single.$2, {'id': '90', 'summary': 'New brief'});
    expect(server.reads.last, ('3', 'New brief'));
    expect(find.text('New brief'), findsOneWidget);
  });
  testWidgets('#11 ownership transfer requires confirmation and readback',
      (t) async {
    final server = _Server();
    await t.open(server.info());
    final more = find.byIcon(Icons.more_horiz).first;
    await t.ensureVisible(more);
    await t.choose(more);
    await t.choose(find.text(_s.chatGroupTransferOwner));
    expect(
        find.text(_s.chatGroupTransferOwnerConfirm('Alice')), findsOneWidget);
    expect(server.writes, isEmpty);
    await t
        .choose(find.widgetWithText(FilledButton, _s.chatGroupTransferOwner));
    expect(server.writes.single.$1, _transfer);
    expect(server.writes.single.$2,
        {'id': '90', 'new_owner': '2', 'privilege_use': '0'});
    expect(server.reads.last.$1, '2');
    expect(find.text(_s.chatGroupEditDescription), findsNothing);
    expect(find.byIcon(Icons.more_horiz), findsNothing);
  });
  test('#11 unchanged owner on readback leaves the write unconfirmed',
      () async {
    final server = _Server()..acceptTransfer = false;
    await expectLater(
        server.remote.transferGroupOwner('90', '2'),
        throwsA(isA<ChatRemoteException>()
            .having((e) => e.unconfirmed, 'unconfirmed', true)));
    expect(server.writes.single.$1, _transfer);
    expect(server.reads, [('1', 'Original'), ('1', 'Original')]);
  });
  testWidgets('#3 group mute switch updates the supplied preferences',
      (t) async {
    final prefs = ChatConversationPrefs('1');
    addTearDown(prefs.dispose);
    await t.open(_Server().info(prefs));
    for (final expected in [true, false]) {
      await t.choose(find.text(_s.chatMuteConversation));
      expect(prefs.isMuted(_group), expected);
      expect(prefs.isMuted(_dm), isFalse);
    }
  });

  testWidgets('#4 inbox avatar opens profile and row opens DM', (t) async {
    await t.open(_Server().inbox());
    await t.profile(_key('chat-inbox-avatar-2'));
    expect(find.byType(ChatThread), findsNothing);
    Navigator.pop(t.element(find.byType(ProfilePage)));
    await t.frames();
    await t.choose(_label('Hello'));
    expect(t.destination.id, '2');
    expect(t.destination.group, isFalse);
  });
  for (final group in [false, true]) {
    testWidgets(
        '#5 new chat with ${group ? 'two mutual friends' : 'one mutual friend'}',
        (t) async {
      final server = _Server();
      await t.open(server.inbox());
      await t.choose(_key('chat-inbox-new-chat'));
      expect(
          t
              .widget<ChatGroupComposer>(find.byType(ChatGroupComposer))
              .allowSingleDirectChat,
          isTrue);
      await t.choose(_label('Alice'));
      expect(find.text(_s.chatGroupName), findsNothing);
      if (group) {
        await t.choose(_label('Bob'));
        await t.enterText(find.byType(TextField).first, 'Project');
        await t.pump();
      }
      await t.choose(find.byIcon(Icons.check));
      expect(find.byType(ChatGroupComposer), findsNothing);
      expect(t.destination.group, group);
      expect(t.destination.id, group ? '90' : '2');
      expect(t.destination.title, group ? 'Project' : 'Alice');
      if (group) {
        expect(server.writes.single.$1, _create);
        expect(server.writes.single.$2,
            {'name': 'Project', 'summary': '', 'members': '2,3'});
      } else {
        expect(server.writes, isEmpty);
      }
    });
  }

  testWidgets('#6 pin and unpin reorder rows without duplication', (t) async {
    await t.open(_Server().inbox());
    void order(List<String> titles) {
      final ys = [for (final title in titles) t.getCenter(_label(title)).dy];
      expect(ys, orderedEquals([...ys]..sort()));
    }

    order(['Alice', 'Team', 'Other']);
    await t.menu(_label('Team'), _s.chatPinConversation);
    order(['Team', 'Alice', 'Other']);
    expect(find.byIcon(Icons.push_pin_rounded), findsOneWidget);
    await t.menu(_label('Team'), _s.chatUnpinConversation);
    order(['Alice', 'Team', 'Other']);
    expect(find.byIcon(Icons.push_pin_rounded), findsNothing);
  });
  testWidgets('#6 mark read clears only the selected DM or group badge',
      (t) async {
    final server = _Server()
      ..unread = 7
      ..directUnread = 5;
    final totals = <int>[];
    await t.open(server.inbox(observe: totals.add));
    expect(totals.last, 10);
    expect(find.text('5'), findsOneWidget);
    await t.menu(_label('Alice'), _s.chatMarkConversationRead);
    expect(server.writes.single.$1,
        '/webim/2/direct_messages/set_unread_count.json');
    expect(server.writes.single.$2['uid'], '2');
    expect(find.text('5'), findsNothing);
    expect(find.text('7'), findsOneWidget);
    await t.menu(_label('Team'), _s.chatMarkConversationRead);
    expect(server.writes.last.$1, '/webim/groupchat/clear_unread.json');
    expect(server.writes.last.$2['id'], '90');
    expect(find.text('7'), findsNothing);
    expect(find.text('3'), findsOneWidget);
    expect(totals.last, 3);
  });
  testWidgets('#6 mute excludes just this group from observed unread totals',
      (t) async {
    final server = _Server()..unread = 7;
    final totals = <int>[];
    await t.open(server.inbox(observe: totals.add));
    expect(totals.last, 10);
    await t.menu(_label('Team'), _s.chatMuteConversation);
    expect(totals.last, 3);
    expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    await t.menu(_label('Team'), _s.chatUnmuteConversation);
    expect(totals.last, 10);
    expect(find.byIcon(Icons.notifications_off_outlined), findsNothing);
    expect(server.writes, isEmpty);
  });
  testWidgets('#6 deleting a DM destroys the conversation after confirmation',
      (t) async {
    final server = _Server();
    await t.open(server.inbox());
    await t.menu(_label('Alice'), _s.chatDeleteConversation);
    expect(find.text(_s.chatDeleteConversationConfirm), findsOneWidget);
    expect(server.writes, isEmpty);
    await t
        .choose(find.widgetWithText(FilledButton, _s.chatDeleteConversation));
    expect(
        server.writes.single.$1, '/webim/2/direct_messages/destroy_batch.json');
    expect(server.writes.single.$2, {'uid': '2'});
    expect(_key('chat-inbox-avatar-2'), findsNothing);
    expect(_label('Alice'), findsNothing);
    expect(_label('Team'), findsOneWidget);
  });
  for (final unread in [true, false]) {
    testWidgets(
        '#6 local group hide survives refresh until ${unread ? 'new unread' : 'preview changes'}',
        (t) async {
      final server = _Server();
      await t.open(server.inbox());
      await t.menu(_label('Team'), _s.chatDeleteConversation);
      expect(find.text(_s.chatRemoveFromListConfirm), findsOneWidget);
      await t
          .choose(find.widgetWithText(FilledButton, _s.chatDeleteConversation));
      expect(_label('Team'), findsNothing);
      await t.open(server.inbox(revision: 1));
      expect(_label('Team'), findsNothing);
      if (unread) {
        server.unread = 4;
      } else {
        server.preview = 'Changed';
      }
      await t.open(server.inbox(revision: 2));
      expect(_label('Team'), findsOneWidget);
      expect(_label(unread ? '4' : 'Changed'), findsOneWidget);
      expect(server.writes, isEmpty,
          reason: 'Local hide must never exit the group');
    });
  }

  test('#6 hidden token and mute persist across preference instances',
      () async {
    final dir = await Directory.systemTemp.createTemp('chat-prefs-');
    final store = AppPreferencesStore()..configureForTest(directory: () async => dir);
    final prefs = ChatConversationPrefs('1', store: store);
    final restored = ChatConversationPrefs('1', store: store);
    try {
      await prefs.togglePin(_group);
      await prefs.toggleMute(_group);
      await prefs.hideConversation(_group);
      await restored.load();
      expect(restored.isHidden(_group), isTrue);
      expect(restored.isPinned(_group), isFalse);
      expect(restored.isMuted(_group), isTrue);
      final server = _Server()..unread = 1;
      await restored.unhideIfVisible((await server.api.conversations(1)).items);
      await prefs.load();
      expect(prefs.hasHidden, isFalse);
    } finally {
      prefs.dispose();
      restored.dispose();
      await dir.delete(recursive: true);
    }
  });

  testWidgets('#7 holding a member avatar inserts a spaced mention', (t) async {
    await t.open(_Server().thread());
    await t.longPress(_key('chat-member-avatar-501'));
    await t.frames();
    expect(t.composer.controller.text, '@Alice ');
    expect(find.byType(ProfilePage), findsNothing);
  });
  for (final manager in [true, false]) {
    testWidgets(
        '#7 typing @ opens picker for ${manager ? 'manager' : 'member'}',
        (t) async {
      final server = _Server()..owner = manager ? '1' : '2';
      await t.open(server.thread());
      await t.enterText(find.byType(TextField), '@');
      await t.frames();
      expect(find.text(_s.chatMentionMember), findsOneWidget);
      final all = find.text('@${_s.chatMentionAll}');
      if (!manager) {
        expect(all, findsNothing);
        expect(_label('Bob'), findsOneWidget);
        return;
      }
      await t.choose(all);
      expect(t.composer.controller.text, '@${_s.chatMentionAll} ');
      await t.choose(_key('chat-send'));
      expect(server.writes.single.$1, '/webim/groupchat/send_message.json');
      final fields = server.writes.single.$2;
      expect(fields['id'], '90');
      expect(fields['at_all'], '1');
      expect(fields['content'], '@${_s.chatMentionAll}');
      expect(server.plainTexts, isEmpty);
      expect(t.composer.controller.text, isEmpty);
    });
  }

  testWidgets(
      '#8 inline URL opens web scope and selection preserves the entire message',
      (t) async {
    const url = 'https://example.com/guide';
    const body = 'See $url today';
    final server = _Server()
      ..messages = [
        {..._hello, 'text': body}
      ];
    final opened = <Uri>[];
    await t.open(PostEmbedScope(
        onOpenWeb: (_, uri) => opened.add(uri),
        child: server.thread(chat: _dm)));
    // The link preview repeats the URL. Tap only the inline span.
    final inline = find.descendant(
        of: _key('chat-bubble-501'), matching: find.byType(EmojiText));
    await t.tapOnText(find.textRange.ofSubstring(url, descendentOf: inline));
    await t.pump();
    expect(opened, [Uri.parse(url)]);
    await t.menu(inline, _s.chatSelectText);
    expect(t.widget<SelectableText>(find.byType(SelectableText)).data, body);
  });

  testWidgets('#9 image viewer indexes the chronological non-deleted gallery',
      (t) async {
    // Direct history arrives newest first.
    final server = _Server()
      ..messages = [
        _image(505),
        _image(504),
        _image(503, deleted: true),
        {..._hello, 'id': '502'},
        _image(501)
      ];
    await t.open(server.thread(chat: _dm));
    final image = _key('chat-image-https://example.com/504.png');
    await t.ensureVisible(image);
    await t.choose(image);
    final viewer = t.widget<ImageViewer>(find.byType(ImageViewer));
    expect(viewer.images.map((image) => image.fullUrl), [
      for (final id in [501, 504, 505]) 'https://example.com/$id.png'
    ]);
    expect(viewer.initialIndex, 1);
  });

  testWidgets(
      '#9 attachment menu routes camera and sends nine gallery photos sequentially',
      (t) async {
    final server = _Server()
      ..uploadGates.addAll(List.generate(9, (_) => Completer<void>()));
    final picker = _Picker();
    await t.open(server.thread(chat: _dm, picker: picker, drafts: _Drafts()));
    await t.choose(_key('chat-attachment-menu'));
    expect(find.text(_s.chatAttachPhoto), findsOneWidget);
    await t.choose(find.text(_s.chatTakePhoto));
    expect(picker.sources, [ImageSource.camera]);
    expect(picker.limits, isEmpty);
    await t.choose(_key('chat-attachment-menu'));
    await t.choose(find.text(_s.chatAttachPhoto));
    expect(picker.limits, [9]);
    final preview = _key('chat-photo-preview');
    expect(preview, findsOneWidget);
    final list = t.widget<ListView>(
        find.descendant(of: preview, matching: find.byType(ListView)));
    expect(list.childrenDelegate.estimatedChildCount, 9);
    await t.enterText(find.byType(TextField), 'Caption');
    await t.pump();
    await t.choose(_key('chat-send'));
    for (final (index, gate) in server.uploadGates.indexed) {
      expect(server.photos, hasLength(index + 1),
          reason: 'The next upload must wait for this one to finish');
      gate.complete();
      await t.pump();
    }
    await t.frames();
    expect(server.photos, [
      for (var i = 0; i < 9; i++)
        ('2', '/gallery/$i.png', i == 0 ? 'Caption' : '')
    ]);
    expect(preview, findsNothing);
    expect(t.composer.controller.text, isEmpty);
  });

  testWidgets('#9 image forwarding is available with a photo share handler',
      (t) async {
    final server = _Server()..messages = [_image(501)];
    await t.open(ShareScope(
        onSendPhotoToChat: (_, __) async {}, child: server.thread(chat: _dm)));
    await t.longPress(_key('chat-bubble-501'));
    await t.frames();
    expect(find.text(_s.chatForwardImage), findsOneWidget);
  });
  testWidgets(
      '#9 photo share waits for explicit send and routes the caption to sendPhoto',
      (t) async {
    final server = _Server();
    final file = _Photo('/share.png');
    await t.open(const Scaffold());
    final result = Navigator.of(t.element(find.byType(Scaffold))).push<bool>(
        MaterialPageRoute(
            builder: (_) => ChatSharePage(
                api: server.api, chat: _dm, text: 'For you', photo: file)));
    await t.frames();
    expect(server.photos, isEmpty);
    await t.choose(find.widgetWithText(TextButton, _s.send));
    expect(server.photos, [('2', file.path, 'For you')]);
    expect(server.plainTexts, isEmpty);
    await expectLater(result, completion(isTrue));
  });

  for (final photo in [true, false]) {
    testWidgets(
        '#10 ${photo ? 'photo' : 'file'} reply sends target ID and clears preview',
        (t) async {
      final server = _Server();
      await t.open(server.thread(chat: _dm, drafts: _Drafts()));
      await t.menu(_key('chat-bubble-501'), _s.reply);
      final controller = t.tile.controller;
      expect(controller.replyTarget?.id, '501');
      expect(_key('chat-reply-preview'), findsOneWidget);
      final file = _Photo(photo ? '/photo.png' : '/note.pdf');
      if (photo) {
        controller.photo = file;
      } else {
        controller.pickedFile = (file: file, name: 'note.pdf');
      }
      await t.enterText(find.byType(TextField), 'Answer');
      await t.pump();
      await t.choose(_key('chat-send'));
      expect(server.replies,
          [('2', file.path, photo ? '' : 'note.pdf', 'Answer', '501')]);
      expect(server.photos, isEmpty);
      expect(server.plainTexts, isEmpty);
      expect(controller.replyTarget, isNull);
      expect(_key('chat-reply-preview'), findsNothing);
    });
  }
}
