import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';

void main() {
  test('topic drafts cannot overwrite ordinary or another topic draft',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    const storage = FlutterSecureStorage();
    await OriginalPostDraftStore(storage, '7')
        .save(const OriginalPostDraft(text: '普通草稿'));
    await OriginalPostDraftStore(storage, '7', scope: 'topic-abc')
        .save(const OriginalPostDraft(text: '超话草稿'));
    final values = await storage.readAll();
    expect(values.values.where((v) => v.contains('普通草稿')), hasLength(1));
    expect(values.values.where((v) => v.contains('超话草稿')), hasLength(1));
    expect(() => OriginalPostDraftStore(storage, '7', scope: '../bad'),
        throwsArgumentError);
  });
}
