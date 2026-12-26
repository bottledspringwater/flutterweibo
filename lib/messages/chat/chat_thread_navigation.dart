import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../ui/app_ui.dart';
import 'chat_thread_controller.dart';

/// Locates a quoted message in the reversed list, including unloaded rows.
class ChatThreadNavigation {
  ChatThreadNavigation(this.context, this.controller, this.onChanged);
  final BuildContext context;
  final ChatThreadController controller;
  final VoidCallback onChanged;
  bool get mounted => context.mounted && controller.mounted;
  int _jumpRevision = 0;
  String? highlightedMessageId;
  Timer? _highlightTimer;

  void reset() {
    _jumpRevision++;
    _highlightTimer?.cancel();
    _highlightTimer = null;
    highlightedMessageId = null;
  }

  void _setHighlight(String? id) {
    highlightedMessageId = id;
    onChanged();
  }

  GlobalKey rowKeyFor(String id) =>
      controller.messageRowKeys.putIfAbsent(id, () => GlobalKey());

  void _highlightMessage(String id) {
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
      _highlightTimer = null;
      if (mounted && controller.current) _setHighlight(null);
    });
    _setHighlight(id);
  }

  Future<void> _waitNextFrame() {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) completer.complete();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return completer.future;
  }

  void scrollToMessage(String id) {
    unawaited(_jumpToMessage(id));
  }

  Future<void> locateAfterSearch(String id) =>
      _jumpToMessage(id, afterFrame: true);

  Future<void> _jumpToMessage(String id, {bool afterFrame = false}) async {
    try {
      if (!mounted || !controller.current) return;
      await _locate(id, afterFrame);
    } catch (_) {
      // The thread or scroll position can detach during a jump.
    }
  }

  Future<void> _locate(String id, bool afterFrame) async {
    final thread = controller.threadIdentity;
    final jumpId = ++_jumpRevision;
    bool active() =>
        mounted &&
        controller.current &&
        controller.threadIdentity == thread &&
        _jumpRevision == jumpId;

    if (afterFrame) {
      await _waitNextFrame();
      if (!active()) return;
    }
    final immediate = controller.messageRowKeys[id]?.currentContext;
    if (immediate != null && immediate.mounted) {
      await Scrollable.ensureVisible(
        immediate,
        duration: appReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: 0.5,
      );
      if (active()) _highlightMessage(id);
      return;
    }

    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));

    var index = controller.messages.indexWhere((m) => m.id == id);
    var loadedPages = 0;
    while (index < 0 &&
        loadedPages < 2 &&
        active() &&
        controller.older &&
        !controller.loading &&
        !controller.explicitHistory &&
        controller.readError == null) {
      final beforeFirst = controller.messages.firstOrNull?.id;
      final beforeLen = controller.messages.length;
      await controller.load(older: true);
      loadedPages++;
      if (!active()) return;
      index = controller.messages.indexWhere((m) => m.id == id);
      if (controller.messages.length == beforeLen &&
          controller.messages.firstOrNull?.id == beforeFirst) {
        break;
      }
    }
    if (!active()) return;

    if (index < 0 || controller.messages[index].deleted) {
      showAppToast(
        context,
        strings.chatQuotedMessageNotFound,
        tone: AppToastTone.neutral,
      );
      return;
    }

    if (!controller.scroll.hasClients ||
        controller.scroll.positions.length != 1) {
      await _waitNextFrame();
      if (!active()) return;
    }

    var targetContext = controller.messageRowKeys[id]?.currentContext;
    if ((targetContext == null || !targetContext.mounted) &&
        controller.scroll.hasClients &&
        controller.scroll.positions.length == 1) {
      final pos = controller.scroll.position;
      if (pos.hasContentDimensions && controller.messages.isNotEmpty) {
        final reversedIndex = (controller.messages.length - 1) - index;
        final fraction = controller.messages.length <= 1
            ? 0.0
            : (reversedIndex / (controller.messages.length - 1))
                .clamp(0.0, 1.0);
        final estimated = (pos.maxScrollExtent * fraction)
            .clamp(pos.minScrollExtent, pos.maxScrollExtent);
        controller.scroll.jumpTo(estimated);
        await _waitNextFrame();
        if (!active()) return;

        for (var step = 0; step < 5; step++) {
          targetContext = controller.messageRowKeys[id]?.currentContext;
          if (targetContext != null && targetContext.mounted) break;
          if (!controller.scroll.hasClients ||
              controller.scroll.positions.length != 1) break;
          final currentPos = controller.scroll.position;
          if (!currentPos.hasContentDimensions) break;

          int? minMounted;
          int? maxMounted;
          for (var i = 0; i < controller.messages.length; i++) {
            final ctx = controller
                .messageRowKeys[controller.messages[i].id]?.currentContext;
            if (ctx != null && ctx.mounted) {
              minMounted ??= i;
              maxMounted = i;
            }
          }
          if (minMounted == null || maxMounted == null) break;
          final stride = math.max(120.0, currentPos.viewportDimension * 0.75);
          final double nextOffset;
          if (index < minMounted) {
            nextOffset = (currentPos.pixels + stride)
                .clamp(currentPos.minScrollExtent, currentPos.maxScrollExtent);
          } else if (index > maxMounted) {
            nextOffset = (currentPos.pixels - stride)
                .clamp(currentPos.minScrollExtent, currentPos.maxScrollExtent);
          } else {
            break;
          }
          if ((nextOffset - currentPos.pixels).abs() < 1.0) break;
          controller.scroll.jumpTo(nextOffset);
          await _waitNextFrame();
          if (!active()) return;
        }
      }
    }

    targetContext = controller.messageRowKeys[id]?.currentContext;
    if (targetContext != null && targetContext.mounted) {
      await Scrollable.ensureVisible(
        targetContext,
        duration: appReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: 0.5,
      );
      if (!active()) return;
      _highlightMessage(id);
    } else {
      showAppToast(
        context,
        strings.chatQuotedMessageNotFound,
        tone: AppToastTone.neutral,
      );
    }
  }
}
