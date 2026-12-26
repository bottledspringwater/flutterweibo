import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/reading/offline_database.dart';

void main() {
  late Directory dir;
  late OfflineDatabase db;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('offline-db-');
    db = OfflineDatabase('${dir.path}/content.db');
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  Map<String, dynamic> post(String text, {bool pinned = false}) =>
      postToSnapshot(
          WeiboPost(id: '7', author: 'A', text: text, pinned: pinned));

  test(
      'stale history cannot revert verified audience and newer network metadata can update it',
      () async {
    final old = {
      ...post('full original'),
      'visibilityType': 10,
      'visibilityLabel': '仅粉丝可见',
      'visibilityObservedAt': 100,
      'canRepost': false
    };
    final public = {
      ...old,
      'visibilityType': 0,
      'visibilityLabel': null,
      'visibilityObservedAt': 200,
      'canRepost': true
    };
    await db.write('1', 'latest', {
      'posts': [old]
    });
    await db.write(
        '1',
        'detail',
        {
          'posts': [public]
        },
        authoritative: true);
    await db.write('1', 'history', {
      'posts': [old]
    });
    final stored = (await db.read('1', 'detail'))!['posts'][0];
    expect(stored['visibilityType'], 0);
    expect(stored['visibilityLabel'], isNull);
    expect(stored['canRepost'], true);
    await db.write('1', 'latest', {
      'posts': [
        {...old, 'visibilityType': 6, 'visibilityObservedAt': 300}
      ]
    });
    expect((await db.read('1', 'history'))!['posts'][0]['visibilityType'], 6);
    await db.write('1', 'latest', {
      'posts': [
        {...public, 'visibilityObservedAt': 400}
      ]
    });
    expect((await db.read('1', 'history'))!['posts'][0]['visibilityLabel'],
        isNull);
    await db.close();
    db = OfflineDatabase('${dir.path}/content.db');
    expect((await db.read('1', 'detail'))!['posts'][0]['visibilityType'], 0);
  });
  test('a failed batch keeps the original document and leaves no partial index',
      () async {
    await db.write('1', 'saved', {
      'posts': [post('before')]
    });
    await expectLater(
        db.writeBatch('1', {
          'saved': {
            'posts': [post('after')]
          },
          'broken': {'unsupported': Object()}
        }),
        throwsA(anything));
    expect((await db.read('1', 'saved'))!['posts'][0]['text'], 'before');
    expect(await db.read('1', 'broken'), isNull);
  });

  test(
      'shared post is updated once while list placement and owner stay isolated',
      () async {
    await db.write('1', 'latest', {
      'posts': [post('full original', pinned: true)]
    });
    await db.write('1', 'history', {
      'posts': [post('short')]
    });
    await db.write('2', 'history', {
      'posts': [post('another owner')]
    });
    expect(
        (await db.read('1', 'history'))!['posts'][0]['text'], 'full original');
    expect((await db.read('1', 'history'))!['posts'][0]['pinned'], false);
    expect((await db.read('1', 'latest'))!['posts'][0]['pinned'], true);
    await db.write(
        '1',
        'detail',
        {
          'posts': [post('edit')]
        },
        authoritative: true);
    expect((await db.read('1', 'latest'))!['posts'][0]['text'], 'edit');
    expect(
        (await db.read('2', 'history'))!['posts'][0]['text'], 'another owner');
    final inspect = await openReadOnlyDatabase('${dir.path}/content.db',
        singleInstance: false);
    expect(
        Sqflite.firstIntValue(
            await inspect.rawQuery('SELECT count(*) FROM posts')),
        2);
    await inspect.close();
    await db.close();
    db = OfflineDatabase('${dir.path}/content.db');
    expect((await db.read('1', 'history'))!['posts'][0]['text'], 'edit');
  });

  test('removing a list keeps shared posts until their final reference is gone',
      () async {
    await db.write('1', 'a', {
      'posts': [post('saved')]
    });
    await db.write('1', 'b', {
      'posts': [post('saved')]
    });
    await db.remove('1', 'a');
    expect(await db.read('1', 'a'), isNull);
    expect((await db.read('1', 'b'))!['posts'][0]['text'], 'saved');
    await db.remove('1', 'b');
    final inspect = await openReadOnlyDatabase('${dir.path}/content.db',
        singleInstance: false);
    expect(
        Sqflite.firstIntValue(
            await inspect.rawQuery('SELECT count(*) FROM posts')),
        0);
    await inspect.close();
  });

  test('partial media cannot erase a richer saved gallery or motion metadata',
      () async {
    const a = 'https://wx1.sinaimg.cn/a.jpg',
        b = 'https://wx1.sinaimg.cn/b.jpg';
    await db.write('1', 'saved', {
      'posts': [
        postToSnapshot(
            const WeiboPost(id: '7', author: 'A', text: 'body', images: [
          PostImage(
              thumbnailUrl: a,
              fullUrl: a,
              mediaType: 'livephoto',
              liveVideoUrl: 'https://f.video.weibocdn.com/live.mp4'),
          PostImage(thumbnailUrl: b, fullUrl: b)
        ]))
      ]
    });
    await db.write('1', 'list', {
      'posts': [
        postToSnapshot(const WeiboPost(
            id: '7',
            author: 'A',
            text: 'body',
            images: [PostImage(thumbnailUrl: a, fullUrl: a)]))
      ]
    });
    final saved = (await db.read('1', 'saved'))!['posts'][0];
    expect(saved['images'], hasLength(2));
    expect(saved['images'][0]['liveVideo'],
        'https://f.video.weibocdn.com/live.mp4');
  });

  test('saved parent retains a retweet added through an evicted document',
      () async {
    await db.write(
        '1',
        'saved',
        {
          'posts': [post('parent')]
        },
        protect: true);
    await db.write('1', 'detail', {
      'posts': [
        postToSnapshot(const WeiboPost(
            id: '7',
            author: 'A',
            text: 'parent',
            retweet: WeiboPost(id: '8', author: 'B', text: 'quoted body')))
      ]
    });
    await db.remove('1', 'detail');
    final saved = (await db.read('1', 'saved'))!['posts'][0];
    expect(saved['retweet']?['text'], 'quoted body');
  });

  test('authoritative write retains cached negativeFeedback metadata',
      () async {
    await db.write('1', 'following', {
      'posts': [
        postToSnapshot(const WeiboPost(
          id: '17',
          author: 'A',
          text: 'feed item',
          negativeFeedback: PostNegativeFeedback(
            kind: PostNegativeFeedbackKind.throwBatch,
            actionlog: {'act_code': 4778, 'mid': '17'},
            label: '对此条不感兴趣',
          ),
        ))
      ]
    });
    await db.write(
      '1',
      'detail',
      {
        'posts': [post('feed item')..['id'] = '17']
      },
      authoritative: true,
    );
    final saved = (await db.read('1', 'following'))!['posts'][0];
    final feedback = PostNegativeFeedback.fromSnapshot(saved['negativeFeedback']);
    expect(feedback?.kind, PostNegativeFeedbackKind.throwBatch);
    expect(feedback?.label, '对此条不感兴趣');
  });
}
