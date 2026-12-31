// Draws the example setups as phone screenshots, for local QA of the app (tool/setups_qa.cjs). Nothing here is a real
// person or account. The output is git-ignored.
// Run: PPTR=<folder with node_modules/puppeteer-core>/ node design/setups/shots.mjs
import { mkdirSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const m = createRequire(process.env.PPTR || import.meta.url)('puppeteer-core');
const out = fileURLToPath(new URL('shots/', import.meta.url));
mkdirSync(out, { recursive: true });
const browser = await (m.default || m).launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: 'new' });
const page = await browser.newPage();
await page.setViewport({ width: 390, height: 844, deviceScaleFactor: 3 });
await page.goto(new URL('prism-setups.html', import.meta.url).href, { waitUntil: 'networkidle0' });
await page.evaluate(() => document.fonts.ready);

const draw = async (name, html) => {
  await page.evaluate((html) => {
    document.body.innerHTML = `<style>html,body{margin:0;background:#000}#s,#s>*{width:390px!important;height:844px!important;border-radius:0!important;border:0!important;box-shadow:none!important;outline:0!important}#s>.shot::after{display:none!important}</style><div id="s">${html}</div>`;
  }, html);
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: `${out}${name}.jpg`, type: 'jpeg', quality: 88 });
};

const STYLE = { Minimal: 'minimal', Dark: 'dark', Soft: 'soft', Colourful: 'colourful', 'Text only': 'textOnly', 'Lots of widgets': 'widgets' };
const ICONS = { tint: 'Tinted', clear: 'Clear', dark: 'Dark', def: 'Default', soft: 'Shortcuts icons', line: 'Arcticons', you: 'Lawnicons', white: 'Whicons', none: 'No icons' };
const PACKS = new Set(['Arcticons', 'Lawnicons', 'Whicons']);
const slug = (name) => `qa-${name.toLowerCase().replace(/[^a-z]+/g, '-')}`;
const data = await page.evaluate(() => ({ setups: SETUPS, walls: WALLS, saved: SAVED }));

for (const id of Object.keys(data.walls)) await draw(`wall-${id}`, `<div class="w-${id}" style="background-size:cover;background-position:center"></div>`);
const shots = await page.evaluate(() => SETUPS.map((s) => [s.id, shot(s, 'home'), shot(s, 'lock')]));
for (const [id, home, lock] of shots) {
  await draw(`${id}-home`, home);
  await draw(`${id}-lock`, lock);
}

const people = new Map();
const setups = data.setups.map((s) => {
  const mine = s.by === 'Mira Sol';
  const uid = mine ? 'qa-creator-a' : slug(s.by);
  if (!mine) people.set(uid, { uid, name: s.by, avatar: s.av });
  const icons = ICONS[s.icons];
  return {
    id: s.id, uid, saves: data.saved[s.id], platform: s.plat === 'ios' ? 'ios' : 'android', name: s.name, note: s.note,
    styles: s.styles.slice(0, 2).map((t) => STYLE[t]), wallpaper: { kind: 'prism', wallId: `QA${s.wall.toUpperCase()}` },
    ...(s.plat === 'ios' ? {} : { launcher: s.launcher }), icons: { name: icons, builtIn: !PACKS.has(icons) },
    widgets: s.widgets.map(([name, where]) => ({ name, builtIn: /^Built/.test(where) })),
    ...(s.id === 'wet' ? { waiting: true } : s.id === 'marmalade' ? { reject: 'The calendar widget shows a full name. Blur it and send it again.' } : {}),
  };
});
writeFileSync(`${out}setups.json`, JSON.stringify({ people: [...people.values()], walls: data.walls, setups }, null, 2));
await browser.close();
console.log(`${shots.length} setups and ${Object.keys(data.walls).length} wallpapers in ${out}`);
