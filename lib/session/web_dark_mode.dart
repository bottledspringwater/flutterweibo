import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    hide AndroidOptions;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../settings/app_preferences_store.dart';
import 'web_dark_mode_scripts.dart';

export 'web_dark_mode_scripts.dart';

abstract final class WebDarkModeSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.web_dark_mode';
  static final _enabled = ValueNotifier<bool>(true);

  static ValueListenable<bool> get enabled => _enabled;

  static Future<void> load() async {
    try {
      final raw =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      _enabled.value = raw != 'false';
    } catch (_) {
      _enabled.value = true;
    }
  }

  static Future<void> setEnabled(bool value) async {
    _enabled.value = value;
    await AppPreferencesStore.instance.write(_key, '$value', legacy: _storage);
  }

  @visibleForTesting
  static void resetForTest({bool enabled = true}) {
    _enabled.value = enabled;
  }
}

/// Deterministic dark-mode adaptation for in-app WebView pages.
class WebDarkMode {
  const WebDarkMode._();

  static const groupName = webDarkModeGroupName;

  static String colorToCssHex(Color color) => webDarkColorToCssHex(color);

  /// Picks the pre-inversion canvas color so `invert(1)` lands near [darkSurface].
  static String preInvertCanvasHex(Color darkSurface) =>
      webDarkPreInvertCanvasHex(darkSurface);

  static String buildBootstrapScript({
    required bool enabled,
    required Color darkSurface,
  }) =>
      buildWebDarkBootstrapScript(enabled: enabled, darkSurface: darkSurface);

  static UserScript userScript({
    required bool enabled,
    required Color darkSurface,
  }) =>
      buildWebDarkUserScript(enabled: enabled, darkSurface: darkSurface);

  static Future<void> syncController(
    InAppWebViewController? controller, {
    required bool enabled,
    required Color darkSurface,
    required InAppWebViewSettings settings,
    bool Function()? isStale,
  }) async {
    if (controller == null || isStale?.call() == true) return;
    try {
      await controller.setSettings(settings: settings);
    } catch (_) {
      // Ignore transient platform failures when the WebView is disposing.
    }
    if (isStale?.call() == true) return;
    final script = enabled
        ? buildBootstrapScript(enabled: true, darkSurface: darkSurface)
        : null;
    try {
      await controller.removeUserScriptsByGroupName(groupName: groupName);
      if (isStale?.call() == true) return;
      if (script != null) {
        await controller.addUserScript(
          userScript: buildWebDarkUserScript(
            enabled: true,
            darkSurface: darkSurface,
            source: script,
          ),
        );
      }
    } catch (_) {
      // Ignore script cleanup errors when the WebView is disposing.
    }
    if (isStale?.call() == true) return;
    await _evaluateScript(
      controller,
      enabled: enabled,
      darkSurface: darkSurface,
      source: script,
      isStale: isStale,
    );
  }

  static Future<void> evaluateCurrent(
    InAppWebViewController? controller, {
    required bool enabled,
    required Color darkSurface,
    bool Function()? isStale,
  }) =>
      _evaluateScript(
        controller,
        enabled: enabled,
        darkSurface: darkSurface,
        isStale: isStale,
      );

  static Future<void> _evaluateScript(
    InAppWebViewController? controller, {
    required bool enabled,
    required Color darkSurface,
    String? source,
    bool Function()? isStale,
  }) async {
    if (controller == null || isStale?.call() == true) return;
    try {
      await controller.evaluateJavascript(
        source: source ??
            buildBootstrapScript(
              enabled: enabled,
              darkSurface: darkSurface,
            ),
      );
    } catch (_) {
      // Ignore script evaluation errors when the WebView is disposing.
    }
  }
}

