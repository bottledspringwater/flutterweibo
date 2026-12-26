import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

/// Shared UserScript group name for in-app WebView dark adaptation.
const webDarkModeGroupName = 'flutterweibo.web_dark_mode';

/// Formats [color] as a lowercase `#rrggbb` CSS hex string.
String webDarkColorToCssHex(Color color) {
  final rgb = color.toARGB32() & 0x00ffffff;
  return '#${rgb.toRadixString(16).padLeft(6, '0')}';
}

/// Picks the pre-inversion canvas color so `invert(1)` lands near [darkSurface].
String webDarkPreInvertCanvasHex(Color darkSurface) {
  final argb = darkSurface.toARGB32();
  final r = (argb >> 16) & 0xff;
  final g = (argb >> 8) & 0xff;
  final b = argb & 0xff;
  final lum = ((r * 54 + g * 183 + b * 19) >> 8).clamp(0, 80);
  final inv = (255 - lum).clamp(175, 255);
  final channel = inv.toRadixString(16).padLeft(2, '0');
  return '#$channel$channel$channel';
}

const String _webDarkBootstrapHead = '''
(function() {
  var BOOT_ID = '__fw_dark_boot';
  var STYLE_ID = '__fw_dark_style';
  var NATIVE_CLS = '__fw_dark_native';
  var INVERT_CLS = '__fw_dark_invert';

  function parseColor(value) {
    var m = /rgba?\\(\\s*([\\d.]+)[,\\s]+([\\d.]+)[,\\s]+([\\d.]+)(?:[,\\s/]+([\\d.]+))?\\s*\\)/i.exec(value || '');
    if (!m) return null;
    var a = m[4] === undefined ? 1 : parseFloat(m[4]);
    return {
      r: parseFloat(m[1]),
      g: parseFloat(m[2]),
      b: parseFloat(m[3]),
      a: isNaN(a) ? 1 : a
    };
  }

  function clearObserver() {
    if (window.__fwDarkObserver) {
      try { window.__fwDarkObserver.disconnect(); } catch (_) {}
      window.__fwDarkObserver = null;
    }
    window.__fwDarkObservedNodes = null;
    window.__fwDarkScheduled = false;
  }

  function removeNode(id) {
    var el = document.getElementById(id);
    if (el && el.parentNode) el.parentNode.removeChild(el);
  }
''';

const String _webDarkBootstrapStyleCss = '''
  function styleCss(darkHex, preInvertHex) {
    return (
      'html.' + NATIVE_CLS + ' { color-scheme: dark !important; background-color: ' + darkHex + '; }' +
      'html.' + INVERT_CLS + ' { color-scheme: light !important; background-color: ' + preInvertHex + ' !important; filter: invert(1) hue-rotate(180deg) !important; min-height: 100%; }' +
      'html.' + INVERT_CLS + ' img, ' +
      'html.' + INVERT_CLS + ' video, ' +
      'html.' + INVERT_CLS + ' canvas, ' +
      'html.' + INVERT_CLS + ' iframe, ' +
      'html.' + INVERT_CLS + ' [style*="background-image"][style*="url("] { filter: invert(1) hue-rotate(180deg) !important; }' +
      'html.' + INVERT_CLS + ' [style*="background-image"][style*="url("] img, ' +
      'html.' + INVERT_CLS + ' [style*="background-image"][style*="url("] video, ' +
      'html.' + INVERT_CLS + ' [style*="background-image"][style*="url("] canvas, ' +
      'html.' + INVERT_CLS + ' [style*="background-image"][style*="url("] iframe { filter: none !important; }'
    );
  }
''';

