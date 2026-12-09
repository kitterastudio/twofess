// Twofess service worker (2026-12-08): ЗӨВХӨН мэдэгдэл. Хуудас, файлыг кэшлэхгүй (шинэчлэл шууд хүрнэ).
// Мэдэгдлийг серверийн push үйлчилгээ илгээнэ: {title, body, url, tag}. Хариултын бичвэр хэзээ ч ирэхгүй.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));

self.addEventListener('push', e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (err) { d = { body: e.data ? e.data.text() : '' }; }
  e.waitUntil(self.registration.showNotification(d.title || 'Twofess', {
    body: d.body || 'Шинэ мэдэгдлээ нээгээд хараарай.',
    icon: 'icon-192.png',
    badge: 'icon-192.png',
    tag: d.tag || 'twofess',
    renotify: true,
    data: { url: d.url || './' }
  }));
});

self.addEventListener('notificationclick', e => {
  e.notification.close();
  const url = new URL((e.notification.data && e.notification.data.url) || './', self.registration.scope).href;
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(list => {
    for (const c of list) {
      if (c.url.startsWith(self.registration.scope) && 'focus' in c) { c.postMessage('tf-refresh'); return c.focus(); }
    }
    return self.clients.openWindow(url);
  }));
});
