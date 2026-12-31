'use strict';

// InsideTeam service worker. Flutter's generated flutter_service_worker.js only
// unregisters itself, so offline support lives here.
//
// Strategy: network first, so a new deployment shows up on the next load, with
// the last good copy used when the network is down or too slow.
const CACHE = 'insideteam-v3';
const NETWORK_TIMEOUT_MS = 5000;
const FONT_HOST = 'fonts.gstatic.com';
const SHELL = new URL('./', self.registration.scope).href;

// Only app files and fonts are stored. Backend (Supabase) traffic is never
// intercepted, so business data and auth responses are not cached here.
function isCacheable(url) {
  return url.href.startsWith(self.registration.scope) || url.hostname === FONT_HOST;
}

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE).then((cache) => cache.add(SHELL)).then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(
        keys.filter((k) => k.startsWith('insideteam-') && k !== CACHE).map((k) => caches.delete(k))
      ))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const { request } = event;
  if (request.method !== 'GET' || request.headers.has('range')) return;
  const url = new URL(request.url);
  if (!isCacheable(url)) return;

  const key = request.mode === 'navigate' ? SHELL : request.url;
  // Font URLs are versioned and never change.
  const respond = url.hostname === FONT_HOST ? cacheFirst : networkFirst;
  event.respondWith(respond(event, key));
});

// The first page load starts before this worker is in control. The page reports
// what it loaded so the app also works offline after a single visit.
self.addEventListener('message', (event) => {
  if (!event.data || event.data.type !== 'CACHE_URLS') return;
  event.waitUntil(
    caches.open(CACHE).then((cache) => Promise.all(
      event.data.urls
        .filter((u) => isCacheable(new URL(u)))
        .map(async (u) => {
          if (!(await cache.match(u))) await cache.add(u).catch(() => {});
        })
    ))
  );
});

async function fetchAndStore(event, key) {
  const response = await fetch(event.request);
  if (response.ok) {
    const copy = response.clone();
    event.waitUntil(caches.open(CACHE).then((cache) => cache.put(key, copy)).catch(() => {}));
  }
  return response;
}

async function cacheFirst(event, key) {
  return (await caches.match(key)) || fetchAndStore(event, key);
}

async function networkFirst(event, key) {
  const network = fetchAndStore(event, key);
  network.catch(() => {}); // Handled below; avoids an unhandled rejection.
  const cached = await caches.match(key);
  if (!cached) return network;

  let timer;
  const timeout = new Promise((resolve) => {
    timer = setTimeout(() => resolve(cached), NETWORK_TIMEOUT_MS);
  });
  try {
    const response = await Promise.race([network, timeout]);
    return response.status >= 500 ? cached : response;
  } catch (_) {
    return cached;
  } finally {
    clearTimeout(timer);
  }
}