/// Per-page controller managing serialized dark-mode sync and paint masking.
class WebDarkModeController extends ChangeNotifier {
  InAppWebViewController? _web;
  bool _useOriginalColors = !WebDarkModeSettings.enabled.value;
  bool _maskUntilPaint = false;
  bool _enabled = false;
  Color _darkSurface = const Color(0xFF121316);
  bool? _lastEffectiveDark;
  int? _lastSurfaceArgb;
  int _revision = 0;
  bool _disposed = false;
  Future<void> _serial = Future.value();

  bool get useOriginalColors => _useOriginalColors;
  bool get maskUntilPaint => _maskUntilPaint;

  bool effectiveDark(ThemeData theme) =>
      theme.brightness == Brightness.dark && !_useOriginalColors;

  Color canvasColor(ThemeData theme) =>
      effectiveDark(theme) ? theme.colorScheme.surface : Colors.white;

  void _updateTarget(ThemeData theme) {
    _enabled = effectiveDark(theme);
    _darkSurface = theme.colorScheme.surface;
  }

  Future<void> _enqueue(
      Future<void> Function(int rev, InAppWebViewController web) op) {
    final rev = ++_revision;
    final web = _web;
    if (_disposed || web == null) return Future.value();
    final next = _serial.then((_) async {
      if (_disposed || _web != web || rev != _revision) return;
      await op(rev, web);
    });
    _serial = next.catchError((Object _) {});
    return next;
  }

  void attach(InAppWebViewController controller, ThemeData theme) {
    if (_disposed) return;
    _web = controller;
    _updateTarget(theme);
    _lastEffectiveDark = _enabled;
    _lastSurfaceArgb = _darkSurface.toARGB32();
    if (_maskUntilPaint != _enabled) {
      _maskUntilPaint = _enabled;
      notifyListeners();
    }
  }

  void clearMask() {
    if (_disposed || !_maskUntilPaint) return;
    _maskUntilPaint = false;
    notifyListeners();
  }

  void syncTheme(
    ThemeData theme,
    InAppWebViewSettings Function(Color underPageColor) buildSettings,
  ) {
    if (_disposed) return;
    var stateChanged = false;
    _updateTarget(theme);
    final surfaceArgb = _darkSurface.toARGB32();
    final changed =
        _lastEffectiveDark != _enabled || _lastSurfaceArgb != surfaceArgb;
    _lastEffectiveDark = _enabled;
    _lastSurfaceArgb = surfaceArgb;
    if (!_enabled && _maskUntilPaint) {
      _maskUntilPaint = false;
      stateChanged = true;
    }
    if (changed && _web != null) {
      final enabled = _enabled;
      final darkSurface = _darkSurface;
      final settings = buildSettings(canvasColor(theme));
      unawaited(_enqueue((rev, web) => WebDarkMode.syncController(
            web,
            enabled: enabled,
            darkSurface: darkSurface,
            settings: settings,
            isStale: () => _disposed || _web != web || rev != _revision,
          )));
    }
    if (stateChanged) notifyListeners();
  }

  void toggle(
    ThemeData theme,
    InAppWebViewSettings Function(Color underPageColor) buildSettings,
  ) {
    if (_disposed || theme.brightness != Brightness.dark) return;
    _useOriginalColors = !_useOriginalColors;
    unawaited(
        WebDarkModeSettings.setEnabled(!_useOriginalColors).catchError((Object _) {}));
    _updateTarget(theme);
    _lastEffectiveDark = _enabled;
    _lastSurfaceArgb = _darkSurface.toARGB32();
    if (!_enabled) _maskUntilPaint = false;
    notifyListeners();
    if (_web != null) {
      final enabled = _enabled;
      final darkSurface = _darkSurface;
      final settings = buildSettings(canvasColor(theme));
      unawaited(_enqueue((rev, web) => WebDarkMode.syncController(
            web,
            enabled: enabled,
            darkSurface: darkSurface,
            settings: settings,
            isStale: () => _disposed || _web != web || rev != _revision,
          )));
    }
  }