const String _webDarkBootstrapBody = '''
  function ensureStyle(id, css) {
    var parent = document.head || document.documentElement;
    if (!parent) return;
    var el = document.getElementById(id);
    if (!el) {
      el = document.createElement('style');
      el.id = id;
      parent.appendChild(el);
    }
    if (el.textContent !== css) el.textContent = css;
  }

  function detectNativeDark(root) {
    var getStyle = window.getComputedStyle;
    if (typeof getStyle !== 'function') return false;
    window.__fwDarkSelfMutating = true;
    try {
      root.classList.remove(NATIVE_CLS, INVERT_CLS);
      var nodes = [
        root,
        document.body,
        document.getElementById('app')
      ];
      var lastOpaqueLum = null;
      for (var i = 0; i < nodes.length; i++) {
        var node = nodes[i];
        if (!node) continue;
        var parsed = parseColor(getStyle(node).backgroundColor);
        if (!parsed || parsed.a < 0.5) continue;
        lastOpaqueLum = 0.2126 * parsed.r + 0.7152 * parsed.g + 0.0722 * parsed.b;
      }
      return lastOpaqueLum !== null && lastOpaqueLum < 115;
    } finally {
      window.__fwDarkSelfMutating = false;
    }
  }

  function observeNode(obs, node) {
    if (!obs || !node) return;
    var seen = window.__fwDarkObservedNodes || (window.__fwDarkObservedNodes = []);
    for (var i = 0; i < seen.length; i++) {
      if (seen[i] === node) return;
    }
    seen.push(node);
    try {
      obs.observe(node, {
        childList: true,
        subtree: false,
        attributes: true,
        attributeFilter: ['class', 'data-theme', 'style']
      });
    } catch (_) {}
  }

  function applyEvaluation() {
    var root = document.documentElement;
    var state = window.__fwDarkState;
    if (!root || !state || !state.on) return 'disabled';
    window.__fwDarkSelfMutating = true;
    try {
      ensureStyle(STYLE_ID, styleCss(state.darkHex, state.preInvertHex));
      if (!document.body) {
        ensureStyle(BOOT_ID, 'html { background-color: ' + state.darkHex + ' !important; }');
        return 'boot';
      }
      removeNode(BOOT_ID);
      if (window.__fwDarkObserver) {
        observeNode(window.__fwDarkObserver, document.body);
        observeNode(window.__fwDarkObserver, document.getElementById('app'));
      }
      var nativeDark = detectNativeDark(root);
      if (nativeDark) {
        root.classList.add(NATIVE_CLS);
        return 'native';
      }
      root.classList.add(INVERT_CLS);
      return 'inverted';
    } finally {
      window.__fwDarkSelfMutating = false;
    }
  }

  function scheduleEvaluation() {
    var state = window.__fwDarkState;
    if (!state || !state.on || window.__fwDarkScheduled) return;
    window.__fwDarkScheduled = true;
    var raf = typeof window.requestAnimationFrame === 'function'
      ? window.requestAnimationFrame
      : function(fn) { return setTimeout(fn, 16); };
    raf(function() {
      window.__fwDarkScheduled = false;
      applyEvaluation();
    });
  }

  function installObservers() {
    var root = document.documentElement;
    if (!root || typeof MutationObserver !== 'function') return;
    if (window.__fwDarkObserver) {
      observeNode(window.__fwDarkObserver, root);
      observeNode(window.__fwDarkObserver, document.body);
      observeNode(window.__fwDarkObserver, document.getElementById('app'));
      return;
    }
    var checks = 0;
    var obs = new MutationObserver(function(mutations) {
      if (window.__fwDarkSelfMutating) return;
      var relevant = false;
      for (var i = 0; i < mutations.length; i++) {
        var m = mutations[i];
        if (m.type === 'attributes') {
          var attr = m.attributeName;
          if (attr !== 'data-fw-added-data-theme' && attr !== 'data-fw-added-woo-dark') {
            relevant = true;
            break;
          }
          continue;
        }
        var added = m.addedNodes || [];
        for (var j = 0; j < added.length; j++) {
          var id = added[j] && added[j].id;
          if (id !== BOOT_ID && id !== STYLE_ID) {
            relevant = true;
            break;
          }
        }
        if (relevant) break;
      }
      if (!relevant) return;
      checks++;
      if (checks > 32) {
        clearObserver();
        return;
      }
      observeNode(obs, document.body);
      observeNode(obs, document.getElementById('app'));
      scheduleEvaluation();
    });
    window.__fwDarkObserver = obs;
    observeNode(obs, root);
    observeNode(obs, document.body);
    observeNode(obs, document.getElementById('app'));
    if (!window.__fwDarkListeners) {
      window.__fwDarkListeners = true;
      if (document.addEventListener) {
        document.addEventListener('DOMContentLoaded', function() { applyEvaluation(); });
      }
      if (window.addEventListener) {
        window.addEventListener('load', function() { applyEvaluation(); });
      }
    }
  }

  function scheduleRootRetry(on, darkHex, preInvertHex, attempt) {
    if (attempt > 10) return;
    var next = typeof window.requestAnimationFrame === 'function'
      ? window.requestAnimationFrame
      : function(fn) { return setTimeout(fn, 16); };
    next(function() {
      if (document.documentElement) {
        window.__flutterweiboSetDarkMode(on, darkHex, preInvertHex);
      } else {
        scheduleRootRetry(on, darkHex, preInvertHex, attempt + 1);
      }
    });
  }

  window.__flutterweiboSetDarkMode = function(on, darkHex, preInvertHex) {
    try {
      if (window.self !== window.top) return 'subframe';
    } catch (_) {
      return 'subframe';
    }
    var root = document.documentElement;
    window.__fwDarkState = { on: !!on, darkHex: darkHex, preInvertHex: preInvertHex };
    if (!root) {
      if (on) scheduleRootRetry(on, darkHex, preInvertHex, 1);
      return 'no-root';
    }
    if (!on) {
      clearObserver();
      window.__fwDarkSelfMutating = true;
      try {
        removeNode(BOOT_ID);
        removeNode(STYLE_ID);
        root.classList.remove(NATIVE_CLS, INVERT_CLS);
        if (root.getAttribute('data-fw-added-data-theme') === '1') {
          if (root.getAttribute('data-theme') === 'dark') {
            root.removeAttribute('data-theme');
          }
          root.removeAttribute('data-fw-added-data-theme');
        }
        if (root.getAttribute('data-fw-added-woo-dark') === '1') {
          root.classList.remove('woo-theme-dark');
          root.removeAttribute('data-fw-added-woo-dark');
        }
      } finally {
        window.__fwDarkSelfMutating = false;
      }
      return 'disabled';
    }
    var host = (window.location && window.location.hostname) || '';
    if (host === 'weibo.com' || host.slice(-10) === '.weibo.com') {
      window.__fwDarkSelfMutating = true;
      try {
        if (!root.hasAttribute('data-theme')) {
          root.setAttribute('data-theme', 'dark');
          root.setAttribute('data-fw-added-data-theme', '1');
        }
        if (!root.classList.contains('woo-theme-dark')) {
          root.classList.add('woo-theme-dark');
          root.setAttribute('data-fw-added-woo-dark', '1');
        }
      } finally {
        window.__fwDarkSelfMutating = false;
      }
    }
    installObservers();
    return applyEvaluation();
  };

  return window.__flutterweiboSetDarkMode(''';

const String _webDarkBootstrapPrefix =
    '$_webDarkBootstrapHead\n$_webDarkBootstrapStyleCss\n$_webDarkBootstrapBody';

/// Builds the main-frame dark-mode bootstrap script for [enabled] and [darkSurface].
String buildWebDarkBootstrapScript({
  required bool enabled,
  required Color darkSurface,
}) {
  final darkHex = webDarkColorToCssHex(darkSurface);
  final preInvertHex = webDarkPreInvertCanvasHex(darkSurface);
  return '$_webDarkBootstrapPrefix${enabled ? 'true' : 'false'}, \'$darkHex\', \'$preInvertHex\');\n})();\n';
}

/// Builds a document-start [UserScript] from an already built or fresh script.
UserScript buildWebDarkUserScript({
  required bool enabled,
  required Color darkSurface,
  String? source,
}) =>
    UserScript(
      groupName: webDarkModeGroupName,
      source: source ??
          buildWebDarkBootstrapScript(
            enabled: enabled,
            darkSurface: darkSurface,
          ),
      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      forMainFrameOnly: true,
    );
