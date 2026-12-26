import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;

import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../../session/app_mutation_bus.dart';
import '../api/detail_cache.dart';
import 'action_session.dart';
import 'photo_actions.dart';

/// A checked server snapshot. It cannot be constructed by callers or reused
/// after an account change. Media and visibility are carried through unchanged.
class PostEditDraft {
  PostEditDraft._(this.id, this.owner, this.text, this.fields, this.signature,
      this.mobileGeneration, this.desktopGeneration, this.hasLivePhoto);
  final String id, owner, text, signature;
  final Map<String, String> fields;
  final int? mobileGeneration, desktopGeneration;
  final bool hasLivePhoto;
}

extension EditActions on ActionSession {
  Future<Map<String, dynamic>> _requireOwner(String id, String uid) async {
    if (!isPositiveNumericId(id)) {
      throw const FeedException(Copy.invalidPostId);
    }
    final json = await transport
        .getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': id}));
    requireSuccess(json);
    final post = asMap(json['data']);
    final user = asMap(post['user']);
    if ('${post['idstr'] ?? post['id']}' != id ||
        '${user['idstr'] ?? user['id']}' != uid) {
      throw const FeedException(Copy.ownPostOnly);
    }
    return post;
  }

  Future<void> deletePost(String id, {required String expectedUid}) async {
    PostDetailCache.shared.invalidatePost(id);
    try {
      await runPostingSession((token, uid, ensureCurrent) async {
        await _requireOwner(id, uid);
        ensureCurrent();
        await submit('/profile/delMyblog', {'mid': id}, token, ensureCurrent);
        AppMutationBus.instance
            .markDirty(AppMutationDomain.myPosts, ownerUid: uid);
      }, expectedUid: expectedUid);
    } finally {
      PostDetailCache.shared.invalidatePost(id);
    }
  }

