/* GTH 서비스 워커 — 폰 알림을 받아서 화면에 띄워줘 */
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));

self.addEventListener('push', e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch { d = { title: 'GTH', body: e.data ? e.data.text() : '' }; }
  e.waitUntil((async () => {
    await self.registration.showNotification(d.title || 'GTH', {
      body: d.body || '',
      icon: 'icons/icon-192.png',
      badge: 'icons/icon-192.png',
      tag: d.tag || undefined,
      data: { url: d.url || './' }
    });
    // 열려 있는 앱 화면이 있으면 바로 새로고침하라고 알려줌
    const wins = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    wins.forEach(w => w.postMessage({ type: 'gth-push' }));
    if (self.navigator && self.navigator.setAppBadge) { try { await self.navigator.setAppBadge(); } catch {} }
  })());
});

self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil((async () => {
    const wins = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const w of wins) { if ('focus' in w) { w.postMessage({ type: 'gth-open-alerts' }); return w.focus(); } }
    return self.clients.openWindow((e.notification.data && e.notification.data.url) || './');
  })());
});
