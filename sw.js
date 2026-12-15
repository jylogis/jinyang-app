// 진양 기사앱 서비스워커: 항상 최신 버전을 먼저 받고, 인터넷이 끊기면 저장해 둔 화면을 보여줘요.
var CACHE = 'jinyang-app-v45';
self.addEventListener('install', function (e) { e.waitUntil(self.skipWaiting()); });
self.addEventListener('message', function (e) { if (e.data && e.data.type === 'SKIP_WAITING') self.skipWaiting(); });
self.addEventListener('activate', function (e) {
  // 예전 버전 저장본은 지우기
  e.waitUntil(caches.keys().then(function (ks) { return Promise.all(ks.filter(function (k) { return k !== CACHE; }).map(function (k) { return caches.delete(k); })); }).then(function () { return self.clients.claim(); }));
});
self.addEventListener('fetch', function (e) {
  var req = e.request;
  if (req.method !== 'GET') return;
  // 앱 자기 파일만 다뤄요. 서버(Supabase)·외부 요청은 손대지 않고, 저장도 안 해요 (금액 등 자료가 기기에 남지 않게)
  if (new URL(req.url).origin !== self.location.origin) return;
  e.respondWith(
    fetch(req.url, { cache: 'no-cache', credentials: 'same-origin' }).then(function (res) {
      if (res.ok) { var copy = res.clone(); caches.open(CACHE).then(function (c) { c.put(req, copy); }); }
      return res;
    }).catch(function () { return caches.match(req); })
  );
});

// 알림을 누르면 앱을 열어요
self.addEventListener('notificationclick', function (e) {
  e.notification.close();
  var url = (e.notification.data && e.notification.data.url) || './?source=noti';
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (list) {
    for (var i = 0; i < list.length; i++) { if ('focus' in list[i]) return list[i].focus(); }
    return self.clients.openWindow(url);
  }));
});

// 서버에서 보낸 알림 받기
self.addEventListener('push', function (e) {
  var d = {};
  try { d = e.data ? e.data.json() : {}; } catch (x) { d = { body: e.data ? e.data.text() : '' }; }
  e.waitUntil(self.registration.showNotification(d.title || '진양로지스틱스', {
    body: d.body || '', icon: 'icon-192-v2.png', badge: 'badge-96-v2.png', tag: d.tag || undefined,
    renotify: !!d.tag, vibrate: [200, 100, 200], data: { url: d.url || './?source=noti' }
  }));
});