  Future<PostEditDraft> _readEdit(String id, String uid,
      Map<String, dynamic> original, void Function() ensureCurrent) async {
    ensureCurrent();
    final read = transport.desktopGetJson;
    if (read == null || transport.desktopPostForm == null) {
      throw const FeedException(Copy.postEditNeedsDesktopSession);
    }
    final identity = await read(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    ensureCurrent();
    requireSuccess(identity);
    if ('${identity['data']}' != uid) {
      throw const FeedException(Copy.postEditNeedsDesktopSession,
          needsSession: true);
    }
    final json = await read(
        Uri.https('weibo.com', '/ajax/statuses/checkCanEdit', {'mid': id}));
    ensureCurrent();
    requireSuccess(json);
    final tip = plainText('${json['tip_message'] ?? ''}');
    if (tip.isNotEmpty) throw FeedException(tip);
    final checked = asMap(json['status']);
    if (checked.isEmpty ||
        (checked['idstr'] != null && '${checked['idstr']}' != id) ||
        (checked['id'] != null && '${checked['id']}' != id)) {
      throw const FeedException(Copy.postEditUnavailable);
    }
    final status = {...original, ...checked};
    final visible = integer(asMap(status['visible'])['type']);
    Object? pics = status['pic_ids'];
    if (pics == null && status['url_struct'] is List) {
      for (final raw in status['url_struct'] as List) {
        final item = asMap(raw);
        if (item['pic_ids'] != null) {
          if (pics != null) throw const FeedException(Copy.postEditUnavailable);
          pics = item['pic_ids'];
        }
      }
    }
    if (pics == null &&
        (asMap(status['pic_infos']).isNotEmpty ||
            (status['pics'] is List && (status['pics'] as List).isNotEmpty) ||
            (integer(status['pic_num']) ?? 0) > 0)) {
      throw const FeedException(Copy.postEditUnavailable);
    }
    final raw = checked['text_raw'] ??
        asMap(checked['longText'])['longTextContent'] ??
        checked['text'];
    // Unknown attachments cannot safely be reconstructed by a text editor.
    final page = asMap(status['page_info']);
    if ('${status['idstr'] ?? status['id']}' != id ||
        raw is! String ||
        visible == null ||
        (pics != null && pics is! List) ||
        [status['mix_media_info'], status['blog_audio']].any((v) => switch (v) {
              null => false,
              Map() => v.isNotEmpty,
              List() => v.isNotEmpty,
              String() => v.trim().isNotEmpty,
              _ => true,
            }) ||
        ['video', 'audio', 'hudongvote', 'article']
            .contains(page['object_type']) ||
        weiboFlag(status['is_paid']) == true ||
        weiboFlag(status['isMarkdown'] ?? status['is_markdown']) == true) {
      throw const FeedException(Copy.postEditUnavailable);
    }
    final rawIds = pics as List? ?? const [];
    if (rawIds.any((value) =>
        (value is! String && value is! int) ||
        !photoIdPattern.hasMatch('$value'))) {
      throw const FeedException(Copy.postEditUnavailable);
    }
    final ids = rawIds.map((value) => '$value').toList();
    // Either response may omit metadata. The desktop type can still be
    // explicit even when the edit response contains no playable image URL.
    final hasLivePhoto = [original, checked, status].any((source) {
      final infos = asMap(source['pic_infos']);
      return infos.values.any((info) =>
              '${asMap(info)['type']}'.toLowerCase() == 'livephoto') ||
          parsePostImages({...source, 'pic_ids': ids})
              .any((image) => image.isLivePhoto);
    });
    final originalIds = original['pic_ids'];
    if (hasLivePhoto &&
        (ids.isEmpty ||
            originalIds is List &&
                originalIds.isNotEmpty &&
                !listEquals(
                    ids, originalIds.map((value) => '$value').toList()))) {
      throw const FeedException(Copy.postEditUnavailable);
    }
    // checkCanEdit returns the editor's escaped source, not rendered post HTML.
    // Follow the website's unescapeHTML without stripping literal <...> text.
    final text = checked['text_raw'] != null
        ? raw
        : raw
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>')
            .replaceAll('&amp;', '&')
            .replaceAll('&quot;', '"')
            .replaceAll('&apos;', "'")
            .replaceAll('&#39;', "'")
            .replaceAll('<br />', '\n');
    final fields = Map<String, String>.unmodifiable({
      'mid': id,
      'pic_id': ids.isEmpty
          ? ''
          : jsonEncode([
              for (final id in ids) {'pid': id}
            ]),
      'visible': '$visible',
      'share_id': '${status['share_id'] ?? ''}',
      'media': '',
      'vote': '',
      if (status['pic_focus_point'] != null)
        'pic_focus_point': jsonEncode(status['pic_focus_point']),
    });
    return PostEditDraft._(
        id,
        uid,
        text,
        fields,
        jsonEncode([text, fields, status['edit_count'], hasLivePhoto]),
        transport.generation?.call(),
        transport.desktopGeneration?.call(),
        hasLivePhoto);
  }

  Future<PostEditDraft> prepareEdit(String id,
      {required String expectedUid}) async {
    late PostEditDraft draft;
    final desktopBefore = transport.desktopGeneration?.call();
    await runPostingSession((_, uid, ensureCurrent) async {
      void check() {
        ensureCurrent();
        if (desktopBefore != transport.desktopGeneration?.call()) {
          throw const FeedException(Copy.yourLoginHasChangedTryAgain);
        }
      }

      check();
      final original = await _requireOwner(id, uid);
      draft = await _readEdit(id, uid, original, check);
    }, expectedUid: expectedUid);
    return draft;
  }

  Future<void> editPost(PostEditDraft draft, String text) async {
    final content = checkedText(text);
    void current() {
      if (draft.mobileGeneration != transport.generation?.call() ||
          draft.desktopGeneration != transport.desktopGeneration?.call()) {
        throw const FeedException(Copy.yourLoginHasChangedReopenTheComposer);
      }
    }

    current();
    late String owner;
    PostDetailCache.shared.invalidatePost(draft.id);
    try {
      await runPostingSession((_, uid, ensureCurrent) async {
        owner = uid;
        void check() {
          current();
          ensureCurrent();
        }

        check();
        final original = await _requireOwner(draft.id, uid);
        final latest = await _readEdit(draft.id, uid, original, check);
        check();
        if (latest.signature != draft.signature) {
          throw const FeedException(Copy.postChangedReopenEditor);
        }
        final uri = Uri.https('weibo.com', '/ajax/statuses/modify');
        final fields = {...draft.fields, 'content': content};
        final guarded = transport.guardedDesktopPost;
        final result = await (guarded != null
            ? guarded(uri, fields, check)
            : transport.desktopPostForm!(uri, fields));
        ensureCurrent(submitted: true);
        current();
        requireSuccess(result);
        if (result['error'] != null && result['error'] != false ||
            asMap(result['data'])['verify'] == true) {
          throw FeedException(plainText('${result['msg'] ?? ''}').isNotEmpty
              ? plainText('${result['msg']}')
              : Copy.actionFailedCheckTheResultBeforeTrying);
        }
      }, expectedUid: draft.owner);
    } finally {
      PostDetailCache.shared.invalidatePost(draft.id);
    }
    AppMutationBus.instance
        .markDirty(AppMutationDomain.myPosts, ownerUid: owner);
  }
}
