const fs = require('node:fs');
const assert = require('node:assert/strict');
const test = require('node:test');
const body = fs.readFileSync('assets/login_status.js', 'utf8');
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
const run = new AsyncFunction('window', 'fetch', 'origin', 'path', 'mobile', body);
const origin = 'https://m.weibo.cn';
function probe(json, mobile = true, location = origin, fetchImpl) {
  return run({location: {origin: location}}, fetchImpl || (async (url, options) => {
    assert.equal(String(url), `${origin}/api/config`);
    assert.equal(options.credentials, 'include');
    assert.equal(options.redirect, 'error');
    return {status: 200, json: async () => json};
  }), origin, '/api/config', mobile);
}
test('guest or malformed identity is never authenticated', async () => {
  for (const json of [
    {ok: 1, data: {login: false, uid: '123'}},
    {ok: 1, data: {login: true}},
    {ok: 1, data: {login: true, uid: '0'}},
    {ok: -100, data: {login: true, uid: '123'}},
    {ok: 1, data: {uid: '123'}},
  ]) assert.equal(await probe(json), false);
});
test('successful mobile identities support the actual flag encodings', async () => {
  for (const login of [true, 1, '1']) {
    assert.equal(await probe({ok: 1, data: {login, uid: '123'}}), true);
  }
});
test('passport and other origins are not queried', async () => {
  let requests = 0;
  assert.equal(await probe({}, true, 'https://passport.weibo.com', async () => { requests++; }), false);
  assert.equal(requests, 0);
});
test('HTTP failures do not report successful authentication', async () => {
  await assert.rejects(probe({}, true, origin, async () => ({status: 403})), /IDENTITY_UNAVAILABLE/);
});
test('desktop identity requires nonzero UID and rejects explicit guest flags', async () => {
  assert.equal(await probe({ok: 1, data: {uid: '123'}}, false), true);
  assert.equal(await probe({ok: 1, data: {uid: '123', login: false}}, false), false);
  assert.equal(await probe({ok: 1, data: {uid: '0'}}, false), false);
});
