import 'package:material_ui/material_ui.dart';

import 'official_preferences_page.dart';
import 'official_preferences_settings.dart';

class OfficialSettingsPage extends StatelessWidget {
  const OfficialSettingsPage({super.key, required this.preferences});

  final OfficialPreferencesSettings preferences;

  @override
  Widget build(BuildContext context) =>
      OfficialPreferencesPage(settings: preferences);
}
