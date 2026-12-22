/* GTH 서비스 워커 — 폰 알림을 받아서 화면에 띄워줘 */
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));

async function statusOn() {
  try { const c = await caches.open('gth-settings'); const r = await c.match('status-on'); return r ? (await r.text()) === '1' : false; }
  catch { return false; }
}

self.addEventListener('push', e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch { d = { title: 'GTH', body: e.data ? e.data.text() : '' }; }
  e.waitUntil((async () => {
    // 1) 이번 소식 알림
    await self.registration.showNotification(d.title || 'GTH', {
      body: d.body || '',
      icon: 'icons/icon-192.png',
      badge: 'icons/icon-192.png',
      tag: d.tag || undefined,
      renotify: !!d.tag,          // 같은 tag여도 매번 배너로 떠오르게
      vibrate: [90, 50, 90],
      requireInteraction: false,
      data: { url: d.url || './' }
    });
    // 2) 알림창 현황 (설정에서 켰을 때만): 같은 tag로 덮어써서 항상 최신 현황 하나만
    if (await statusOn()) {
      const old = await self.registration.getNotifications({ tag: 'gth-status' });
      old.forEach(n => n.close());
      if (d.status && d.status.title) {
        await self.registration.showNotification(d.status.title, {
          body: d.status.body || '', tag: 'gth-status', silent: true, renotify: false,
          icon: 'icons/icon-192.png', badge: 'icons/icon-192.png', data: { url: './', status: true }
        });
      }
    }
    // 열려 있는 앱 화면에 새로고침하라고 알려줌
    const wins = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    wins.forEach(w => w.postMessage({ type: 'gth-push' }));
    if (self.navigator && self.navigator.setAppBadge) { try { await self.navigator.setAppBadge(); } catch {} }
  })());
});

self.addEventListener('notificationclick', e => {
  const isStatus = e.notification.data && e.notification.data.status;
  if (!isStatus) e.notification.close();
  e.waitUntil((async () => {
    const wins = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const w of wins) { if ('focus' in w) { if (!isStatus) w.postMessage({ type: 'gth-open-alerts' }); return w.focus(); } }
    return self.clients.openWindow((e.notification.data && e.notification.data.url) || './');
  })());
});
