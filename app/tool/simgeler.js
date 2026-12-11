// Uygulama simgelerini ve açılış ekranı görsellerini sitedeki logodan
// (server/public/assets/logo.svg) ve sitenin başlık yazı tipinden (Bricolage) üretir.
// Yalnızca geliştirici makinesinde çalıştırılır, çıktılar depoya eklenir:
//   cd app && node tool/simgeler.js
// Gerekenler: Node.js, Playwright (Chromium) ve Python Pillow (iOS simgelerinden saydamlığı kaldırmak için).
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');

// "Sıcak yuva" (1.2.6): derin geçişli konum işareti, yumuşak köşeli ev, pencerede sıcak ışık.
// Renkler uygulamadaki Renk (lib/theme.dart) ve sitenin site.css'i ile aynı.
const RENK = { gece: '#073B37', deniz2: '#0E5C55', turkuaz: '#0A7A70', parlak: '#1FBFA8', isik: '#F6B93B', isikAcik: '#FFE08A', beyaz: '#FFFFFF' };
const PIN = 'M24 3C13.5 3 6 10.8 6 20.6 6 33.4 24 46 24 46s18-12.6 18-25.4C42 10.8 34.5 3 24 3z';
const EV = 'M24 11.2c.55 0 1.1.18 1.55.56l7.07 5.95c.56.5.88 1.18.88 1.92V27.8a2.17 2.17 0 0 1-2.17 2.17H16.67a2.17 2.17 0 0 1-2.17-2.17v-8.17c0-.74.32-1.43.88-1.92l7.07-5.95c.45-.38 1-.56 1.55-.56z';
const PENCERE = { cx: 24, cy: 22.1, r: 3.45 };

// Geçiş tanımları (her SVG'ye eklenir; kimlikler sabit)
const tanimlar = `<defs>
<linearGradient id="zemin" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${RENK.parlak}"/><stop offset="1" stop-color="${RENK.turkuaz}"/></linearGradient>
<linearGradient id="pin" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${RENK.deniz2}"/><stop offset="1" stop-color="${RENK.gece}"/></linearGradient>
<radialGradient id="isik"><stop offset="0" stop-color="${RENK.isikAcik}"/><stop offset="1" stop-color="${RENK.isik}"/></radialGradient>
</defs>`;

// Logonun kendisi (48x48 birim)
const logo = `<path fill="url(#pin)" d="${PIN}"/><path fill="${RENK.beyaz}" d="${EV}"/><circle cx="${PENCERE.cx}" cy="${PENCERE.cy}" r="${PENCERE.r}" fill="url(#isik)"/>`;
// Tek renk siluet: ev oyuk, pencere dolu (Android bildirim ve temalı simge)
const siluet = `<path fill="#fff" fill-rule="evenodd" d="${PIN} ${EV}"/><circle cx="${PENCERE.cx}" cy="${PENCERE.cy}" r="${PENCERE.r}" fill="#fff"/>`;

// Pini merkeze alıp ölçekler. Pin dikey olarak 3-46 aralığında, merkezi ~24.5
const ortala = (icerik, kutu, olcek) =>
  `<g transform="translate(${kutu / 2} ${kutu / 2}) scale(${olcek}) translate(-24 -24.5)">${icerik}</g>`;

const svg = (kutu, govde) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${kutu} ${kutu}">${tanimlar}${govde}</svg>`;

const tasarim = {
  // iOS ve maskelenebilir web: tam kare zemin (köşeleri sistem yuvarlar)
  kare: svg(48, `<rect width="48" height="48" fill="url(#zemin)"/>${ortala(logo, 48, 0.68)}`),
  // Web maskelenebilir: içerik %80 güvenli alanda
  maskeli: svg(48, `<rect width="48" height="48" fill="url(#zemin)"/>${ortala(logo, 48, 0.58)}`),
  // Android 7 ve web "any": yuvarlatılmış kare
  yuvarlak: svg(48, `<rect width="48" height="48" rx="10" fill="url(#zemin)"/>${ortala(logo, 48, 0.68)}`),
  // Android 8+ uyarlanabilir simge ön katmanı (108dp, görünen alan ortadaki 72dp)
  on: svg(108, ortala(logo, 108, 1.03)),
  tekrenk: svg(108, ortala(siluet, 108, 1.03)),
  // Android durum çubuğu bildirim simgesi (24dp, beyaz siluet)
  bildirim: svg(48, ortala(siluet, 48, 1.0)),
};

const kok = path.resolve(__dirname, '..');
const res = path.join(kok, 'android/app/src/main/res');
const yogunluk = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
const isler = [];
for (const [ad, k] of Object.entries(yogunluk)) {
  isler.push([tasarim.yuvarlak, 48 * k, `${res}/mipmap-${ad}/ic_launcher.png`]);
  isler.push([tasarim.on, 108 * k, `${res}/mipmap-${ad}/ic_launcher_foreground.png`]);
  isler.push([tasarim.tekrenk, 108 * k, `${res}/mipmap-${ad}/ic_launcher_monochrome.png`]);
  isler.push([tasarim.bildirim, 24 * k, `${res}/drawable-${ad}/ic_notification.png`]);
}
const ios = path.join(kok, 'ios/Runner/Assets.xcassets/AppIcon.appiconset');
const iosDosyalar = [];
for (const im of JSON.parse(fs.readFileSync(`${ios}/Contents.json`, 'utf8')).images) {
  const px = Math.round(parseFloat(im.size) * parseInt(im.scale));
  const f = `${ios}/${im.filename}`;
  if (!iosDosyalar.includes(f)) { iosDosyalar.push(f); isler.push([tasarim.kare, px, f]); }
}
isler.push([tasarim.yuvarlak, 32, `${kok}/web/favicon.png`]);
isler.push([tasarim.yuvarlak, 192, `${kok}/web/icons/Icon-192.png`]);
isler.push([tasarim.yuvarlak, 512, `${kok}/web/icons/Icon-512.png`]);
isler.push([tasarim.maskeli, 192, `${kok}/web/icons/Icon-maskable-192.png`]);
isler.push([tasarim.maskeli, 512, `${kok}/web/icons/Icon-maskable-512.png`]);

