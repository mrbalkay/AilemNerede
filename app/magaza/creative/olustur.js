// App Store "Header and Search Results" görselleri (iOS 27+): başlık 3840x1646 (21:9), arama 3840x2560 (3:2).
// Kullanım (depo kökünden, Playwright kurulu): EKRAN=<ham ekran görüntüleri klasörü> node app/magaza/creative/olustur.js [rehber]
// Ham ekran görüntüsü: <EKRAN>/tr-1.png ve en-1.png (Harita sekmesi, 1320x2868). "rehber" Apple'ın güvenli alanını kırmızıyla çizer.
const { chromium } = require('playwright'); const fs = require('fs');
const path = require('path');
const F = path.join(__dirname, '../../../server/public/assets/fonts/') , SH = (process.env.EKRAN || '.') + '/';
const b64 = f => fs.readFileSync(f).toString('base64');
const REHBER = process.argv[2] === 'rehber';
const T = {
  tr: { ev: 'Ev', okul: 'Okul', is: 'İş', varis: 'Okula vardı', simdi: 'şimdi', kisi: ['Elif', 'Deniz', 'Can'], ekran: 'tr-1',
        baslik: 'Okula vardı mı?<br><em>Sormadan bil.</em>', alt: 'Ailen tek haritada. Varınca, ayrılınca haberin olsun.',
        cipler: ['Canlı harita', 'Varış bildirimleri', 'SOS', 'Gizli takip yok'] },
  'en-US': { ev: 'Home', okul: 'School', is: 'Work', varis: 'Arrived at School', simdi: 'now', kisi: ['Alex', 'Emma', 'Leo'], ekran: 'en-1',
        baslik: 'At school yet?<br><em>Know without asking.</em>', alt: 'Your family on one map, with alerts when they arrive or leave.',
        cipler: ['Live map', 'Arrival alerts', 'SOS', 'No hidden tracking'] },
};
// Tohumlu rastgele: iki dilde aynı harita
function rng(seed) { return () => (seed = (seed * 16807) % 2147483647) / 2147483647; }
function harita(W, H, koyu) {
  const r = rng(42), c = koyu ? { zemin: '#0B4F4A', blok: '#0F5A54', yol: '#16706A', ana: '#1F857C', su: '#08403C', park: '#11605A' }
                               : { zemin: '#E4F3F0', blok: '#D3EBE6', yol: '#FFFFFF', ana: '#FFFFFF', su: '#BFE3DE', park: '#CBEBD9' };
  let s = `<rect width="${W}" height="${H}" fill="${c.zemin}"/>`;
  // Su (alt köşeden kıvrılan bir kıyı)
  s += `<path d="M0 ${H * .78} C ${W * .18} ${H * .70}, ${W * .30} ${H * .95}, ${W * .48} ${H * .88} S ${W * .78} ${H * .80}, ${W} ${H * .93} L ${W} ${H} L 0 ${H} Z" fill="${c.su}"/>`;
  // Bloklar: ızgara, hafif kaydırılmış
  const g = 150;
  for (let x = -g; x < W + g; x += g) for (let y = -g; y < H * .86; y += g) {
    if (r() < .18) continue;
    const ox = (r() - .5) * 30, oy = (r() - .5) * 30, w = g - 26 - r() * 30, h = g - 26 - r() * 30;
    s += `<rect x="${x + ox}" y="${y + oy}" width="${w}" height="${h}" rx="10" fill="${r() < .07 ? c.park : c.blok}"/>`;
  }
  // Ara yollar ve iki ana cadde
  for (let x = 0; x < W; x += g) s += `<line x1="${x + 2}" y1="0" x2="${x - 20}" y2="${H}" stroke="${c.yol}" stroke-width="10" opacity="${koyu ? .55 : .9}"/>`;
  for (let y = 0; y < H; y += g) s += `<line x1="0" y1="${y}" x2="${W}" y2="${y + 24}" stroke="${c.yol}" stroke-width="10" opacity="${koyu ? .55 : .9}"/>`;
  s += `<path d="M -50 ${H * .30} C ${W * .30} ${H * .18}, ${W * .55} ${H * .62}, ${W + 50} ${H * .40}" stroke="${c.ana}" stroke-width="34" fill="none"/>`;
  s += `<path d="M ${W * .62} -50 C ${W * .58} ${H * .35}, ${W * .70} ${H * .55}, ${W * .66} ${H + 50}" stroke="${c.ana}" stroke-width="28" fill="none"/>`;
  return s;
}
const IKON = {
  ev: 'M12 3 2 12h3v8h5v-5h4v5h5v-8h3z',
  okul: 'M12 3 1 9l11 6 9-4.9V17h2V9zM5 13.2v4L12 21l7-3.8v-4L12 17z',
  is: 'M10 4h4a2 2 0 0 1 2 2v1h4a2 2 0 0 1 2 2v4H2V9a2 2 0 0 1 2-2h4V6a2 2 0 0 1 2-2zm0 3h4V6h-4zM2 14h20v4a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2z',
};
const yer = (x, y, ikon, ad, k) => `
  <circle cx="${x}" cy="${y}" r="${260 * k}" fill="#17A398" opacity=".16"/><circle cx="${x}" cy="${y}" r="${260 * k}" fill="none" stroke="#17A398" stroke-width="${5 * k}" stroke-dasharray="${18 * k} ${14 * k}" opacity=".7"/>
  <circle cx="${x}" cy="${y}" r="${74 * k}" fill="#fff" filter="url(#g)"/>
  <g transform="translate(${x - 44 * k} ${y - 44 * k}) scale(${3.66 * k})"><path d="${IKON[ikon]}" fill="#0B4F4A"/></g>
  <g transform="translate(${x} ${y + 128 * k})"><rect x="${-ad.length * 19 * k - 34 * k}" y="${-38 * k}" width="${ad.length * 38 * k + 68 * k}" height="${76 * k}" rx="${38 * k}" fill="#fff" filter="url(#g)"/>
  <text text-anchor="middle" y="${17 * k}" font-family="G" font-weight="800" font-size="${46 * k}" fill="#0B4F4A">${ad}</text></g>`;
