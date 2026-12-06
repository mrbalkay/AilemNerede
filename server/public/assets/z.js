// Ailem Nerede? çerezsiz sayım: görüntülemeyi "tarayıcıda açıldı" diye onaylar. Kişisel veri göndermez.
(function () {
  if (navigator.doNotTrack === '1' || navigator.globalPrivacyControl) return;
  var s = document.currentScript, v = s && s.getAttribute('data-v'), d = new URLSearchParams();
  if (v) d.set('v', v); else d.set('p', location.pathname);
  if (navigator.sendBeacon) navigator.sendBeacon('/z', d);
  else fetch('/z', { method: 'POST', body: d, keepalive: true });
})();
