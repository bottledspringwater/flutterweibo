import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/reply_chain.dart';

void main() {
  group('PostDetailApi strong reply_comment parsing', () {
    test('extracts replyToId and ReplyTargetSummary only from reply_comment', () async {
      final api = PostDetailApi(
        canReadDesktopMedia: () => true,
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/buildComments') {
            return {
              'ok': 1,
              'total_number': 4,
              'rootComment': {
                'idstr': '100',
                'text': '根评论内容',
                'user': {'idstr': '10', 'screen_name': '根作者'},
              },
              'data': [
                {
                  'idstr': '201',
                  'rootid': '100',
                  'rootidstr': '100',
                  'text': '回复<a href="/n/根作者">@根作者</a>: 无强关联，仅正文提及',
                  'user': {'idstr': '11', 'screen_name': '甲'},
                },
                {
                  'idstr': '202',
                  'rootid': '100',
                  'text': '回复<a href="/n/甲">@甲</a>: 带完整 reply_comment',
                  'user': {'idstr': '12', 'screen_name': '乙'},
                  'reply_comment': {
                    'idstr': '200',
                    'text': '原楼中楼消息<a href="https://t.cn/p">评论配图</a>',
                    'created_at': 'Tue Dec 01 10:00:00 +0800 2026',
                    'pic': {'url': 'https://wx1.sinaimg.cn/large/sum.jpg'},
                    'user': {
                      'idstr': '90',
                      'screen_name': '被回复者',
                      'profile_image_url': 'https://tvax1.sinaimg.cn/avatar.jpg',
                    },
                    'reply_comment': {
                      'idstr': '199',
                      'text': '更早一条',
                      'user': {'idstr': '89', 'screen_name': '更早作者'},
                    },
                  },
                },
                {
                  'idstr': '203',
                  'rootid': '100',
                  'text': '忽略无效 reply_comment id',
                  'user': {'idstr': '13', 'screen_name': '丙'},
                  'reply_comment': {
                    'idstr': '0',
                    'text': 'zero id',
                    'user': {'idstr': '14', 'screen_name': '丁'},
                  },
                },
                {
                  'idstr': '204',
                  'rootid': '100',
                  'text': '忽略自指向 reply_comment id',
                  'user': {'idstr': '14', 'screen_name': '丁'},
                  'reply_comment': {
                    'idstr': '204',
                    'text': 'self',
                    'user': {'idstr': '14', 'screen_name': '丁'},
                  },
                },
              ],
            };
          }
          return {'ok': 0};
        },
      );

      final result = await api.fetchReplies('100', authorUid: '10');
      expect(result.entries, hasLength(4));

      // Weak text mention + rootid must NEVER populate replyToId.
      final weakOnly = result.entries[0];
      expect(weakOnly.id, '201');
      expect(weakOnly.replyToId, isNull);
      expect(weakOnly.replyTarget, isNull);

      // Explicit reply_comment populates replyToId and ReplyTargetSummary.
      final strong = result.entries[1];
      expect(strong.id, '202');
      expect(strong.replyToId, '200');
      expect(strong.replyTarget, isNotNull);
      expect(strong.replyTarget!.id, '200');
      expect(strong.replyTarget!.author, '被回复者');
      expect(strong.replyTarget!.uid, '90');
      expect(strong.replyTarget!.text, '原楼中楼消息');
      expect(strong.replyTarget!.images.map((i) => i.viewerUrl), [
        'https://wx1.sinaimg.cn/large/sum.jpg',
      ]);
      expect(strong.replyTarget!.parentReplyId, '199');

      // Invalid ('0') and self-referencing IDs are dropped.
      expect(result.entries[2].replyToId, isNull);
      expect(result.entries[3].replyToId, isNull);
    });
  });

  group('strong-link reply chain builder', () {
    const root = DetailEntry(id: '100', author: '根作者', text: '主评论');

    test('hasStrongReplyChain excludes root, direct root replies, and unlinked replies', () {
      const directToRoot = DetailEntry(
        id: '201',
        author: '甲',
        text: '直接回根',
        replyToId: '100',
      );
      const standalone = DetailEntry(
        id: '202',
        author: '乙',
        text: '回复@甲: 只有@没有强关联',
      );
      const child = DetailEntry(
        id: '203',
        author: '丙',
        text: '强关联子回复',
        replyToId: '201',
      );
      final pool = [directToRoot, standalone, child];

      expect(hasStrongReplyChain(root: root, entry: root, loadedReplies: pool), isFalse);
      expect(hasStrongReplyChain(root: root, entry: standalone, loadedReplies: pool), isFalse);
      expect(hasStrongReplyChain(root: root, entry: directToRoot, loadedReplies: pool), isTrue);
      expect(hasStrongReplyChain(root: root, entry: child, loadedReplies: pool), isTrue);
      // If all strong-linked children are deleted, directToRoot has no chain left.
      expect(
        hasStrongReplyChain(
          root: root,
          entry: directToRoot,
          loadedReplies: pool,
          deletedIds: {'203'},
        ),
        isFalse,
      );
    });

    test('traces multi-hop ancestors and sorts direct children oldest first', () {
      const a = DetailEntry(
        id: '201',
        author: 'A',
        text: '第一层',
        time: 'Tue Dec 01 10:00:00 +0800 2026',
      );
      const b = DetailEntry(
        id: '202',
        author: 'B',
        text: '第二层',
        replyToId: '201',
        time: 'Tue Dec 01 10:05:00 +0800 2026',
      );
      const c = DetailEntry(
        id: '203',
        author: 'C',
        text: '焦点节点',
        replyToId: '202',
        time: 'Tue Dec 01 10:10:00 +0800 2026',
      );
      const dNewer = DetailEntry(
        id: '205',
        author: 'D2',
        text: '后发子回复',
        replyToId: '203',
        time: 'Tue Dec 01 10:20:00 +0800 2026',
      );
      const dOlder = DetailEntry(
        id: '204',
        author: 'D1',
        text: '先发子回复',
        replyToId: '203',
        time: 'Tue Dec 01 10:15:00 +0800 2026',
      );
      const dUndated = DetailEntry(
        id: '206',
        author: 'D3',
        text: '无时间子回复',
        replyToId: '203',
      );

      final chain = buildStrongReplyChain(
        root: root,
        focus: c,
        loadedReplies: [dNewer, c, b, dUndated, dOlder, a],
      );

      expect(chain.hasUnloadedAncestor, isFalse);
      expect(chain.nodes, hasLength(7));
      expect((chain.nodes[0] as LoadedReplyChainNode).entry.id, '100');
      expect((chain.nodes[0] as LoadedReplyChainNode).isRoot, isTrue);
      expect((chain.nodes[1] as LoadedReplyChainNode).entry.id, '201');
      expect((chain.nodes[2] as LoadedReplyChainNode).entry.id, '202');
      expect((chain.nodes[3] as LoadedReplyChainNode).entry.id, '203');
      expect((chain.nodes[3] as LoadedReplyChainNode).isFocus, isTrue);
      // Children oldest first, undated last.
      expect((chain.nodes[4] as LoadedReplyChainNode).entry.id, '204');
      expect((chain.nodes[4] as LoadedReplyChainNode).isDirectChild, isTrue);
      expect((chain.nodes[5] as LoadedReplyChainNode).entry.id, '205');
      expect((chain.nodes[6] as LoadedReplyChainNode).entry.id, '206');
    });

    test('renders missing/deleted ancestors using summary and handles parentReplyId hops', () {
      const loadedTop = DetailEntry(
        id: '201',
        author: 'A',
        text: '最上层',
      );
      const focus = DetailEntry(
        id: '203',
        author: 'C',
        text: '焦点',
        replyToId: '202',
        replyTarget: ReplyTargetSummary(
          id: '202',
          author: 'B',
          text: '未加载父摘要',
          parentReplyId: '201',
        ),
      );

      final unloadedChain = buildStrongReplyChain(
        root: root,
        focus: focus,
        loadedReplies: [loadedTop, focus],
      );
      expect(unloadedChain.hasUnloadedAncestor, isTrue);
      expect(unloadedChain.nodes, hasLength(4));
      expect((unloadedChain.nodes[1] as LoadedReplyChainNode).entry.id, '201');
      final missing = unloadedChain.nodes[2] as MissingReplyChainNode;
      expect(missing.id, '202');
      expect(missing.deleted, isFalse);
      expect(missing.summary?.text, '未加载父摘要');
      expect((unloadedChain.nodes[3] as LoadedReplyChainNode).entry.id, '203');

      final deletedChain = buildStrongReplyChain(
        root: root,
        focus: focus,
        loadedReplies: [
          loadedTop,
          const DetailEntry(id: '202', author: 'B', text: '被删掉', replyToId: '201'),
          focus,
        ],
        deletedIds: {'202'},
      );
      expect(deletedChain.hasUnloadedAncestor, isFalse);
      final deletedNode = deletedChain.nodes[2] as MissingReplyChainNode;
      expect(deletedNode.deleted, isTrue);
      expect((deletedChain.nodes[1] as LoadedReplyChainNode).entry.id, '201');
    });

    test('guards against cyclic reply links cleanly', () {
      const a = DetailEntry(id: '201', author: 'A', text: 'A', replyToId: '202');
      const b = DetailEntry(id: '202', author: 'B', text: 'B', replyToId: '201');
      final chain = buildStrongReplyChain(
        root: root,
        focus: b,
        loadedReplies: [a, b],
      );
      expect(
        chain.nodes.map((n) => (n as LoadedReplyChainNode).entry.id),
        ['100', '201', '202'],
      );
    });
  });
}
