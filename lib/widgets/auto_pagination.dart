import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../l10n/ui_text.dart';
import '../ui/app_toast.dart';

/// Shared by forward lists and reverse chat lists. In both cases extentAfter
/// measures the remaining distance towards the next page.
class AutoPagination extends StatefulWidget {
  const AutoPagination({
    super.key,
    required this.enabled,
    required this.progress,
    required this.onLoadMore,
    required this.child,
  });

  final bool enabled;
  final Object progress;
  final Future<void> Function() onLoadMore;
  final Widget child;

  static const threshold = 300.0;
  static const maxConsecutiveAutoLoads = 2;

  @override
  State<AutoPagination> createState() => _AutoPaginationState();
}

class _AutoPaginationState extends State<AutoPagination> {
  ScrollMetrics? _metrics;
  ScrollPosition? _position;
  Object? _lastRequest;
  bool _scheduled = false;
  bool _inFlight = false;
  bool _scrolled = false;
  int _consecutiveAutoLoads = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(AutoPagination oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) {
      _consecutiveAutoLoads = 0;
    }
    _schedule();
  }

  void _observe(ScrollMetrics metrics, int depth, BuildContext? context) {
    if (depth != 0 || metrics.axis != Axis.vertical) return;
    _metrics = metrics;
    if (context != null) _position = Scrollable.maybeOf(context)?.position;
    if (metrics.extentAfter > AutoPagination.threshold) {
      _consecutiveAutoLoads = 0;
    }
    _schedule();
  }

  void _schedule() {
    if (_scheduled || _inFlight || !widget.enabled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _scheduled = false;
      final metrics = _position ?? _metrics;
      if (!mounted ||
          !widget.enabled ||
          !TickerMode.valuesOf(context).enabled ||
          ModalRoute.of(context)?.isCurrent == false ||
          _inFlight ||
          metrics == null ||
          !metrics.hasContentDimensions ||
          (!_scrolled && metrics.maxScrollExtent > metrics.minScrollExtent) ||
          metrics.extentAfter > AutoPagination.threshold ||
          _consecutiveAutoLoads >= AutoPagination.maxConsecutiveAutoLoads ||
          _lastRequest == widget.progress) return;
      _inFlight = true;
      _consecutiveAutoLoads++;
      _lastRequest = widget.progress;
      try {
        await widget.onLoadMore();
      } finally {
        _inFlight = false;
        if (mounted) _schedule();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          _observe(
              notification.metrics, notification.depth, notification.context);
          return false;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.depth == 0 &&
                notification.metrics.axis == Axis.vertical) {
              if (notification is ScrollStartNotification &&
                  notification.dragDetails != null &&
                  !_inFlight) {
                _lastRequest = null;
                _consecutiveAutoLoads = 0;
              }
              final delta = switch (notification) {
                ScrollUpdateNotification(:final scrollDelta) =>
                  scrollDelta ?? 0,
                OverscrollNotification(:final overscroll) => overscroll,
                _ => 0.0,
              };
              if (delta > 0) {
                _scrolled = true;
                if (!_inFlight) _consecutiveAutoLoads = 0;
              }
            }
            _observe(
                notification.metrics, notification.depth, notification.context);
            return false;
          },
          child: widget.child,
        ),
      );
}

class PaginationFooter extends StatelessWidget {
  const PaginationFooter({
    super.key,
    required this.loading,
    required this.hasMore,
    required this.onLoadMore,
    this.error,
    this.diagnosticTag,
    this.onRetry,
    this.endLabel = Copy.youReAllCaughtUp,
    this.actions = const [],
    this.showEnd = true,
  });

  final bool loading, hasMore, showEnd;
  final Object? error;
  final String? diagnosticTag;
  final VoidCallback onLoadMore;
  final VoidCallback? onRetry;
  final Object endLabel;
  final List<Widget> actions;

  Future<void> _copyDiagnostic(BuildContext context, String tag) async {
    final snippet = DiagnosticLog.app.formatRecentFailureSnippet(tag: tag);
    await Clipboard.setData(
        ClipboardData(text: snippet.isEmpty ? tag : snippet));
    if (context.mounted) {
      showAppToast(context, ui(context, Copy.errorDetailsCopied),
          tone: AppToastTone.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final resolvedTag = diagnosticTag ??
        (error is FeedException ? (error as FeedException).diagnosticTag : null);
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Center(
          child: loading
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : error != null
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                      UiText(error!, textAlign: TextAlign.center),
                      if (resolvedTag != null && resolvedTag.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Semantics(
                          button: true,
                          label: ui(context, Copy.copyErrorDetails),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => _copyDiagnostic(context, resolvedTag),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      resolvedTag,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.onSurfaceVariant
                                            .withValues(alpha: 0.75),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.copy_rounded,
                                    size: 12,
                                    color: colors.onSurfaceVariant
                                        .withValues(alpha: 0.75),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                      TextButton(
                          onPressed: onRetry, child: const UiText(Copy.retry)),
                      ...actions,
                    ])
                  : hasMore
                      ? TextButton(
                          onPressed: onLoadMore,
                          child: const UiText(Copy.loadMore))
                      : showEnd
                          ? UiText(endLabel,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant))
                          : const SizedBox.shrink(),
        ),
      ),
    );
  }
}
