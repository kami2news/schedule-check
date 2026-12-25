// プッシュ通知の受け取り口（Service Worker）。
// Railway のサーバーから届いた通知を、アプリを閉じていても表示する。
'use strict';

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('push', (event) => {
  let d = {};
  try {
    d = event.data ? event.data.json() : {};
  } catch (_) {
    d = { body: event.data ? event.data.text() : '' };
  }
  event.waitUntil(
    self.registration.showNotification(d.title || 'スケジュール確認', {
      body: d.body || '',
      tag: d.tag || undefined,
      icon: 'icons/Icon-192.png',
      badge: 'icons/Icon-192.png',
      // 「完了にする」「10分後に再通知」（ボタンを出せない端末では出ない。iPhone など）
      actions: Array.isArray(d.actions) ? d.actions.slice(0, 2) : [],
      data: { url: d.url || './', act: d.act || null },
    }),
  );
});

// 通知を押したら、開いているアプリを前に出す（なければ開く）。
// ボタン（完了にする・10分後に再通知）なら、アプリを開かずにサーバーへ伝える
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const data = event.notification.data || {};
  if (event.action && data.act && data.act.endpoint) {
    event.waitUntil(
      fetch(data.act.endpoint, {
        method: 'POST',
        // text/plain にすると、事前確認（CORS の OPTIONS）なしで送れる
        headers: { 'content-type': 'text/plain' },
        body: JSON.stringify({ token: data.act.token, action: event.action }),
      }).catch(() =>
        self.registration.showNotification('操作できませんでした', {
          body: 'アプリを開いて操作してください',
          icon: 'icons/Icon-192.png',
          data: { url: data.url || './' },
        }),
      ),
    );
    return;
  }
  const url = data.url || './';
  event.waitUntil(
    (async () => {
      const all = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      for (const c of all) {
        if ('focus' in c) return c.focus();
      }
      return self.clients.openWindow(url);
    })(),
  );
});
