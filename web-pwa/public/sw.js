const CACHE_NAME = 'vietdo-gnav-v66-cockpithud-geodesy';
const SHELL_ASSETS = ['/', '/manifest.webmanifest', '/icon-1024.png'];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(SHELL_ASSETS)).then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k)))).then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);
  // Chỉ xử lý tài nguyên cùng origin; để trình duyệt tải trực tiếp CDN ảnh vệ tinh qua HTTP/2 cache gốc nhanh tối đa
  if (event.request.method !== 'GET' || url.origin !== self.location.origin || url.pathname.startsWith('/api/')) {
    return;
  }
  event.respondWith(
    fetch(event.request).catch(() => caches.match(event.request))
  );
});
