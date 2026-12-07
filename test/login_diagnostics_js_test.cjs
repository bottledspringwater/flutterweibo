const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname, '../assets/login_diagnostics.js'), 'utf8');

function page(host = 'passport.weibo.com', framed = false) {
  const events = [];
  class XHR {
    open(...args) { this.openArgs = args; }
    send(...args) { this.sendArgs = args; }
    addEventListener(name, fn) { this[name] = fn; }
    reply(status, response) {
      this.status = status;
      this.responseType = '';
      this.responseText = JSON.stringify(response);
      this.loadend?.();
    }
  }
  const fetchCalls = [];
  const response = {status: 200, clone: () => ({json: async () => ({
    retcode: '200000', data: {act: 'goto', uid: 'private-id', cookie: 'private-cookie'},
    msg: 'private-phone'})})};
  const originalFetch = async (...args) => { fetchCalls.push(args); return response; };
  const window = {
    location: {hostname: host, href: `https://${host}/sso/signin`},
    XMLHttpRequest: XHR,
    fetch: originalFetch,
    flutter_inappwebview: {callHandler: async (_, payload) => {events.push(payload);}},
    addEventListener() {},
  };
  window.self = window;
  window.top = framed ? {} : window;
  const originalOpen = XHR.prototype.open;
  vm.runInNewContext(source, {window, URL, WeakMap, Reflect});
  return {window, XHR, events, originalFetch, originalOpen, response, fetchCalls};
}

test('XHR instrumentation passes request bytes unchanged and reports numeric results only', () => {
  const {XHR, events} = page();
  const request = new XHR();
  const target = '/sso/v2/login?ticket=private-ticket';
  const body = 'username=private-account&password=private-password';
  request.open('POST', target, true);
  request.send(body);
  request.reply(200, {retcode: '50111001', msg: 'private-phone',
    data: {act: 'mfa_1', uid: 'private-id', ticket: 'private-cookie'}});
  assert.deepEqual(request.openArgs, ['POST', target, true]);
  assert.deepEqual(request.sendArgs, [body]);
  assert.equal(events.length, 2);
  assert.equal(events[1].status, 200);
  assert.equal(events[1].retcode, '50111001');
  assert.equal(events[1].act, 'mfa_1');
  assert.ok(!JSON.stringify(events).includes('private'));
});

test('fetch instrumentation returns the same response and ignores unrelated endpoints', async () => {
  const {window, events, response, fetchCalls} = page();
  const options = {method: 'POST', body: 'private-password'};
  const result = await window.fetch('/sso/v2/login', options);
  await new Promise(setImmediate);
  assert.equal(result, response);
  assert.equal(fetchCalls[0][1], options);
  assert.equal(events.at(-1).retcode, '200000');
  assert.ok(!JSON.stringify(events).includes('private'));
  const count = events.length;
  await window.fetch('https://example.com/api/other', options);
  assert.equal(events.length, count);
});

test('instrumentation is confined to the passport page and can be removed', () => {
  const other = page('example.com');
  assert.equal(other.window.fetch, other.originalFetch);
  assert.equal(other.XHR.prototype.open, other.originalOpen);
  const frame = page('passport.weibo.com', true);
  assert.equal(frame.window.fetch, frame.originalFetch);
  assert.equal(frame.XHR.prototype.open, frame.originalOpen);
  const current = page();
  assert.notEqual(current.window.fetch, current.originalFetch);
  current.window.__weiboLoginDiagnosticsStop();
  assert.equal(current.window.fetch, current.originalFetch);
  assert.equal(current.XHR.prototype.open, current.originalOpen);
});
