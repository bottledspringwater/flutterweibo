const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const source = fs.readFileSync(`${__dirname}/../assets/login_status.js`, 'utf8');
async function verify(data, mobile = false, ok = 1, expectedUid = null) {
  const origin = mobile ? 'https://m.weibo.cn' : 'https://weibo.com';
  const calls = [];
  const result = await vm.runInNewContext(`(async () => {${source}})()`, {
    window: {location: {origin}}, origin, mobile, expectedUid,
    path: mobile ? '/api/config' : '/ajax/statuses/config',
    URL, AbortController, setTimeout, clearTimeout,
    fetch: async (url, options) => {calls.push({url, options}); return {status: 200, json: async () => ({ok, data})};},
  });
  return {result, calls};
}
test('desktop live scalar UID verifies without a bootstrap config object', async () => {
  const {result, calls} = await verify('123');
  assert.equal(result, true);
  const url = new URL(calls[0].url);
  assert.equal(url.pathname, '/ajax/statuses/config');
  assert.equal(url.searchParams.get('type'), 'uid');
  assert.equal(calls[0].options.credentials, 'include');
});
test('guest, malformed and unsuccessful desktop identity cannot log in', async () => {
  for (const value of ['0', '', null, false, {}, {uid: '123'}, 'not-a-uid']) assert.equal((await verify(value)).result, false);
  assert.equal((await verify('123', false, 0)).result, false);
});
test('wrong desktop account stays open until the expected account logs in', async () => {
  assert.equal((await verify('123', false, 1, '456')).result, false);
  assert.equal((await verify('456', false, 1, '456')).result, true);
});
test('mobile identity still requires both login flag and valid UID', async () => {
  assert.equal((await verify({login: true, uid: '123'}, true)).result, true);
  assert.equal((await verify({login: false, uid: '123'}, true)).result, false);
  assert.equal((await verify({login: true, uid: '0'}, true)).result, false);
});
test('mobile login must match the expected account', async () => {
  assert.equal((await verify({login: true, uid: '123'}, true, 1, '456')).result, false);
  assert.equal((await verify({login: true, uid: '456'}, true, 1, '456')).result, true);
});
