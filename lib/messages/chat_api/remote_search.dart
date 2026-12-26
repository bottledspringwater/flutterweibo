import '../../l10n/ui_text.dart';
import '../chat_api.dart';
import 'remote_models.dart';
import 'remote_transport.dart';
import 'remote_values.dart';

/// Message-box search across contacts and joined groups.
Future<List<ChatConversation>> chatRemoteSearch(
    ChatRemoteTransport t, String query) async {
  t.checkCurrent();
  final key = query.trim();
  if (key.isEmpty) return [];
  final json =
      await t.getJson('/webim/2/direct_messages/messageboxsearch.json', {
    'key': key,
    'pagecount': '20',
    'types': 'contact,group',
  });
  final contacts = chatRemoteMap(json['contacts']);
  final groups = chatRemoteMap(json['groups']);
  if (contacts == null || groups == null) {
    throw const ChatRemoteException(Copy.chatRemoteSearchFailed);
  }
  final items = <ChatConversation>[];
  final seen = <String>{};
  final contactRows = chatRemoteRows(contacts, 'contact_result_list');
  for (final value in contactRows) {
    final row = chatRemoteMap(value);
    if (row == null) continue;
    final id = chatRemoteId(row['uid'] ?? row['id']);
    if (id == null || !seen.add('user:$id')) continue;
    items.add(chatRemoteConversation(id, false, row));
  }
  final candidates = <String, Map<String, dynamic>>{};
  // Public search matches are also returned here; the list alone is not proof
  // the account belongs to a group and can open its private native history.
  for (final value in [
    ...chatRemoteRows(groups, 'group_member_result_list'),
    ...chatRemoteRows(groups, 'group_result_list'),
  ]) {
    final row = chatRemoteMap(value);
    if (row == null) continue;
    final id = chatRemoteId(row['gid'] ?? row['id']);
    if (id != null) candidates.putIfAbsent(id, () => row);
  }
  if (candidates.isNotEmpty) {
    final memberships = await t.memberships(candidates.keys);
    for (final entry in candidates.entries) {
      if (memberships[entry.key] == true) {
        items.add(chatRemoteConversation(entry.key, true, entry.value));
      }
    }
  }
  t.checkCurrent();
  return List.unmodifiable(items);
}
