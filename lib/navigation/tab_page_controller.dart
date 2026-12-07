import 'package:material_ui/material_ui.dart';

/// Connects the selected root page to the shell's repeat-tap actions.
/// Each page owns its scroll controllers and chooses its active list.
class TabPageController {
  Object? _owner;
  Future<void> Function()? _refresh;
  ScrollController Function()? _scroll;

  ScrollController? get scroll => _scroll?.call();

  void attach(Object owner,
      {required Future<void> Function() refresh,
      required ScrollController Function() scroll}) {
    _owner = owner;
    _refresh = refresh;
    _scroll = scroll;
  }

  void detach(Object owner) {
    if (!identical(owner, _owner)) return;
    _owner = null;
    _refresh = null;
    _scroll = null;
  }

  Future<void> refresh() async => await _refresh?.call();

  void dispose() {
    _owner = null;
    _refresh = null;
    _scroll = null;
  }
}
