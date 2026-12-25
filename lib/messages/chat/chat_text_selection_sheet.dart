import 'package:material_ui/material_ui.dart';

import '../../ui/app_ui.dart';

Future<void> showChatTextSelectionSheet(BuildContext context,
    {required String text, required String title}) async {
  await showAppBottomSheet<void>(context,
      title: title,
      builder: (context) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: SelectableText(text,
              style: Theme.of(context).textTheme.bodyLarge)));
}
