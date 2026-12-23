#!/usr/bin/env node
// Régénère toutes les icônes au choix dans App/Assets.xcassets depuis logos.js.
// usage : node design/icones/exporter.js   (Playwright avec Chromium requis)
const fs = require('fs'), path = require('path'), vm = require('vm'), { chromium } = require('playwright');
(async () => {
  const cat = path.resolve(__dirname, '../../App/Assets.xcassets'), ctx = vm.createContext({});
  for (const n of ['geo.js', 'logos.js', 'ios.js']) vm.runInContext(fs.readFileSync(path.join(__dirname, n), 'utf8'), ctx);
  const LOGOS = vm.runInContext('LOGOS', ctx), ico = vm.runInContext('icoIOS', ctx), nav = await chromium.launch(), page = await nav.newPage();
  // Carré plein, sans coins arrondis : iOS arrondit lui-même.
  const png = async (html, s, fichier) => { await page.setViewportSize({ width: s, height: s }); await page.setContent(`<style>body{margin:0}svg,img{display:block;width:${s}px;height:${s}px}</style>${html}`); await page.waitForFunction(() => [...document.images].every(i => i.complete)); await page.screenshot({ path: fichier }) };
  const json = (dir, images) => fs.writeFileSync(path.join(dir, 'Contents.json'), JSON.stringify({ images, info: { author: 'xcode', version: 1 } }, null, 2) + '\n');
  const apercu = async (id, html) => { const d = path.join(cat, `IconPreview-${id}.imageset`); fs.mkdirSync(d, { recursive: true }); await png(html, 240, path.join(d, 'apercu.png')); json(d, [{ filename: 'apercu.png', idiom: 'universal', scale: '3x' }]) };
  const base = { idiom: 'universal', platform: 'ios', size: '1024x1024' }, lum = value => ({ appearances: [{ appearance: 'luminosity', value }] });
  for (const L of LOGOS) {
    const d = path.join(cat, `AppIcon-${L.id}.appiconset`); fs.mkdirSync(d, { recursive: true });
    for (const [m, f] of [['', 'icone.png'], ['sombre', 'icone-sombre.png'], ['gris', 'icone-teintee.png']]) await png(ico(L, 1024, m, true), 1024, path.join(d, f));
    json(d, [{ filename: 'icone.png', ...base }, { ...lum('dark'), filename: 'icone-sombre.png', ...base }, { ...lum('tinted'), filename: 'icone-teintee.png', ...base }]);
    await apercu(L.id, ico(L, 240, '', true));
  }
  const origine = fs.readFileSync(path.join(cat, 'AppIcon.appiconset/icon-1024.png')).toString('base64');
  await apercu('origine', `<img src="data:image/png;base64,${origine}">`);
  await nav.close(); console.log(`${LOGOS.length} icônes et ${LOGOS.length + 1} aperçus -> ${cat}`);
})().catch(e => { console.error(e); process.exit(1) });
