import 'package:material_ui/material_ui.dart';

import '../performance/fast_patterns.dart';
import 'profile_page.dart';

VoidCallback? profileTap(
  BuildContext context, {
  required String? uid,
  required String name,
  required String? avatar,
  required Future<Map<String, dynamic>> Function(Uri)? getJson,
}) {
  if (getJson == null || uid == null || !isAsciiDigits(uid)) {
    return null;
  }
  return () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ProfilePage(
          uid: uid,
          getJson: getJson,
          initialName: name,
          initialAvatar: avatar,
        ),
      ));
}