const kisi = (x, y, harf, renk, ad, k, koyu) => `
  <circle cx="${x}" cy="${y}" r="${92 * k}" fill="#fff" filter="url(#g)"/><circle cx="${x}" cy="${y}" r="${78 * k}" fill="${renk}"/>
  <text x="${x}" y="${y + 30 * k}" text-anchor="middle" font-family="B" font-weight="800" font-size="${86 * k}" fill="#fff">${harf}</text>
  <text x="${x}" y="${y + 160 * k}" text-anchor="middle" font-family="G" font-weight="800" font-size="${52 * k}" fill="${koyu ? '#fff' : '#12201F'}" stroke="${koyu ? '#0B4F4A' : '#E4F3F0'}" stroke-width="${12 * k}" paint-order="stroke">${ad}</text>`;
const font = `
@font-face{font-family:B;src:url(data:font/woff2;base64,${b64(F + 'bricolage-grotesque-latin-ext-standard-normal.woff2')});font-weight:200 800;unicode-range:U+0100-02AF}
@font-face{font-family:B;src:url(data:font/woff2;base64,${b64(F + 'bricolage-grotesque-latin-standard-normal.woff2')});font-weight:200 800}
@font-face{font-family:G;src:url(data:font/woff2;base64,${b64(F + 'figtree-latin-ext-wght-normal.woff2')});font-weight:300 900;unicode-range:U+0100-02AF}
@font-face{font-family:G;src:url(data:font/woff2;base64,${b64(F + 'figtree-latin-wght-normal.woff2')});font-weight:300 900}
*{margin:0;box-sizing:border-box}body{overflow:hidden}`;
const defs = `<defs><filter id="g" x="-50%" y="-50%" width="200%" height="200%"><feDropShadow dx="0" dy="10" stdDeviation="14" flood-color="#06302D" flood-opacity=".35"/></filter></defs>`;
const rota = (pts, k) => `<path d="${pts}" fill="none" stroke="#F6C445" stroke-width="${16 * k}" stroke-linecap="round" stroke-dasharray="${2 * k} ${34 * k}"/>`;
const rehber = (x, y, w, h) => REHBER ? `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="none" stroke="red" stroke-width="6"/>` : '';