  void onLoadStop(InAppWebViewController controller) {
    if (_disposed) return;
    clearMask();
    final enabled = _enabled;
    final darkSurface = _darkSurface;
    unawaited(_enqueue((rev, web) => WebDarkMode.evaluateCurrent(
          web,
          enabled: enabled,
          darkSurface: darkSurface,
          isStale: () => _disposed || _web != web || rev != _revision,
        )));
  }

  @override
  void dispose() {
    _disposed = true;
    _web = null;
    _revision++;
    _serial = Future.value();
    super.dispose();
  }
}

/// AppBar action toggling between dark adaptation and original page colors.
class WebDarkModeToggleButton extends StatelessWidget {
  const WebDarkModeToggleButton({
    super.key,
    required this.controller,
    required this.buildSettings,
    required this.strings,
  });

  final WebDarkModeController controller;
  final InAppWebViewSettings Function(Color underPageColor) buildSettings;
  final AppLocalizations strings;

  static const _toggleKey = ValueKey('web-dark-mode-toggle');
  static const _darkIcon = Icon(Icons.dark_mode_outlined);
  static const _lightIcon = Icon(Icons.light_mode_outlined);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.brightness != Brightness.dark) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final original = controller.useOriginalColors;
        return IconButton(
          key: _toggleKey,
          tooltip: original
              ? strings.webPageDarkAdaptation
              : strings.webPageOriginalColors,
          icon: original ? _darkIcon : _lightIcon,
          onPressed: () => controller.toggle(theme, buildSettings),
        );
      },
    );
  }
}

/// Shared WebView container that synchronizes dark background and script hooks.
class WebDarkModeView extends StatelessWidget {
  const WebDarkModeView({
    super.key,
    required this.controller,
    required this.initialUrlRequest,
    required this.buildSettings,
    this.onLoadStart,
    this.onLoadStop,
    this.shouldOverrideUrlLoading,
  });

  final WebDarkModeController controller;
  final URLRequest initialUrlRequest;
  final InAppWebViewSettings Function(Color underPageColor) buildSettings;
  final void Function(InAppWebViewController controller, WebUri? url)?
      onLoadStart;
  final void Function(InAppWebViewController controller, WebUri? url)?
      onLoadStop;
  final Future<NavigationActionPolicy?> Function(
    InAppWebViewController controller,
    NavigationAction navigationAction,
  )? shouldOverrideUrlLoading;

  static final _emptyUserScripts = UnmodifiableListView<UserScript>(const []);
  static const _maskKey = ValueKey('web-dark-loading-mask');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final dark = controller.effectiveDark(theme);
        final canvas = controller.canvasColor(theme);
        return ColoredBox(
          color: canvas,
          child: Stack(
            fit: StackFit.expand,
            children: [
              InAppWebView(
                initialUrlRequest: initialUrlRequest,
                initialSettings: buildSettings(canvas),
                initialUserScripts: dark
                    ? UnmodifiableListView<UserScript>([
                        WebDarkMode.userScript(
                          enabled: true,
                          darkSurface: theme.colorScheme.surface,
                        ),
                      ])
                    : _emptyUserScripts,
                onWebViewCreated: (web) => controller.attach(web, theme),
                onLoadStart: onLoadStart,
                onPageCommitVisible: (_, __) => controller.clearMask(),
                onProgressChanged: (_, progress) {
                  if (progress >= 75) controller.clearMask();
                },
                onReceivedError: (_, request, __) {
                  if (request.isForMainFrame == true) controller.clearMask();
                },
                onReceivedHttpError: (_, request, __) {
                  if (request.isForMainFrame == true) controller.clearMask();
                },
                onLoadStop: (web, url) {
                  controller.onLoadStop(web);
                  onLoadStop?.call(web, url);
                },
                shouldOverrideUrlLoading: shouldOverrideUrlLoading,
              ),
              if (dark && controller.maskUntilPaint)
                IgnorePointer(
                  child: ColoredBox(
                    key: _maskKey,
                    color: canvas,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
