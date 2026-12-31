// Drives the built page in headless Chrome. Run: PPTR=<folder with node_modules/puppeteer-core>/ node design/playground/check.mjs
import assert from 'node:assert';
import { createRequire } from 'node:module';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
const m = createRequire(process.env.PPTR || import.meta.url)('puppeteer-core'), puppeteer = m.default || m;
const url = new URL('prism-design-system.html', import.meta.url).href, O = mkdtempSync(tmpdir() + '/prism-ds-') + '/';
const b = await puppeteer.launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: 'new' });
const errs = [], wait = ms => new Promise(r => setTimeout(r, ms));
const open = async (w, h, mobile) => { const p = await (await b.createBrowserContext()).newPage(); p.on('pageerror', e => errs.push(e.message)); await p.setViewport({ width: w, height: h, isMobile: !!mobile, hasTouch: !!mobile }); await p.goto(url, { waitUntil: 'load' }); await p.evaluate(() => document.fonts.ready); return p; };
const text = (p, q) => p.$eval(q, e => e.textContent);

async function engine() {
  const p = await open(1480, 950);
  const r = await p.evaluate(() => {
    const bad = [], picks = [{}, ...Object.entries(TWEAK).flatMap(([id, t]) => t.options.map(o => ({ [id]: o[0] })))];
    for (const [id, t] of Object.entries(TWEAK)) { if (t.options.filter(o => !Object.keys(o[2]).length).length !== 1) bad.push('start ' + id); for (const o of t.options) for (const k in o[2]) if (!(k in BASE)) bad.push('key ' + k); }
    for (const k in EXPRESSIVE) if (!(k in BASE)) bad.push('key ' + k);
    if (Object.keys(BASE).some(k => /^#/.test(BASE[k]))) bad.push('a colour is a setting');
    // Same colours before and after in every theme, and readable text with every tweak.
    const themes = [...THEMES.map(t => [t[0], !!t[4], t]), ...Object.keys(WALL_THEMES).flatMap(id => [false, true].map(d => [id, d, wallTheme(id, d)]))];
    const low = new Set();
    for (const [n, d, t] of themes) {
      const now = scheme(BASE, d, t);
      for (const pk of picks) {
        const c = scheme(settings(pk), d, t);
        for (const k of ['bg', 'ink', 'ink2', 'accent', 'onAccent', 'tonal', 'card', 'high', 'sheet', 'line', 'danger', 'bar', 'cta', 'control']) if (now[k] !== c[k] || !/^#[0-9A-F]{6}$/.test(c[k])) bad.push(`${n} ${k}`);
        for (const [x, f, g] of [['ink', c.ink, c.bg], ['ink2', c.ink2, c.card], ['ink2 field', c.ink2, c.high], ['main button', c.onCta, c.cta], ['selected', c.onSel, c.sel], ['danger', c.danger, c.bg]]) if (contrast(f, g) < 4.5) low.add(`${n} ${x} ${contrast(f, g).toFixed(1)}`);
      }
    }
    // Known values from the app: prismColorScheme on the default themes.
    const L = scheme(BASE, false, THEMES[0]), D = scheme(BASE, true, THEMES[5]);
    if (L.tonal !== '#FBE9EE' || D.sheet !== '#080808' || D.card !== '#131313') bad.push('app colours ' + [L.tonal, D.sheet, D.card]);
    for (const pk of picks) { const t = copyText(pk), j = JSON.parse(t.match(/## Tokens\n```json\n([\s\S]*?)\n```/)[1]); if (/NaN|undefined|null/.test(t) || !j.motion.spring.stiffness) bad.push('copy ' + JSON.stringify(pk)); if (JSON.stringify(j).match(/#[0-9A-F]{6}/)) bad.push('colour in tokens'); }
    return { bad: [...new Set(bad)], low: [...low], tweaks: Object.keys(TWEAK).length, text: copyText({ corners: 'extra', font: 'proxima' }) };
  });
  console.log('tweaks', r.tweaks, 'low contrast', r.low); assert.deepEqual(r.bad, []);
  assert.match(r.text, /Corners: Extra round \(changed\)/); assert.match(r.text, /radius\.card: 20px -> 36px/); assert.doesNotMatch(r.text, /New font/);
}
async function page() {
  const p = await open(1480, 950), S = '#screens figure:nth-child(1) ';
  assert.equal(await p.$$eval('#screens .phone', x => x.length), 20);
  const radius = side => p.$eval(`${S}[data-side=${side}]`, e => e.style.getPropertyValue('--r-tile'));
  await p.click('[data-opt=corners][data-v=extra]');
  assert.deepEqual([await radius('before'), await radius('after')], ['12px', '28px'], 'a tweak changes only the after side');
  assert.equal(await text(p, '#state'), 'Material You Expressive, 1 tweak');
  // both phones follow a tap and a scroll
  await p.click(S + '[data-side=before] .p-chips button:nth-child(3)');
  assert.deepEqual(await p.$$eval(S + '.p-chips button:nth-child(3)', x => x.map(e => e.getAttribute('aria-pressed'))), ['true', 'true']);
  await p.click(S + '[data-side=after] [data-go=search]');
  assert.deepEqual(await p.$$eval(S + '.phone', x => x.map(e => e.dataset.screen)), ['search', 'search']);
  await p.hover(S + '[data-side=after] .view'); await p.mouse.wheel({ deltaY: 200 }); await wait(500);
  assert.ok((await p.$$eval(S + '.view', x => x.map(e => e.scrollTop))).every(y => y > 50), 'scroll together');
  // themes: a wallpaper sets light and dark, an app theme only its own mode
  await p.click('[data-theme="wall:leaves"]'); await p.click('[data-m=dark]');
  assert.equal(await text(p, '#on'), 'on Wallpaper colours, Leaves');
  await p.click('[data-theme="Jungle"]'); assert.equal(await text(p, '#on'), 'on Jungle');
  assert.deepEqual(await p.$$eval(S + '.phone', x => x.map(e => e.style.getPropertyValue('--bg'))), ['#12210E', '#12210E']);
  await p.click('[data-m=light]'); assert.equal(await text(p, '#on'), 'on Wallpaper colours, Leaves');
  // before, after, side by side
  for (const [v, n] of [['before', 1], ['after', 1], ['both', 2]]) { await p.click(`.bar2 [data-show=${v}]`); assert.equal(await p.$$eval(S + '.phone', x => x.filter(e => e.offsetWidth).length), n, v); }
  await p.click('#copy'); await wait(200); assert.match(await p.$eval('#out', e => e.value), /"corners":"extra"/); await p.click('#done');
  await p.reload(); await wait(300); assert.equal(await text(p, '#state'), 'Material You Expressive, 1 tweak', 'saved'); assert.equal(await text(p, '#on'), 'on Wallpaper colours, Leaves');
  await p.click('[data-rs=corners]'); assert.equal(await text(p, '#state'), 'Material You Expressive'); assert.equal(await p.evaluate(() => document.activeElement.dataset.v), 'round');
  await p.click('[data-opt=font][data-v=roboto]'); await p.click('#reset'); assert.equal(await text(p, '#state'), 'Material You Expressive');
  await p.focus('#tab-screens'); await p.keyboard.press('ArrowRight'); assert.equal(await p.evaluate(() => document.activeElement.id + document.querySelector('#gallery').hidden), 'tab-componentsfalse');
  assert.deepEqual(await p.evaluate(() => { const ids = [...document.querySelectorAll('[id]')].map(e => e.id); return ids.filter((x, i) => ids.indexOf(x) !== i); }), [], 'ids used twice');
  await p.evaluate(() => localStorage.setItem('prism-ds-2', '{"picks":{"font":"x"},"mode":"zz","light":"Jungle","dark":"wall:toString"}')); await p.reload(); assert.equal(await text(p, '#on'), 'on Frost White', 'bad saved data');
}
async function sizes() {
  for (const [w, mobile] of [[1512], [1024], [393, 1], [320, 1]]) {
    const p = await open(w, 852, mobile);
    for (const v of ['screens', 'components', 'styles']) for (const s of ['both', 'after']) {
      await p.evaluate((v, s) => { document.querySelector(`[data-view=${v}]`).click(); document.querySelector(`.bar2 [data-show=${s}]`).click(); }, v, s); await wait(80);
      const x = await p.evaluate(() => [document.documentElement.scrollWidth, innerWidth]); assert.ok(x[0] <= x[1], `sideways scroll ${w} ${v} ${s} ${x}`);
      const seen = await p.$$eval('.ds', x => [...new Set(x.filter(e => e.offsetWidth).map(e => e.dataset.side))].join()); assert.equal(seen, s === 'both' ? 'before,after' : 'after', `sides ${w} ${v} ${s}`);
    }
    if (mobile) { await p.click('#tweaks'); await wait(400); await p.screenshot({ path: `${O}m${w}.png` }); await p.keyboard.press('Escape'); assert.equal(await p.evaluate(() => document.activeElement.id + document.body.classList.contains('tweaking')), 'tweaksfalse'); }
  }
}
const res = await Promise.allSettled([engine(), page(), sizes()]);
res.forEach(r => r.reason && console.log('FAIL', r.reason.message));
console.log('page errors', errs, 'screenshots', O); await b.close(); if (errs.length || res.some(r => r.reason)) process.exit(1);
