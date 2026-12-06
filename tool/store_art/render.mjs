#!/usr/bin/env node
// Renders store screenshots and the Play feature graphic. See README.md.
// node tool/store_art/render.mjs --set <name|all> --locale <code|all> [--captions <file>] [--out build/store-art]
import { createRequire } from 'node:module';
import { existsSync, mkdirSync, readFileSync, rmSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '../..');
const { chromium } = createRequire(join(root, 'web/package.json'))('playwright');

const LOCALES = ['en-GB', 'en-US', 'de-DE', 'es-ES', 'es-MX', 'hi-IN', 'id', 'pt-BR', 'pt-PT'];
const { values: args } = parseArgs({
  options: {
    set: { type: 'string', default: 'all' },
    locale: { type: 'string', default: 'all' },
    captions: { type: 'string' },
    out: { type: 'string', default: 'build/store-art' },
  },
});

const die = (msg) => {
  console.error(`store-art: ${msg}`);
  process.exit(1);
};
const readJson = (file) => JSON.parse(readFileSync(file, 'utf8'));
const manifest = readJson(join(here, 'shots.json'));
const sets = args.set === 'all' ? Object.keys(manifest.sets) : [args.set];
const locales = args.locale === 'all' ? LOCALES : [args.locale];
const captionsPath = (locale) => join(root, 'metadata/screenshot-captions', `${locale}.json`);
for (const s of sets) if (!manifest.sets[s]) die(`unknown set "${s}"`);
if (args.captions && locales.length !== 1) die('--captions needs a single --locale');
if (!args.captions && args.locale !== 'all' && !existsSync(captionsPath(args.locale))) {
  die(`unknown locale "${args.locale}" (missing metadata/screenshot-captions/${args.locale}.json)`);
}

// Each shot reads captures/<device>/<shotId>.jpg.
function capture(shot, device) {
  const file = join(here, 'captures', device, `${shot.id}.jpg`);
  if (!existsSync(file)) throw new Error(`missing capture ${file}`);
  return pathToFileURL(file).href;
}

function loadCaptions(locale) {
  if (args.captions) return readJson(resolve(args.captions));
  const file = captionsPath(locale);
  return existsSync(file) ? readJson(file) : null;
}

function cardsFor(set, caps) {
  const { device } = manifest.sets[set];
  if (device === 'feature') {
    const headline = caps.feature?.headline;
    if (!headline) throw new Error('no "feature.headline" caption');
    const byId = Object.fromEntries(manifest.shots.map((s) => [s.id, s]));
    const art = manifest.feature.art.map((a) => ({ src: capture(byId[a.shot], 'iphone'), crop: a.crop }));
    return [{ name: '01-feature', device, headline, art }];
  }
  const shots = manifest.shots.filter((s) => !s.sets || s.sets.includes(set));
  if (shots.length > 8) throw new Error(`${set} has ${shots.length} shots, limit is 8`);
  return shots.map((shot, i) => {
    const cap = caps[shot.id];
    if (!cap) throw new Error(`no caption for "${shot.id}"`);
    const text = set === 'play-phone' && cap.play ? { ...cap, ...cap.play } : cap;
    return {
      name: `${String(i + 1).padStart(2, '0')}-${shot.id}`,
      device,
      bg: shot.bg,
      bgCrop: shot.bgCrop?.[device === 'ipad' ? 'ipad' : 'iphone'],
      logo: i === 0,
      src: capture(shot, device === 'android' ? 'iphone' : device),
      headline: text.headline,
      subline: text.subline,
    };
  });
}

const launch = { args: ['--allow-file-access-from-files'] };
const browser = await chromium.launch(launch).catch(() => chromium.launch({ ...launch, channel: 'chrome' }));
let failed = false;
let count = 0;
try {
  for (const set of sets) {
    const [width, height] = manifest.sets[set].size;
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
    await page.goto(pathToFileURL(join(here, 'template.html')).href);
    for (const locale of locales) {
      const dir = resolve(root, args.out, set, locale);
      rmSync(dir, { recursive: true, force: true });
      let cards;
      try {
        const caps = loadCaptions(locale);
        if (!caps) throw new Error(`missing metadata/screenshot-captions/${locale}.json`);
        cards = cardsFor(set, caps);
      } catch (e) {
        console.error(`${set}/${locale}: ${e.message}`);
        failed = true;
        continue;
      }
      mkdirSync(dir, { recursive: true });
      for (const card of cards) {
        const headlineLimit = card.device === 'feature' ? 40 : 30;
        if ([...(card.headline ?? '')].length > headlineLimit) {
          console.warn(`${set}/${locale}/${card.name}: headline over ${headlineLimit} chars`);
        }
        if ([...(card.subline ?? '')].length > 60) console.warn(`${set}/${locale}/${card.name}: subline over 60 chars`);
        const overflow = await page.evaluate((c) => window.renderCard({ ...c, lang: c.locale }), { ...card, locale });
        if (overflow.length) {
          console.error(`${set}/${locale}/${card.name}: ${overflow.join(', ')} does not fit at the minimum size`);
          failed = true;
        }
        await page.screenshot({ path: join(dir, `${card.name}.png`), type: 'png' });
        count++;
      }
    }
    await page.close();
  }
} finally {
  await browser.close();
}
console.log(`store-art: wrote ${count} images to ${args.out}`);
if (failed || count === 0) process.exit(1);
