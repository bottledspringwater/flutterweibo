import '../../l10n/ui_text.dart';
import 'remote_models.dart';
import 'remote_values.dart';

typedef ChatRemoteRequest = Future<Map<String, dynamic>> Function(
    String, Map<String, String>);

/// Shared request plumbing: account-currency checks and failure mapping.
class ChatRemoteTransport {
  ChatRemoteTransport({
    required this.uid,
    required this.get,
    required this.post,
    this.isCurrent,
  });
  final String uid;
  final ChatRemoteRequest get;
  final ChatRemoteRequest post;
  final bool Function()? isCurrent;

  static const membershipPath = '/webim/groupchat/is_members.json';

  void checkCurrent() {
    if (isCurrent?.call() == false) {
      throw const ChatRemoteException(Copy.chatRemoteAccountChanged);
    }
  }

  Future<Map<String, dynamic>> getJson(
      String path, Map<String, String> args) async {
    checkCurrent();
    final result = await get(path, args);
    checkCurrent();
    chatRemoteCheckFailure(result);
    return result;
  }

  Future<Map<String, bool?>> memberships(Iterable<String> gids) async {
    final json = await getJson(membershipPath, {'gids': gids.join(',')});
    return {for (final gid in gids) gid: chatRemoteFlag(json[gid])};
  }

  Future<Map<String, dynamic>> postJson(
      String path, Map<String, String> args) async {
    checkCurrent();
    Map<String, dynamic> result;
    try {
      result = await post(path, args);
      checkCurrent();
    } catch (_) {
      throw chatRemoteUnconfirmed();
    }
    chatRemoteCheckFailure(result);
    return result;
  }

  Future<void> write(String path, Map<String, String> args) async {
    final result = await postJson(path, args);
    if (chatRemoteFlag(result['result']) != true) {
      throw chatRemoteUnconfirmed();
    }
  }

  Future<void> postUnread(String path, Map<String, String> args) async {
    checkCurrent();
    final result = await post(path, args);
    checkCurrent();
    chatRemoteCheckFailure(result);
  }
}
