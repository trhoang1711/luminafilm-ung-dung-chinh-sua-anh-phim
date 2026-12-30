// Chạy được khi mất mạng. Trang: ưu tiên bản mới trên mạng. vendor/ (AI ~15MB): tải một lần rồi dùng lại.
// Khi thay file trong vendor/, tăng số ở VENDOR.
const PAGE = "lumina-page", VENDOR = "lumina-vendor-1";
const FILES = ["./", "ai.js", "manifest.webmanifest", "apple-touch-icon.png", "icon-512.png"];

self.addEventListener("install", e => e.waitUntil(caches.open(PAGE).then(c => c.addAll(FILES)).then(() => self.skipWaiting())));
self.addEventListener("activate", e => e.waitUntil(caches.keys()
  .then(keys => Promise.all(keys.filter(k => k.startsWith("lumina-") && k !== PAGE && k !== VENDOR).map(k => caches.delete(k))))
  .then(() => self.clients.claim())));
self.addEventListener("fetch", e => {
  const url = new URL(e.request.url);
  if (e.request.method !== "GET" || url.origin !== location.origin) return;
  const vendor = /\/(vendor|fonts)\//.test(url.pathname); // ít đổi: tải một lần rồi dùng lại
  e.respondWith((async () => {
    const cache = await caches.open(vendor ? VENDOR : PAGE), hit = await cache.match(e.request, { ignoreSearch: true });
    if (vendor && hit) return hit;
    try {
      const res = await fetch(e.request);
      if (res.ok) e.waitUntil(cache.put(e.request, res.clone()));
      return res;
    } catch (err) { if (hit) return hit; throw err; }
  })());
});
