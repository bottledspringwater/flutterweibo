import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  var owner = '7', desktopOwner = '7', generation = 0;
  late Map<String, dynamic> status;
  late List<(String, Map<String, String>)> writes;
  late PostActionsApi api;
  setUp(() {
    owner = desktopOwner = '7';
    generation = 0;
    status = {
      'idstr': '123',
      'user': {'idstr': '7'},
      'text_raw': '原文[微笑] https://t.cn/example',
      'pic_ids': ['photoA', 'photoB'],
      'visible': {'type': 6}
    };
    writes = [];
    api = PostActionsApi(
      generation: () => generation,
      desktopGeneration: () => generation,
      getJson: (uri) async => {
        'ok': 1,
        'data': uri.path == '/api/config'
            ? {'uid': owner, 'login': true, 'st': 'test'}
            : status
      },
      postForm: (uri, fields) async {
        writes.add((uri.path, fields));
        return {'ok': 1};
      },
      desktopGetJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? {'ok': 1, 'data': desktopOwner}
          : {'ok': 1, 'status': status},
      desktopPostForm: (uri, fields) async {
        writes.add((uri.path, fields));
        return {'ok': 1};
      },
    );
  });
  test('delete verifies actual ownership before writing mobile delete',
      () async {
    owner = '8';
    await expectLater(
        api.deletePost('123', expectedUid: '8'), throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
    owner = '7';
    await api.deletePost('123', expectedUid: '7');
    expect(writes.single.$1, '/profile/delMyblog');
    expect(writes.single.$2, {'mid': '123', 'st': 'test'});
  });
  test('edit preserves photo IDs and visibility and uses modify not publish',
      () async {
    final draft = await api.prepareEdit('123', expectedUid: '7');
    expect(draft.text, status['text_raw']);
    await api.editPost(draft, '修改后[微笑]');
    expect(writes.single.$1, '/ajax/statuses/modify');
    expect(writes.single.$2['mid'], '123');
    expect(writes.single.$2['content'], '修改后[微笑]');
    expect(writes.single.$2['pic_id'], '[{"pid":"photoA"},{"pid":"photoB"}]');
    expect(writes.single.$2['visible'], '6');
  });
  test('edit rejects stale draft and a different desktop account', () async {
    final draft = await api.prepareEdit('123', expectedUid: '7');
    generation++;
    await expectLater(api.editPost(draft, '修改'), throwsA(isA<FeedException>()));
    desktopOwner = '8';
    await expectLater(api.prepareEdit('123', expectedUid: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('edit does not overwrite an intervening remote edit', () async {
    final draft = await api.prepareEdit('123', expectedUid: '7');
    status = {...status, 'text_raw': '在另一个客户端修改'};
    await expectLater(
        api.editPost(draft, '我的修改'), throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('unknown complex media cannot be silently dropped during editing',
      () async {
    status['mix_media_info'] = {
      'items': [
        {'type': 'video'}
      ]
    };
    await expectLater(api.prepareEdit('123', expectedUid: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('edit recovers attachment IDs stored in url_struct', () async {
    status.remove('pic_ids');
    status['url_struct'] = [
      {
        'pic_ids': ['legacyPic']
      }
    ];
    final draft = await api.prepareEdit('123', expectedUid: '7');
    await api.editPost(draft, '修改');
    expect(writes.single.$2['pic_id'], '[{"pid":"legacyPic"}]');
  });
  test('edit rejects image metadata without recoverable IDs', () async {
    status.remove('pic_ids');
    status['pic_infos'] = {
      'missing': {'url': 'https://wx1.sinaimg.cn/a.jpg'}
    };
    await expectLater(api.prepareEdit('123', expectedUid: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('partial official preflight preserves base identity and visibility',
      () async {
    final partialApi = PostActionsApi(
      getJson: api.getJson,
      postForm: api.postForm,
      desktopGetJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? {'ok': 1, 'data': '7'}
          : {
              'ok': 1,
              'status': {
                'text': '完整编辑正文',
                'pic_ids': ['photoA', 'photoB'],
                'pic_infos': {}
              }
            },
      desktopPostForm: api.desktopPostForm,
    );
    final draft = await partialApi.prepareEdit('123', expectedUid: '7');
    expect(draft.text, '完整编辑正文');
    await partialApi.editPost(draft, '修改后');
    expect(writes.single.$2['visible'], '6');
  });
  test('string-valued audio metadata cannot be dropped by the text editor',
      () async {
    status['blog_audio'] = '{"media_id":"audio"}';
    await expectLater(api.prepareEdit('123', expectedUid: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test(
      'editable text preserves literal tags and decodes only official entities',
      () async {
    status.remove('text_raw');
    status['text'] = '<IDK> &lt;3 &amp; @朋友 #话题# [微笑]<br />下一行';
    final draft = await api.prepareEdit('123', expectedUid: '7');
    expect(draft.text, '<IDK> <3 & @朋友 #话题# [微笑]\n下一行');
  });
  test('comment likes use comment ID and type and support unlike', () async {
    await api.setCommentLiked('456', true);
    await api.setCommentLiked('456', false);
    expect(
        writes.map((w) => w.$1), ['/api/likes/update', '/api/likes/destroy']);
    expect(writes.map((w) => w.$2), [
      {'id': '456', 'type': 'comment', 'st': 'test'},
      {'id': '456', 'type': 'comment', 'st': 'test'},
    ]);
  });
  test('invalid comment ID never triggers a write', () async {
    await expectLater(
        api.setCommentLiked('bad', true), throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
}
