/// Source-confirmed WebIM endpoints and shared limits. Only literal paths in
/// these sets may ever be requested.
library;

const webImAuthErrorCodes = {
  10006,
  21301,
  21302,
  21314,
  21315,
  21316,
  21317,
  21319,
  21327,
  21332,
  21336
};

const webImTimeout = Duration(seconds: 20);
final webImChatReferer = Uri.https('api.weibo.com', '/chat/');

const webImIdentityCacheTtl = Duration(minutes: 5);
const webImSource = '209678993';
const webImMaxFileBytes = 100 * 1024 * 1024;

/// Literal allowlists (names are parsed by tool/interface_inventory.py).
abstract final class WebImPaths {
  static const _identityPath = '/webim/query_primary_info.json';
  static const _readPaths = {
    '/webim/2/direct_messages/conversation.json',
    '/webim/2/direct_messages/messageboxsearch.json',
    '/webim/query_group.json',
    '/webim/query_bilateral_friends.json',
    '/webim/groupchat/query.json',
    '/webim/groupchat/query_message.json',
    '/webim/groupchat/query_nick.json',
    '/webim/groupchat/is_members.json',
  };

  static const _unreadWritePaths = {
    '/webim/2/direct_messages/set_unread_count.json',
    '/webim/2/direct_messages/public/set_unread_count.json',
    '/webim/2/direct_messages/public/reset_unread_count.json',
    '/webim/groupchat/clear_unread.json',
    '/webim/groupchat/clear_sys_unread.json',
  };

  static const _messageActionPaths = {
    '/webim/2/direct_messages/recall.json',
    '/webim/2/direct_messages/destroy.json',
    '/webim/groupchat/recall.json',
    '/webim/groupchat/delete_message.json',
    '/webim/groupchat/attitude.json',
  };

  static const _writePaths = {
    '/webim/groupchat/set_group_owner.json',
    '/webim/2/direct_messages/destroy_batch.json',
    '/webim/2/direct_messages/public/destroy_batch.json',
    '/webim/groupchat/update.json',
    '/webim/groupchat/create.json',
    '/webim/groupchat/join.json',
    '/webim/groupchat/exit.json',
    '/webim/groupchat/kick.json',
    '/webim/groupchat/add_admin.json',
    '/webim/groupchat/delete_admin.json',
    '/webim/2/direct_messages/new.json',
    '/webim/groupchat/send_message.json',
    ..._messageActionPaths,
    ..._unreadWritePaths,
  };

  static const identityPath = _identityPath;
  static const readPaths = _readPaths;
  static const writePaths = _writePaths;
  static const unreadWritePaths = _unreadWritePaths;
  static const messageActionPaths = _messageActionPaths;
}
