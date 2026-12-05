// Uygulama simgelerini sitedeki logodan (server/public/assets/logo.svg) üretir.
// Yalnızca geliştirici makinesinde çalıştırılır, çıktılar depoya eklenir:
//   cd app && node tool/simgeler.js
// Gerekenler: Node.js, Playwright (Chromium) ve Python Pillow (iOS simgelerinden saydamlığı kaldırmak için).
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const RENK = { deniz: '#0B4F4A', turkuaz: '#17A398', simit: '#F6C445', beyaz: '#FFFFFF' };
const PIN = 'M24 3C13.5 3 6 10.8 6 20.6 6 33.4 24 46 24 46s18-12.6 18-25.4C42 10.8 34.5 3 24 3z';
const EV = 'M24 12.5 14.5 21h2.7v9.5h13.6V21h2.7z';

// Logonun kendisi (48x48 birim)
const logo = `<path fill="${RENK.deniz}" d="${PIN}"/><path fill="${RENK.beyaz}" d="${EV}"/><circle cx="24" cy="24.6" r="2.6" fill="${RENK.simit}"/>`;
// Tek renk siluet: ev oyuk, nokta dolu (Android bildirim ve temalı simge)
const siluet = `<path fill="#fff" fill-rule="evenodd" d="${PIN} ${EV}"/><circle cx="24" cy="24.6" r="2.6" fill="#fff"/>`;

// Pini merkeze alıp ölçekler. Pin dikey olarak 3-46 aralığında, merkezi ~24.5
const ortala = (icerik, kutu, olcek) =>
  `<g transform="translate(${kutu / 2} ${kutu / 2}) scale(${olcek}) translate(-24 -24.5)">${icerik}</g>`;

const svg = (kutu, govde) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${kutu} ${kutu}">${govde}</svg>`;

const tasarim = {
  // iOS ve maskelenebilir web: tam kare zemin (köşeleri sistem yuvarlar)
  kare: svg(48, `<rect width="48" height="48" fill="${RENK.turkuaz}"/>${ortala(logo, 48, 0.68)}`),
  // Web maskelenebilir: içerik %80 güvenli alanda
  maskeli: svg(48, `<rect width="48" height="48" fill="${RENK.turkuaz}"/>${ortala(logo, 48, 0.58)}`),
  // Android 7 ve web "any": yuvarlatılmış kare
  yuvarlak: svg(48, `<rect width="48" height="48" rx="10" fill="${RENK.turkuaz}"/>${ortala(logo, 48, 0.68)}`),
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
  await tarayici.close();
  // App Store saydam simgeyi reddeder: iOS dosyalarını opak RGB'ye çevir
  execFileSync('python3', ['-c', `
import sys
from PIL import Image
for f in sys.argv[1:]:
    im = Image.open(f).convert('RGBA'); bg = Image.new('RGB', im.size, '${RENK.turkuaz}'); bg.paste(im, mask=im.split()[3]); bg.save(f)
`, ...iosDosyalar]);
  console.log(`${isler.length} simge üretildi.`);
})();
