// Bill Watch service worker: the app works offline; data is network-first.
// Change CACHE when you edit index.html so phones pick up the new version.
const CACHE = "billwatch-v24";
const SHELL = ["./", "index.html", "faq.html", "participate.html", "manifest.webmanifest", "icons/icon-192.png", "icons/icon-512.png",
               "brand/aigpi-logo-600.png", "brand/aigpi-logo.png", "brand/emblem-64.png"];

self.addEventListener("install", e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});
self.addEventListener("activate", e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener("fetch", e => {
  const url = new URL(e.request.url);
  if (url.origin !== location.origin || e.request.method !== "GET") return;
  const p = url.pathname;
  if (p.endsWith(".json") || p.endsWith("config.js") || p.endsWith("/") || p.endsWith("index.html")) {
    // Network first; fall back to the last copy when offline.
    const cacheKey = p.split("/").pop() || "./";
    e.respondWith(fetch(e.request).then(r => {
      if (r.ok) { const copy = r.clone(); caches.open(CACHE).then(c => c.put(cacheKey, copy)); }
      return r;
    }).catch(() => caches.match(cacheKey)));
    return;
  }
  e.respondWith(caches.match(e.request).then(hit => hit || fetch(e.request)));
});

// App alerts: show the notification the 4-hour update sent, and open the bill when it's tapped.
self.addEventListener("push", e => {
  let m = {};
  try { m = e.data ? e.data.json() : {}; } catch (err) { m = {body: e.data ? e.data.text() : ""}; }
  const scope = self.registration.scope;
  const url = typeof m.url === "string" && m.url.startsWith(scope) ? m.url : scope;   // only ever open Bill Watch
  e.waitUntil(self.registration.showNotification(String(m.title || "Bill Watch").slice(0, 120), {
    body: String(m.body || "A bill you follow changed.").slice(0, 300),
    tag: String(m.tag || "billwatch"), renotify: true,
    icon: "icons/icon-192.png", badge: "brand/emblem-64.png", data: {url}
  }));
});
self.addEventListener("notificationclick", e => {
  e.notification.close();
  const url = (e.notification.data && e.notification.data.url) || self.registration.scope;
  e.waitUntil(clients.matchAll({type: "window", includeUncontrolled: true}).then(list => {
    for (const c of list) if (c.url.startsWith(self.registration.scope) && "navigate" in c) return c.navigate(url).then(w => w && w.focus());
    return clients.openWindow(url);
  }));
});
