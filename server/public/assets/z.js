// Ailem Nerede? çerezsiz sayım: görüntülemeyi "tarayıcıda açıldı" diye onaylar. Kişisel veri göndermez.
// Web uygulaması kabuğunda (data-v yok) yol, gelinen sitenin adresi ve utm_source da gönderilir;
// sunucu yalnızca gelinen sitenin alan adını saklar.
(function () {
  if (navigator.doNotTrack === '1' || navigator.globalPrivacyControl) return;
  var s = document.currentScript, v = s && s.getAttribute('data-v'), d = new URLSearchParams();
  if (v) {
    d.set('v', v);
  } else {
    d.set('p', location.pathname);
    if (document.referrer) d.set('r', document.referrer);
    var u = new URLSearchParams(location.search).get('utm_source');
    if (u) d.set('u', u);
  }
  if (navigator.sendBeacon) navigator.sendBeacon('/z', d);
  else fetch('/z', { method: 'POST', body: d, keepalive: true });
})();
