// Supply isolation on static hosts that cannot set response headers, and
// serve each published file at exactly the bytes BUNDLE.json names. Verified
// files are kept under their SHA-256, so a deploy re-downloads only files that
// changed and never pairs an old file with a newer build. The visitor's
// original files never pass through here: they are read locally, not fetched.
const CACHE = 'abrams-play-sha256-v1';
const scope = new URL(self.registration?.scope ?? self.location.href.replace(/[^/]*$/, ''));
let bundle; // Promise<Map<published path, sha256>>

self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));

function isolate(response) {
  if (response.type === 'opaqueredirect' || response.status < 200 || response.status > 599) return response;
  const headers = new Headers(response.headers);
  if (headers.has('Content-Encoding')) {
    headers.delete('Content-Encoding');
    headers.delete('Content-Length');
  }
  headers.set('Cross-Origin-Opener-Policy', 'same-origin');
  headers.set('Cross-Origin-Embedder-Policy', 'require-corp');
  const body = response.status === 204 || response.status === 205 || response.status === 304 ? null : response.body;
  return new Response(body, {status: response.status, statusText: response.statusText, headers});
}
const hex = digest => Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
const cacheKey = sha => new Request(new URL('__sha256/' + sha, scope));

const MAX_CACHE_BYTES = 100_000_000;

async function loadBundle() {
  const response = await fetch(new URL('BUNDLE.json', scope), {cache: 'no-cache'});
  if (!response.ok) throw new Error('Published bundle manifest unavailable');
  const parsed = await response.json();
  if (!parsed || parsed.schema !== 1 || !parsed.files || typeof parsed.files !== 'object' || Array.isArray(parsed.files)) {
    throw new Error('Published bundle manifest invalid');
  }
  const files = new Map();
  for (const [path, row] of Object.entries(parsed.files)) {
    if (/^[0-9a-f]{64}$/.test(row?.sha256 || '')) {
      if (Number.isSafeInteger(row?.bytes) && row.bytes > MAX_CACHE_BYTES) continue;
      const bytes = Number.isSafeInteger(row?.bytes) && row.bytes > 0 ? row.bytes : null;
      files.set(path, {sha256: row.sha256, bytes});
    }
  }
  if (!files.size) throw new Error('Published bundle manifest empty');
  return files;
}
async function prune(files) {
  if (!files) return;
  // Keep only bytes the current build still names.
  const wanted = new Set(Array.from(files.values(), entry => entry.sha256));
  const cache = await caches.open(CACHE);
  for (const request of await cache.keys()) {
    const sha = new URL(request.url).pathname.split('/').pop();
    if (!wanted.has(sha)) await cache.delete(request);
  }
}
function currentBundle(refresh) {
  if (refresh || !bundle) {
    // Keep null on failure until the next navigation so a transient manifest
    // error neither triggers dozens of failing fetches nor wipes cached assets.
    bundle = loadBundle().catch(() => null);
  }
  return bundle;
}

async function serve(event) {
  const request = event.request;
  if (request.mode === 'navigate') {
    // Each page load revalidates the manifest that pins every subresource.
    event.waitUntil(currentBundle(true).then(prune).catch(() => {}));
    // The page revalidates like the manifest, so a stale cached page is never
    // paired with newer scripts. A navigate Request takes no init, so fetch by URL.
    const page = await fetch(request.url, {cache: 'no-cache', credentials: 'same-origin', redirect: 'manual'});
    return isolate(page);
  }
  const url = new URL(request.url);
  let path = '';
  if (url.pathname.startsWith(scope.pathname)) {
    try { path = decodeURIComponent(url.pathname.slice(scope.pathname.length)); } catch { path = ''; }
  }
  let entry;
  if (request.method === 'GET' && !url.search && !request.headers.has('range') && path) {
    try { entry = (await currentBundle(false))?.get(path); } catch { /* Fall back to revalidation. */ }
  }
  if (!entry) return isolate(await fetch(request, request.method === 'GET' ? {cache: 'no-cache'} : undefined));
  const sha = entry.sha256;
  let cache;
  try { cache = await caches.open(CACHE); } catch { /* Storage may be disabled. */ }
  const hit = await cache?.match(cacheKey(sha)).catch(() => undefined);
  if (hit) return isolate(hit);
  const response = await fetch(request, {cache: 'no-cache'});
  if (!response.ok || !response.body || !cache) return isolate(response);
  // Stream to the page as bytes arrive; the second branch is hashed and kept
  // only once complete, so a slow part still shows progress.
  const [page, copy] = response.body.tee();
  const type = response.headers.get('Content-Type') || 'application/octet-stream';
  event.waitUntil(keep(cache, sha, entry.bytes, copy, type).catch(() => {}));
  return isolate(new Response(page, {status: response.status, statusText: response.statusText, headers: response.headers}));
}

const KEEP_IDLE_MS = 70000;

async function keep(cache, sha, expectedBytes, stream, type) {
  const reader = stream.getReader();
  const hasTimers = typeof setTimeout === 'function' && typeof clearTimeout === 'function';
  let body;
  let timer;
  const readNext = () => {
    if (!hasTimers) return reader.read();
    clearTimeout(timer);
    let timedOut = false;
    const stall = new Promise((_, reject) => {
      timer = setTimeout(() => {
        timedOut = true;
        reader.cancel().catch(() => {});
        reject(new Error('cache stream stalled'));
      }, KEEP_IDLE_MS);
    });
    return Promise.race([reader.read(), stall]).finally(() => {
      clearTimeout(timer);
      if (timedOut) reader.cancel().catch(() => {});
    });
  };
  try {
    if (expectedBytes !== null) {
      body = new Uint8Array(expectedBytes);
      let offset = 0;
      for (;;) {
        const {done, value} = await readNext();
        if (done) break;
        if (offset + value.byteLength > expectedBytes) {
          reader.cancel().catch(() => {});
          return;
        }
        body.set(value, offset);
        offset += value.byteLength;
      }
      if (offset !== expectedBytes) return;
    } else {
      const chunks = [];
      let size = 0;
      for (;;) {
        const {done, value} = await readNext();
        if (done) break;
        if (size + value.byteLength > MAX_CACHE_BYTES) {
          reader.cancel().catch(() => {});
          return;
        }
        chunks.push(value); size += value.byteLength;
      }
      body = new Uint8Array(size);
      let offset = 0;
      for (const chunk of chunks) { body.set(chunk, offset); offset += chunk.byteLength; }
      chunks.length = 0;
    }
  } finally {
    if (hasTimers) clearTimeout(timer);
  }
  // A file from a different build (a deploy mid-load) is served but never kept.
  if (hex(await crypto.subtle.digest('SHA-256', body)) !== sha) return;
  await cache.put(cacheKey(sha), new Response(body, {
    headers: {'Content-Type': type, 'Content-Length': String(body.byteLength)},
  }));
}

self.addEventListener('fetch', event => {
  if (new URL(event.request.url).origin !== self.location.origin) return;
  event.respondWith(serve(event));
});