(async () => {
  const tarayici = await chromium.launch();
  const sayfa = await tarayici.newPage();
  for (const [kaynak, px, hedef] of isler) {
    await sayfa.setViewportSize({ width: px, height: px });
    await sayfa.setContent(`<style>html,body{margin:0;background:transparent}svg{display:block;width:${px}px;height:${px}px}</style>${kaynak}`);
    fs.mkdirSync(path.dirname(hedef), { recursive: true });
    await sayfa.locator('svg').screenshot({ path: hedef, omitBackground: true });
  }
  await acilisUret(tarayici);
  await tarayici.close();
  // App Store saydam simgeyi reddeder: iOS dosyalarını opak RGB'ye çevir
  execFileSync('python3', ['-c', `
import sys
from PIL import Image
for f in sys.argv[1:]:
    im = Image.open(f).convert('RGBA'); bg = Image.new('RGB', im.size, '${RENK.turkuaz}'); bg.paste(im, mask=im.split()[3]); bg.save(f)
`, ...iosDosyalar]);
  console.log(`${isler.length} simge ve açılış ekranı görselleri üretildi.`);
})();

// --- Açılış ekranı ---------------------------------------------------------
// Turkuaz (Renk.turkuaz) düz zemin üzerinde logo ve altında "Ailem Nerede?" yazısı. Aynı görsel
// Android 11 ve öncesi, iOS, Flutter'ın ilk ekranı ve web'de kullanılır; böylece
// yerel açılış ekranından uygulamaya geçişte görüntü kaymaz.
const fontDosyasi = path.resolve(kok, '../server/public/assets/fonts/bricolage-grotesque-latin-standard-normal.woff2');
const fontYuz = () => `@font-face{font-family:Marka;src:url(data:font/woff2;base64,${fs.readFileSync(fontDosyasi).toString('base64')}) format("woff2");font-weight:200 800}`;
const yazi = (px) => `<div style="font:700 ${px}px/1 Marka;letter-spacing:-0.01em;color:#fff;white-space:nowrap">Ailem Nerede?</div>`;
const logoSvg = (px) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="2 2 44 44" width="${px}" height="${px}">${tanimlar}${logo}</svg>`;

const ACILIS = { en: 240, boy: 176 }; // dp
const acilisHtml = `<div style="width:${ACILIS.en}px;height:${ACILIS.boy}px;display:flex;flex-direction:column;align-items:center;justify-content:space-between">${logoSvg(116)}${yazi(34)}</div>`;
const marka = { en: 200, boy: 80 }; // Android 12+ alt marka görseli üst sınırı
const markaHtml = `<div style="width:${marka.en}px;height:${marka.boy}px;display:flex;align-items:center;justify-content:center">${yazi(30)}</div>`;
// Android 12+ simgesi: 288dp tuval, içerik ortadaki 192dp dairenin içinde
const simge12Html = `<div style="width:288px;height:288px">${svg(288, ortala(logo, 288, 3.26))}</div>`;

async function acilisUret(tarayici) {
  const isler = [];
  for (const [ad, k] of Object.entries(yogunluk)) {
    isler.push([acilisHtml, k, `${res}/drawable-${ad}/acilis.png`]);
    isler.push([simge12Html, k, `${res}/drawable-${ad}/acilis_simge.png`]);
    isler.push([markaHtml, k, `${res}/drawable-${ad}/acilis_marka.png`]);
  }
  const launch = path.join(kok, 'ios/Runner/Assets.xcassets/LaunchImage.imageset');
  isler.push([acilisHtml, 1, `${launch}/LaunchImage.png`]);
  isler.push([acilisHtml, 2, `${launch}/LaunchImage@2x.png`]);
  isler.push([acilisHtml, 3, `${launch}/LaunchImage@3x.png`]);
  isler.push([acilisHtml, 1, `${kok}/assets/marka/acilis.png`]);
  isler.push([acilisHtml, 2, `${kok}/assets/marka/2.0x/acilis.png`]);
  isler.push([acilisHtml, 3, `${kok}/assets/marka/3.0x/acilis.png`]);
  isler.push([acilisHtml, 2, `${kok}/web/acilis.png`]);
  for (const [html, olcek, hedef] of isler) {
    const ctx = await tarayici.newContext({ deviceScaleFactor: olcek, viewport: { width: 400, height: 400 } });
    const s = await ctx.newPage();
    await s.setContent(`<style>${fontYuz()}html,body{margin:0;background:transparent}svg{display:block}</style><div id="k" style="display:inline-block">${html}</div>`);
    const yuklendi = await s.evaluate(async () => (await document.fonts.load('700 34px Marka')).length > 0);
    if (!yuklendi) throw new Error('Marka yazı tipi yüklenemedi: ' + fontDosyasi);
    fs.mkdirSync(path.dirname(hedef), { recursive: true });
    await s.locator('#k').screenshot({ path: hedef, omitBackground: true });
    await ctx.close();
  }
}
