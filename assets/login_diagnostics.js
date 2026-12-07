(() => {
  'use strict';
  const hosts = ['passport.weibo.com', 'passport.weibo.cn'];
  if (window.top !== window.self || !hosts.includes(window.location.hostname) || window.__weiboLoginDiagnosticsStop) return;
  let active = true;
  const pending = [];
  function report(payload) {
    if (!active) return;
    const bridge = window.flutter_inappwebview;
    if (!bridge || typeof bridge.callHandler !== 'function') {
      if (pending.length < 8) pending.push(payload);
      return;
    }
    try {
      Promise.resolve(bridge.callHandler('weiboLoginDiagnostics', payload)).catch(() => {});
    } catch (_) {}
  }
  window.addEventListener('flutterInAppWebViewPlatformReady', () => {
    pending.splice(0).forEach(report);
  });
  function kindOf(input) {
    try {
      const url = new URL(typeof input === 'string' ? input : input.url, window.location.href);
      if (!hosts.includes(url.hostname)) return null;
      if (url.pathname === '/sso/v2/login') return 'login';
      if (url.pathname === '/sso/v2/web/config') return 'config';
    } catch (_) {}
    return null;
  }
  function result(kind, status, data) {
    const payload = {kind, phase: 'response', status};
    // Deliberately omit msg, IDs, tokens, URLs, headers and all request fields.
    const code = data && data.retcode;
    if ((typeof code === 'number' || typeof code === 'string') && /^-?\d{1,10}$/.test(String(code))) {
      payload.retcode = String(code);
    }
    const act = data && data.data && data.data.act;
    if (['mfa_1', 'mfa_2', 'goto'].includes(act)) payload.act = act;
    report(payload);
  }
  const proto = window.XMLHttpRequest && window.XMLHttpRequest.prototype;
  const originalOpen = proto && proto.open;
  const originalSend = proto && proto.send;
  const kinds = new WeakMap();
  function open(...args) {
    const response = Reflect.apply(originalOpen, this, args);
    const kind = kindOf(args[1]);
    kinds.delete(this);
    if (kind) {
      kinds.set(this, kind);
      this.addEventListener('loadend', () => {
        if (!active) return;
        let data = null;
        try {
          if (this.responseType === 'json') data = this.response;
          else if ((!this.responseType || this.responseType === 'text') && this.responseText.length < 131072) {
            data = JSON.parse(this.responseText);
          }
        } catch (_) {}
        result(kind, this.status, data);
      }, {once: true});
    }
    return response;
  }
  function send(...args) {
    const kind = kinds.get(this);
    if (kind) report({kind, phase: 'request'});
    // Forward the body exactly as supplied; never inspect or copy it.
    return Reflect.apply(originalSend, this, args);
  }
  if (proto) { proto.open = open; proto.send = send; }
  const originalFetch = window.fetch;
  function fetch(...args) {
    const kind = kindOf(args[0]);
    if (!kind) return Reflect.apply(originalFetch, this, args);
    report({kind, phase: 'request'});
    return Reflect.apply(originalFetch, this, args).then(response => {
      if (active) {
        response.clone().json().then(data => result(kind, response.status, data))
          .catch(() => result(kind, response.status, null));
      }
      return response;
    }, error => {
      report({kind, phase: 'network_error', status: 0});
      throw error;
    });
  }
  if (originalFetch) window.fetch = fetch;
  window.__weiboLoginDiagnosticsStop = () => {
    active = false;
    pending.length = 0;
    if (proto && proto.open === open) proto.open = originalOpen;
    if (proto && proto.send === send) proto.send = originalSend;
    if (window.fetch === fetch) window.fetch = originalFetch;
    delete window.__weiboLoginDiagnosticsStop;
  };
})();
