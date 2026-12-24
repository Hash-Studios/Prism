import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '../..');
const renderScript = join(here, 'render.mjs');
const manifest = JSON.parse(readFileSync(join(here, 'shots.json'), 'utf8'));
const { chromium } = createRequire(join(root, 'web/package.json'))('playwright');

function makeTmp(t) {
  const dir = mkdtempSync(join(tmpdir(), 'store-art-test-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

function runRender(cliArgs) {
  return spawnSync(process.execPath, [renderScript, ...cliArgs], {
    cwd: root,
    encoding: 'utf8',
  });
}

function writeJson(file, value) {
  writeFileSync(file, JSON.stringify(value, null, 2));
  return file;
}

function makeCaptions(overrides = {}) {
  return {
    hero: {
      headline: 'Walls worth a second look',
      subline: '4K and AMOLED walls, updated daily',
      play: { headline: 'Fresh 4K walls for Android' },
    },
    ai: { headline: 'Make walls with AI', subline: 'Describe an idea and pick a style' },
    feed: { headline: 'A feed that fits you', subline: 'Anime, minimal, AMOLED and more' },
    preview: { headline: 'Preview before you set', subline: 'Check Lock Screen and Home Screen' },
    color: { headline: 'Search by color', subline: 'Pick a shade or pull a palette' },
    collections: { headline: 'Curated collections', subline: 'Hand-picked sets for every mood' },
    daily: { headline: 'New wall each morning', subline: 'Wall of the Day voted by users' },
    creators: { headline: 'Made by real artists', subline: 'Follow creators for new drops' },
    feature: { headline: 'Wallpapers worth a second look' },
    ...overrides,
  };
}

function parsePng(file) {
  const buf = readFileSync(file);
  assert.deepEqual(
    buf.subarray(0, 8),
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    `${file} is not a PNG`,
  );
  let width = 0;
  let height = 0;
  let colorType = -1;
  const chunks = [];
  let off = 8;
  while (off + 8 <= buf.length) {
    const len = buf.readUInt32BE(off);
    const type = buf.subarray(off + 4, off + 8).toString('ascii');
    chunks.push(type);
    if (type === 'IHDR') {
      width = buf.readUInt32BE(off + 8);
      height = buf.readUInt32BE(off + 12);
      colorType = buf[off + 17];
    }
    off += 12 + len;
  }
  return { width, height, colorType, chunks };
}

test('rejects unknown --locale including App Store hi code', (t) => {
  const out = makeTmp(t);
  for (const locale of ['hi', 'bogus']) {
    const res = runRender(['--set', 'play-feature', '--locale', locale, '--out', out]);
    assert.notEqual(res.status, 0, `expected non-zero exit for --locale ${locale}`);
    assert.match(res.stderr, new RegExp(`unknown locale "${locale}"`));
    assert.match(res.stderr, new RegExp(`metadata/screenshot-captions/${locale}\\.json`));
  }
});

test('clears stale output before rendering on both success and failure', (t) => {
  const tmp = makeTmp(t);
  const out = join(tmp, 'out');
  const enDir = join(out, 'play-feature', 'en-US');
  const deDir = join(out, 'play-feature', 'de-DE');
  mkdirSync(enDir, { recursive: true });
  mkdirSync(deDir, { recursive: true });
  writeFileSync(join(enDir, '99-stale.png'), 'stale');
  writeFileSync(join(deDir, 'keep.png'), 'keep');

  const validFile = writeJson(join(tmp, 'valid.json'), makeCaptions());
  const ok = runRender(['--set', 'play-feature', '--locale', 'en-US', '--captions', validFile, '--out', out]);
  assert.equal(ok.status, 0, ok.stderr);
  assert.equal(existsSync(join(enDir, '99-stale.png')), false, 'stale file should be deleted on success');
  assert.equal(existsSync(join(enDir, '01-feature.png')), true, 'rendered feature PNG should exist');
  assert.equal(existsSync(join(deDir, 'keep.png')), true, 'other locale output should remain untouched');

  writeFileSync(join(enDir, '99-stale.png'), 'stale-again');
  const badFile = writeJson(join(tmp, 'bad.json'), makeCaptions({ feature: {} }));
  const fail = runRender(['--set', 'play-feature', '--locale', 'en-US', '--captions', badFile, '--out', out]);
  assert.notEqual(fail.status, 0, 'missing feature.headline should fail');
  assert.equal(existsSync(join(enDir, '99-stale.png')), false, 'stale file should be deleted on failure');
  assert.equal(existsSync(join(deDir, 'keep.png')), true, 'other locale output should remain untouched');
});

test('allows a 35-char feature headline without emitting an over 30 chars warning', (t) => {
  const tmp = makeTmp(t);
  const headline = 'Discover 4K AMOLED walls every day!';
  assert.equal([...headline].length, 35);
  const captionsFile = writeJson(join(tmp, 'captions.json'), makeCaptions({ feature: { headline } }));
  const res = runRender([
    '--set', 'play-feature',
    '--locale', 'en-US',
    '--captions', captionsFile,
    '--out', join(tmp, 'out'),
  ]);
  assert.equal(res.status, 0, res.stderr);
  assert.doesNotMatch(res.stderr, /over 30 chars/);
  assert.doesNotMatch(res.stderr, /over 40 chars/);
});

test('renders all four sets with exact dimensions, RGB PNGs, set filtering, and play override', (t) => {
  const tmp = makeTmp(t);
  const out = join(tmp, 'out');
  const captionsFile = writeJson(join(tmp, 'captions.json'), makeCaptions());
  const res = runRender(['--set', 'all', '--locale', 'en-US', '--captions', captionsFile, '--out', out]);
  assert.equal(res.status, 0, res.stderr);
  assert.equal(res.stderr.trim(), '', `unexpected warnings: ${res.stderr}`);

  const expected = {
    'app-store-iphone': {
      size: [1320, 2868],
      files: [
        '01-hero.png',
        '02-ai.png',
        '03-feed.png',
        '04-preview.png',
        '05-color.png',
        '06-collections.png',
        '07-daily.png',
        '08-creators.png',
      ],
    },
    'app-store-ipad': {
      size: [2064, 2752],
      files: [
        '01-hero.png',
        '02-ai.png',
        '03-feed.png',
        '04-preview.png',
        '05-color.png',
        '06-collections.png',
        '07-daily.png',
      ],
    },
    'play-phone': {
      size: [1080, 1920],
      files: [
        '01-hero.png',
        '02-ai.png',
        '03-feed.png',
        '04-color.png',
        '05-collections.png',
        '06-daily.png',
        '07-creators.png',
      ],
    },
    'play-feature': {
      size: [1024, 500],
      files: ['01-feature.png'],
    },
  };

  for (const [setName, spec] of Object.entries(expected)) {
    const dir = join(out, setName, 'en-US');
    const actualFiles = readdirSync(dir).sort();
    assert.deepEqual(actualFiles, spec.files, `${setName} file list mismatch`);
    for (const file of actualFiles) {
      const png = parsePng(join(dir, file));
      assert.equal(png.width, spec.size[0], `${setName}/${file} width`);
      assert.equal(png.height, spec.size[1], `${setName}/${file} height`);
      assert.equal(png.colorType, 2, `${setName}/${file} must be RGB (colorType 2, no alpha)`);
      assert.equal(png.chunks.includes('tRNS'), false, `${setName}/${file} must not contain a tRNS chunk`);
    }
  }

  // Verify partial play override merges with base caption instead of dropping inherited fields.
  const partialPlayFile = writeJson(
    join(tmp, 'partial-play.json'),
    makeCaptions({
      hero: {
        headline: 'Short base headline',
        subline: 'This inherited base subline is longer than sixty characters!!',
        play: { headline: 'Play headline that is thirty-two!' },
      },
    }),
  );
  const playRes = runRender([
    '--set', 'play-phone',
    '--locale', 'en-US',
    '--captions', partialPlayFile,
    '--out', join(tmp, 'out-play'),
  ]);
  assert.equal(playRes.status, 0, playRes.stderr);
  assert.match(playRes.stderr, /play-phone\/en-US\/01-hero: headline over 30 chars/);
  assert.match(playRes.stderr, /play-phone\/en-US\/01-hero: subline over 60 chars/);
});

test('template.html preserves normal letter-spacing for Hindi feature and handles special path characters', async (t) => {
  const tmp = makeTmp(t);
  const launch = { args: ['--allow-file-access-from-files'] };
  const browser = await chromium.launch(launch).catch(() => chromium.launch({ ...launch, channel: 'chrome' }));
  t.after(() => browser.close());

  const featurePage = await browser.newPage({ viewport: { width: 1024, height: 500 }, deviceScaleFactor: 1 });
  await featurePage.goto(pathToFileURL(join(here, 'template.html')).href);
  const art = manifest.feature.art.map((a) => ({
    src: pathToFileURL(join(here, 'captures', 'iphone', `${a.shot}.jpg`)).href,
    crop: a.crop,
  }));
  await featurePage.evaluate(
    (card) => window.renderCard(card),
    {
      device: 'feature',
      lang: 'hi-IN',
      headline: 'ऐसे वॉलपेपर जो बार-बार देखें',
      art,
    },
  );
  const letterSpacing = await featurePage.evaluate(() => getComputedStyle(document.querySelector('h1')).letterSpacing);
  assert.equal(letterSpacing, 'normal', 'Hindi play-feature h1 must not inherit negative letter-spacing');
  await featurePage.close();

  const specialDir = join(tmp, "prism's (capture)");
  mkdirSync(specialDir, { recursive: true });
  const specialCapture = join(specialDir, 'hero.jpg');
  copyFileSync(join(here, 'captures', 'iphone', 'hero.jpg'), specialCapture);

  const androidPage = await browser.newPage({ viewport: { width: 1080, height: 1920 }, deviceScaleFactor: 1 });
  await androidPage.goto(pathToFileURL(join(here, 'template.html')).href);
  await androidPage.evaluate(
    (card) => window.renderCard(card),
    {
      device: 'android',
      bg: 'hero',
      bgCrop: manifest.shots[0].bgCrop.iphone,
      logo: true,
      lang: 'en-US',
      src: pathToFileURL(specialCapture).href,
      headline: 'Walls worth a second look',
      subline: '4K and AMOLED walls, updated daily',
    },
  );
  const fillBg = await androidPage.evaluate(() => getComputedStyle(document.querySelector('.fill')).backgroundImage);
  assert.notEqual(fillBg, 'none', 'android .fill backgroundImage should survive quotes and parens in path');
  assert.match(fillBg, /hero\.jpg/);
  await androidPage.close();
});
