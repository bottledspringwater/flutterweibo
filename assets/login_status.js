// Async WebView function body. Arguments: origin, path, mobile, expectedUid, webIm.
// Only a boolean or a cooldown signal can leave the page. No cookie, response
// text, headers or account identifier are returned.
if (window.location.origin !== origin) return false;
const abort = new AbortController();
const timeout = setTimeout(() => abort.abort(), 12000);
try {
  const url = new URL(path, origin);
  const isWebIm = typeof webIm !== 'undefined' && webIm === true;
  if (isWebIm) {
    url.searchParams.set('source', '209678993');
  } else if (!mobile) {
    url.searchParams.set('type', 'uid');
    url.searchParams.set('loginUid', '');
  }
  const response = await fetch(url.href, {
    credentials: 'include', cache: 'no-store', redirect: 'error', signal: abort.signal,
    headers: {'X-Requested-With': 'XMLHttpRequest'}
  });
  const retryRaw = response.headers && response.headers.get('Retry-After');
  const retry = typeof retryRaw === 'string' ? retryRaw.trim() : '';
  const seconds = !retry ? 0 : /^\d+$/.test(retry)
    ? Number(retry) : Math.ceil((Date.parse(retry) - Date.now()) / 1000);
  const retryAfterSeconds = Number.isSafeInteger(seconds) && seconds > 0 ? seconds : 0;
  if ([418, 429, 432].includes(response.status) ||
      (response.status !== 200 && retryAfterSeconds > 0)) {
    return {rateLimited: true, retryAfterSeconds};
  }
  if (response.status !== 200) throw new Error('IDENTITY_UNAVAILABLE');
  const json = await response.json();
  if (json && json.ok !== 1 && json.ok !== true) {
    const code = Number(json.errno ?? json.error_code ?? json.ok);
    const message = json.msg ?? json.message ?? json.errmsg ?? json.error;
    const failed = json.ok === 0 || json.ok === '0' || json.ok === false ||
      (json.ok == null && Number.isFinite(code) && code !== 0);
    if ([418, 429, 432, 100005, 100006].includes(code) ||
        (!isWebIm && code === 20003) ||
        (failed && typeof message === 'string' && /(?:请求|操作)(?:过于|太)?频繁/.test(message))) {
      return {rateLimited: true, retryAfterSeconds};
    }
  }
  const expected = typeof expectedUid === 'undefined' || expectedUid === null || expectedUid === '' ? null : String(expectedUid);
  if (isWebIm) {
    const id = json && json.profile && json.profile.id;
    return (typeof id === 'string' || Number.isSafeInteger(id)) &&
      /^[1-9]\d*$/.test(String(id)) && (!expected || String(id) === expected);
  }
  const data = json && json.data;
  if (!json || (json.ok !== 1 && json.ok !== true) || !data) return false;
  if (!mobile) {
    return (typeof data === 'string' || Number.isSafeInteger(data)) &&
      /^[1-9]\d*$/.test(String(data)) && (!expected || String(data) === expected);
  }
  if (!/^[1-9]\d*$/.test(String(data.uid || ''))) return false;
  return (!expected || String(data.uid) === expected) &&
    (data.login === true || data.login === 1 || data.login === '1');
} finally {
  clearTimeout(timeout);
}
