import '../l10n/copy.dart';
import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import 'web_session.dart';

/// Visit the normal mobile homepage to obtain the site's own visitor cookies.
class GuestCookieBootstrap {
  GuestCookieBootstrap(this.session, {HeadlessInAppWebView Function()? create})
      : _create = create ?? HeadlessInAppWebView.new;

  final WebSession session;
  final HeadlessInAppWebView Function() _create;
  Future<void>? _pending;
  Completer<void>? _cancelled;
  HeadlessInAppWebView? _unconfirmedView;
  static const _failure =
      FeedException(Copy.unableToStartAGuestSessionTry, needsSession: true);

  Future<void> prepare() =>
      _pending ??= _visit().whenComplete(() => _pending = null);

  Future<void> stop() async {
    final pending = _pending;
    if (pending == null) {
      if (_unconfirmedView case final view?) await _disposeRunningView(view);
      return;
    }
    final cancelled = _cancelled;
    if (cancelled != null && !cancelled.isCompleted) cancelled.complete();
    try {
      await pending;
    } catch (_) {
      if (_unconfirmedView != null) rethrow;
    }
  }

  Future<void> _disposeRunningView(HeadlessInAppWebView view) async {
    _unconfirmedView = view;
    final closing = Future<void>.sync(view.dispose).then((_) {
      if (identical(_unconfirmedView, view)) _unconfirmedView = null;
    });
    try {
      await closing.timeout(const Duration(seconds: 5));
    } catch (_) {
      DiagnosticLog.app.record(
          DiagnosticEvent.guestCookie, DiagnosticOutcome.failed,
          source: DiagnosticSource.mobile);
      throw _failure;
    }
  }

  Future<void> _visit() async {
    if (_unconfirmedView != null) throw _failure;
    if (session.hasCookies) return;
    final generation = session.generation;
    final span = DiagnosticLog.app
        .begin(DiagnosticEvent.guestCookie, source: DiagnosticSource.mobile);
    final cancelled = _cancelled = Completer<void>();
    final store = NativeSessionCookieStore(site: session.site);
    var timedOut = false;
    final timer = Timer(const Duration(seconds: 20), () {
      if (cancelled.isCompleted) return;
      timedOut = true;
      cancelled.complete();
    });
    bool current() =>
        !cancelled.isCompleted && session.generation == generation;
    Future<T?> wait<T>(Future<T> work) => Future.any<T?>([
          work,
          cancelled.future.then((_) => null),
        ]);
    HeadlessInAppWebView? web;
    Future<bool>? startup;
    var running = false;
    var outcome = DiagnosticOutcome.failed;
    try {
      final view = web = _create();
      // A platform view may finish creating after cancellation. Navigate only
      // after its startup completes and the originating session is still live.
      startup = view.run().then((_) => true);
      running = await wait(startup) == true;
      if (!running || !current()) throw _failure;
      final controller = view.webViewController;
      if (controller == null) throw _failure;
      await wait(controller.loadUrl(
          urlRequest: URLRequest(url: WebUri(session.site.origin))));
      // Cookie writes can complete while the webpage is still loading.
      while (current()) {
        final cookies = await wait(store.read(controller));
        if (current() &&
            cookies?.isNotEmpty == true &&
            await wait(session.restore(controller: controller)) == true &&
            current()) {
          outcome = DiagnosticOutcome.succeeded;
          return;
        }
        await wait(Future<void>.delayed(const Duration(milliseconds: 400)));
      }
      throw _failure;
    } catch (_) {
      outcome = timedOut
          ? DiagnosticOutcome.timedOut
          : !current()
              ? DiagnosticOutcome.cancelled
              : DiagnosticOutcome.failed;
      throw _failure;
    } finally {
      timer.cancel();
      Future<void> closeView() async {
        try {
          await web?.dispose();
        } catch (_) {
          DiagnosticLog.app.record(
              DiagnosticEvent.guestCookie, DiagnosticOutcome.failed,
              source: DiagnosticSource.mobile);
        }
      }

      try {
        if (running) {
          await _disposeRunningView(web!);
        } else if (startup != null) {
          unawaited(startup.then<void>((_) => closeView(),
              onError: (Object _, StackTrace __) => closeView()));
        }
      } catch (_) {
        outcome = DiagnosticOutcome.failed;
        rethrow;
      } finally {
        _cancelled = null;
        span.finish(outcome);
      }
    }
  }
}
