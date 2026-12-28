import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../ui/app_ui.dart';
import '../l10n/ui_text.dart';

/// Builds a visited root page when its session is ready.
class DeferredTabPage extends StatefulWidget {
  const DeferredTabPage(
      {super.key,
      required this.owner,
      required this.ready,
      required this.create});
  final Object owner;
  final bool ready;
  final FutureOr<Widget?> Function() create;
  @override
  State<DeferredTabPage> createState() => _DeferredTabPageState();
}

class _DeferredTabPageState extends State<DeferredTabPage> {
  Object? _owner;
  Future<Widget?>? _page;
  Widget? _child;
  bool _prepared = false;
  bool _pending = false;
  int _generation = 0;
  void _prepare() {
    if (!widget.ready) {
      // A pending factory may reject work during a session transition. Do not
      // cache that rejection as the settled page for the final owner.
      if (_pending) {
        _generation++;
        _owner = null;
        _page = null;
        _prepared = false;
        _pending = false;
      }
      return;
    }
    if (_owner == widget.owner && _prepared) return;
    final generation = ++_generation;
    _owner = widget.owner;
    _prepared = true;
    _pending = false;
    _page = null;
    _child = null;
    try {
      final result = widget.create();
      if (result is Future<Widget?>) {
        _pending = true;
        _page = result.whenComplete(() {
          if (mounted && generation == _generation) _pending = false;
        });
      } else {
        _child = result;
      }
    } catch (error, stack) {
      _page = Future.error(error, stack);
    }
  }

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(covariant DeferredTabPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _prepare();
  }

  @override
  Widget build(BuildContext context) {
    if (_owner != widget.owner || !_prepared) {
      return const AppLoadingIndicator.centered();
    }
    const unavailable =
        Center(child: UiText(Copy.yourLoginHasChangedTryAgain2));
    if (_page == null) {
      return KeyedSubtree(key: ValueKey(_owner), child: _child ?? unavailable);
    }
    return FutureBuilder<Widget?>(
        key: ValueKey(_owner),
        future: _page,
        builder: (_, snapshot) =>
            snapshot.connectionState != ConnectionState.done
                ? const AppLoadingIndicator.centered()
                : snapshot.data ?? unavailable);
  }
}
