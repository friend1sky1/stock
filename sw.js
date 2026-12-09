/* 做T计算器 Service Worker
   目标：手机上可安装、断网能打开外壳；但不制造「旧页面」问题。
   原则：
   1) 页面导航 → 网络优先，失败才用缓存（保证更新能立刻生效）
   2) 静态资源 → 先给缓存、后台悄悄更新（stale-while-revalidate）
   3) /cloud 云通道与所有跨域请求（腾讯行情等）一律不接管、不缓存
*/
const VERSION = 'tcalc-20261210-1';
const SHELL = [
  '/',
  '/index.html',
  '/overview.html',
  '/recover.html',
  '/clear.html',
  '/stock_names.js',
  '/supabase.min.js',
  '/manifest.webmanifest',
  '/favicon.ico',
  '/icons/icon-192.png',
  '/icons/icon-512.png'
];

self.addEventListener('install', function (e) {
  e.waitUntil(
    caches.open(VERSION).then(function (c) {
      return Promise.all(SHELL.map(function (u) {
        return c.add(new Request(u, { cache: 'reload' })).catch(function () { /* 单个失败不影响安装 */ });
      }));
    }).then(function () { return self.skipWaiting(); })
  );
});

self.addEventListener('activate', function (e) {
  e.waitUntil(
    caches.keys().then(function (keys) {
      return Promise.all(keys.map(function (k) { if (k !== VERSION) return caches.delete(k); }));
    }).then(function () { return self.clients.claim(); })
  );
});

self.addEventListener('fetch', function (e) {
  const req = e.request;
  if (req.method !== 'GET') return;                       // 写操作一律直连

  let url;
  try { url = new URL(req.url); } catch (err) { return; }
  if (url.origin !== self.location.origin) return;        // 跨域（行情接口等）不接管
  if (url.pathname.indexOf('/cloud') === 0) return;       // 云通道绝不缓存

  // 页面导航：网络优先，断网回落到缓存的首页
  if (req.mode === 'navigate') {
    e.respondWith(
      fetch(req).then(function (res) {
        const copy = res.clone();
        caches.open(VERSION).then(function (c) { c.put(req, copy); });
        return res;
      }).catch(function () {
        return caches.match(req).then(function (hit) {
          return hit || caches.match('/index.html');
        });
      })
    );
    return;
  }

  // 静态资源：先给缓存，后台更新
  e.respondWith(
    caches.match(req).then(function (hit) {
      const network = fetch(req).then(function (res) {
        if (res && res.status === 200) {
          const copy = res.clone();
          caches.open(VERSION).then(function (c) { c.put(req, copy); });
        }
        return res;
      }).catch(function () { return hit; });
      return hit || network;
    })
  );
});
