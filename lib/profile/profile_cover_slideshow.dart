import '../reading/cached_image.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

/// Decorative profile covers. Only an onscreen, foreground header advances.
class ProfileCoverSlideshow extends StatefulWidget {
  const ProfileCoverSlideshow({
    super.key,
    required this.images,
    required this.height,
    required this.scroll,
    required this.onImageChanged,
  });
  static const interval = Duration(seconds: 10);
  static const transitionDuration = Duration(milliseconds: 1200);
  final List<String> images;
  final double height;
  final ScrollController scroll;
  final ValueChanged<String?> onImageChanged;

  @override
  State<ProfileCoverSlideshow> createState() => _ProfileCoverSlideshowState();
}

class _ProfileCoverSlideshowState extends State<ProfileCoverSlideshow>
    with WidgetsBindingObserver {
  Timer? _timer;
  int _index = 0, _revision = 0;
  bool _foreground = true, _scopeVisible = false, _reducedMotion = false;
  bool _switching = false, _notified = false;
  String? _lastNotified;
  final _failed = <String>{};

  String? get _image =>
      widget.images.isEmpty || _failed.contains(widget.images[_index])
          ? null
          : widget.images[_index];
  bool get _visible =>
      !widget.scroll.hasClients || widget.scroll.offset < widget.height;
  bool get _playing =>
      mounted &&
      _foreground &&
      _scopeVisible &&
      !_reducedMotion &&
      _visible &&
      widget.images.where((url) => !_failed.contains(url)).length > 1;

  @override
  void initState() {
    super.initState();
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    widget.scroll.addListener(_syncTimer);
    _queueNotify();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scopeVisible = TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant ProfileCoverSlideshow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scroll != widget.scroll) {
      oldWidget.scroll.removeListener(_syncTimer);
      widget.scroll.addListener(_syncTimer);
    }
    if (!listEquals(oldWidget.images, widget.images)) {
      final current =
          oldWidget.images.isEmpty ? null : oldWidget.images[_index];
      _revision++;
      _failed.clear();
      _switching = false;
      _index = current == null ? 0 : widget.images.indexOf(current);
      if (_index < 0) _index = 0;
      _timer?.cancel();
      _timer = null;
      _queueNotify();
    }
    _syncTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncTimer();
  }

  void _syncTimer() {
    if (!_playing) {
      _timer?.cancel();
      _timer = null;
    } else if (_timer == null && !_switching) {
      _timer = Timer(ProfileCoverSlideshow.interval, _advance);
    }
  }

  int? _next() {
    for (var step = 1; step <= widget.images.length; step++) {
      final index = (_index + step) % widget.images.length;
      if (!_failed.contains(widget.images[index])) return index;
    }
    return null;
  }

  Future<void> _advance() async {
    _timer = null;
    if (!_playing) return;
    final next = _next();
    if (next == null) return;
    final revision = _revision, url = widget.images[next];
    _switching = true;
    Object? failure;
    // Hold the current picture until the next one can actually be painted.
    final provider = await offlineImageProvider(context, url);
    if (!mounted || revision != _revision) return;
    await precacheImage(provider, context,
        onError: (error, _) => failure = error);
    if (!mounted || revision != _revision) return;
    _switching = false;
    if (failure != null) {
      _markFailed(url);
    } else if (_playing) {
      setState(() => _index = next);
      _notify();
    }
    _syncTimer();
  }

  void _notify() {
    final image = _image;
    if (_notified && image == _lastNotified) return;
    _notified = true;
    _lastNotified = image;
    widget.onImageChanged(image);
  }

  void _queueNotify() {
    final revision = _revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && revision == _revision) _notify();
    });
  }

  void _markFailed(String url) {
    final added = _failed.add(url);
    final currentFailed =
        widget.images.isNotEmpty && _failed.contains(widget.images[_index]);
    if (!added && !currentFailed) return;
    // A pending preload may have become current after the old image failed.
    // Repair that selection even if another listener already marked it failed.
    if (currentFailed) {
      final next = _next();
      setState(() {
        if (next != null) _index = next;
      });
      _notify();
    }
    _syncTimer();
  }

  void _failedImage(String url) {
    final revision = _revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && revision == _revision) _markFailed(url);
    });
  }

  @override
  void dispose() {
    _revision++;
    _timer?.cancel();
    widget.scroll.removeListener(_syncTimer);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return SizedBox(
      width: double.infinity,
      height: widget.height,
      child: ClipRect(
          child: AnimatedSwitcher(
        duration: _reducedMotion
            ? Duration.zero
            : ProfileCoverSlideshow.transitionDuration,
        layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [...previous, if (current != null) current]),
        child: image == null
            ? const SizedBox.expand(key: ValueKey('empty-cover'))
            : CachedImage(image,
                key: ValueKey(image),
                width: double.infinity,
                height: widget.height,
                fit: BoxFit.fitWidth,
                excludeFromSemantics: true, errorBuilder: (_, __, ___) {
                _failedImage(image);
                return const SizedBox.expand();
              }),
      )),
    );
  }
}
