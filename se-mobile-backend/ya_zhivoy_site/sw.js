/* ==========================================================
   SERVICE WORKER приложения «Я живой».
   Это маленькая программа, которую браузер запускает отдельно от страницы.
   Она сохраняет файлы приложения в памяти телефона, поэтому приложение
   открывается сразу и работает без интернета.
   VERSION и FILES подставляет build.py при сборке: когда сайт меняется,
   меняется и VERSION, и телефон сам скачивает новую версию.
   ========================================================== */
const VERSION = "5da716934a";
const FILES = ["./", "manifest.webmanifest", "poster.html", "qrcode.js", "icons/apple-touch-icon.png", "icons/icon-192.png", "icons/icon-512.png", "icons/maskable-192.png", "icons/maskable-512.png", "icons/sc-found.png", "icons/sc-help.png", "icons/sc-pets.png", "icons/sc-visit.png", "img/about.webp", "img/aktos.webp", "img/alisa.webp", "img/altay.webp", "img/ayka.webp", "img/bars.webp", "img/bayan.webp", "img/hand.webp", "img/hero1.webp", "img/hero2.webp", "img/hero3.webp", "img/iriska.webp", "img/lyusya.webp", "img/marta.webp", "img/maska.webp", "img/mysh.webp", "img/owner.webp", "img/quiz.webp", "img/quote.webp", "img/rex.webp", "img/sneg.webp", "img/street.webp", "img/tigr.webp", "img/tima.webp", "img/walk.webp", "img/zhuldyz.webp"];
const APP_CACHE = "yz-app-" + VERSION;   // файлы этой версии приложения
const FONT_CACHE = "yz-fonts";           // шрифты Google: сохраняются при первом запуске с интернетом

/* Установка: сохраняем все файлы приложения в память.
   cache: "no-cache" значит «спросить сервер, не изменился ли файл»: свежий файл
   скачивается заново, а уже скачанный страницей берётся из кэша браузера без повторной загрузки */
self.addEventListener("install", event => {
  event.waitUntil(
    caches.open(APP_CACHE)
      .then(cache => cache.addAll(FILES.map(f => new Request(f, { cache: "no-cache" }))))
      .then(() => self.skipWaiting())
  );
});

/* Новая версия включилась: удаляем файлы старых версий */
self.addEventListener("activate", event => {
  event.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(k => k.startsWith("yz-app-") && k !== APP_CACHE).map(k => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

/* Любой запрос страницы сначала ищем в памяти */
self.addEventListener("fetch", event => {
  const req = event.request;
  if (req.method !== "GET") return;
  const url = new URL(req.url);

  /* Шрифты: сразу из памяти, а в фоне обновляем */
  if (url.hostname === "fonts.googleapis.com" || url.hostname === "fonts.gstatic.com") {
    event.respondWith(fromMemoryThenUpdate(event, FONT_CACHE));
    return;
  }
  /* WhatsApp, 2ГИС, Instagram и другие сайты не трогаем */
  if (url.origin !== self.location.origin) return;

  /* Сама страница приложения: из памяти, без ожидания сети */
  if (req.mode === "navigate" && /\/(index\.html)?$/.test(url.pathname)) {
    event.respondWith(caches.match("./", { cacheName: APP_CACHE }).then(hit => hit || fetch(req)));
    return;
  }
  /* Фото, иконки, манифест, плакат и другие файлы приложения */
  event.respondWith(caches.match(req, { ignoreSearch: true }).then(hit => hit || fetch(req)));
});

function fromMemoryThenUpdate(event, cacheName) {
  return caches.open(cacheName).then(cache => cache.match(event.request).then(hit => {
    const update = fetch(event.request).then(res => {
      if (res.ok || res.type === "opaque") cache.put(event.request, res.clone());
      return res;
    });
    if (hit) { event.waitUntil(update.catch(() => {})); return hit; }
    return update.catch(() => Response.error());
  }));
}