function header(t) {
  const W = 3840, H = 1646, k = 1;
  const ev = [1330, 960], okul = [2520, 720], is = [3330, 1240];
  return `<style>${font}</style><svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}">${defs}${harita(W, H, true)}
  <rect width="${W}" height="${H}" fill="url(#v)"/>
  <defs><radialGradient id="v" cx="50%" cy="50%" r="70%"><stop offset="55%" stop-color="#0B4F4A" stop-opacity="0"/><stop offset="100%" stop-color="#062F2C" stop-opacity=".75"/></radialGradient></defs>
  ${rota(`M ${ev[0]} ${ev[1]} C 1700 1000, 1950 600, ${okul[0] - 170} ${okul[1] - 115}`, k)}
  ${yer(...ev, 'ev', t.ev, k)}${yer(...okul, 'okul', t.okul, k)}${yer(...is, 'is', t.is, k)}
  ${kisi(ev[0] + 150, ev[1] - 150, t.kisi[2][0], '#E84393', t.kisi[2], .9, true)}
  ${kisi(okul[0] - 170, okul[1] - 115, t.kisi[1][0], '#27AE60', t.kisi[1], 1, true)}
  ${kisi(is[0] - 140, is[1] - 140, t.kisi[0][0], '#F5A623', t.kisi[0], .9, true)}
  <g transform="translate(1470 545)" filter="url(#g)"><rect width="690" height="150" rx="40" fill="#fff"/>
    <circle cx="80" cy="75" r="46" fill="#D6F1EE"/><g transform="translate(52 47) scale(2.33)"><path d="${IKON.okul}" fill="#0B4F4A"/></g>
    <text x="150" y="68" font-family="G" font-weight="800" font-size="44" fill="#12201F">${t.kisi[1]} · ${t.varis}</text>
    <text x="150" y="118" font-family="G" font-weight="600" font-size="36" fill="#5B6B69">📍 ${t.okul} · ${t.simdi}</text></g>
  ${rehber(1097, 493, 1646, 661)}</svg>`;
}

function search(t) {
  const W = 3840, H = 2560;
  return `<style>${font}
  .y{position:absolute;left:900px;top:835px;width:1330px;color:#0B4F4A}
  h1{font:800 168px/1.02 B;letter-spacing:-4px}h1 em{font-style:normal;color:#17A398}
  p{font:600 62px/1.25 G;margin-top:44px;color:#24413E}
  .c{margin-top:56px;display:flex;flex-wrap:wrap;gap:22px}.c span{font:800 46px G;padding:20px 36px;border-radius:60px;background:#0B4F4A;color:#fff}
  .t{position:absolute;left:2380px;top:690px;width:600px;height:1304px;border-radius:84px;overflow:hidden;border:16px solid #0B4F4A;box-shadow:0 60px 140px rgba(6,48,45,.40);background:#F3F7F6}
  .t img{width:100%;display:block}.r{position:absolute;left:836px;top:765px;width:2168px;height:1030px;outline:${REHBER ? '6px solid red' : 'none'}}</style>
  <svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" style="position:absolute">${defs}${harita(W, H, false)}
  <rect width="${W}" height="${H}" fill="url(#a)"/><defs><linearGradient id="a" x1="0" x2="1"><stop offset="0" stop-color="#E4F3F0" stop-opacity=".25"/><stop offset=".55" stop-color="#E4F3F0" stop-opacity=".92"/><stop offset=".8" stop-color="#E4F3F0" stop-opacity=".55"/><stop offset="1" stop-color="#E4F3F0" stop-opacity=".1"/></linearGradient></defs>
  ${yer(380, 600, 'ev', t.ev, .8)}${yer(3460, 1900, 'okul', t.okul, .8)}</svg>
  <div class="y"><h1>${t.baslik}</h1><p>${t.alt}</p><div class="c">${t.cipler.map(x => `<span>${x}</span>`).join('')}</div></div>
  <div class="t"><img src="data:image/png;base64,${b64(SH + t.ekran + '.png')}"></div><div class="r"></div>`;
}

(async () => {
  const b = await chromium.launch();
  for (const [dil, t] of Object.entries(T)) for (const [ad, fn, W, H] of [['header', header, 3840, 1646], ['search', search, 3840, 2560]]) {
    const p = await b.newPage({ viewport: { width: W, height: H } });
    await p.setContent(fn(t)); await p.evaluate(() => document.fonts.ready); await p.waitForTimeout(300);
    const hedef = path.join(__dirname, dil);
    fs.mkdirSync(hedef, { recursive: true });
    await p.screenshot({ path: path.join(hedef, `${ad}${REHBER ? '-rehber' : ''}.png`) }); await p.close();
  }
  await b.close();
})();
