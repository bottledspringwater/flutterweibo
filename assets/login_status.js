// Async WebView function body. Arguments: origin, path, mobile, expectedUid.
// Only an authentication boolean leaves the page; no Cookie or UID is returned.
if (window.location.origin !== origin) return false;
const abort = new AbortController();
const timeout = setTimeout(() => abort.abort(), 12000);
try {
  const url = new URL(path, origin);
  if (!mobile) {
    url.searchParams.set('type', 'uid');
    url.searchParams.set('loginUid', '');
  }
  const response = await fetch(url.href, {
    credentials: 'include', cache: 'no-store', redirect: 'error', signal: abort.signal,
    headers: {'X-Requested-With': 'XMLHttpRequest'}
  });
  if (response.status !== 200) throw new Error('IDENTITY_UNAVAILABLE');
  const json = await response.json();
  const data = json && json.data;
  if (!json || (json.ok !== 1 && json.ok !== true) || !data) return false;
  const expected = typeof expectedUid === 'undefined' || expectedUid === null || expectedUid === '' ? null : String(expectedUid);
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
