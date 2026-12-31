import vm from 'node:vm';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { AiQuotaCoordinator } from '../src/ai.ts';
import worker from '../src/index.ts';
import { NOT_OPENED_SCRIPT, playStoreLink } from '../src/page_kit.ts';

const DESKTOP_UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/126.0 Safari/537.36';
const ANDROID_UA = 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/126.0 Mobile Safari/537.36';
const IPHONE_UA = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1';
const IPADOS_UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15';
const FIRESTORE_PREFIX = 'https://firestore.us.rep.googleapis.com/v1/projects/prism-test/databases/(default)/documents/';
const BATCH_GET_URL = FIRESTORE_PREFIX.replace(/\/$/, ':batchGet');
const PREVIEW_PREFIX = 'https://us-central1-prism-test.cloudfunctions.net/wallpaperPreview';
const THUMB = 'https://img.prismwalls.com/previews/aaa.img';

class MemoryKv {
  #values = new Map();

  async get(key) {
    return this.#values.get(key) ?? null;
  }

  async put(key, value) {
    this.#values.set(key, value);
  }

  async del(key) {
    this.#values.delete(key);
  }
}

class MemoryStorage {
  #values = new Map();
  #transactionTail = Promise.resolve();

  async transaction(callback) {
    const previous = this.#transactionTail;
    let release;
    this.#transactionTail = new Promise((resolve) => { release = resolve; });
    await previous;
    const before = new Map(this.#values);
    try {
      return await callback(this);
    } catch (error) {
      this.#values = before;
      throw error;
    } finally {
      release();
    }
  }

  async get(key) {
    return this.#values.get(key);
  }

  async put(key, value) {
    this.#values.set(key, value);
  }

  async delete(key) {
    return this.#values.delete(key);
  }
}

class MemoryR2 {
  objects = new Map();

  async put(key, value, options = {}) {
    this.objects.set(key, { bytes: new Uint8Array(value), httpMetadata: options.httpMetadata });
  }

  async get(key) {
    const object = this.objects.get(key);
    return object == null ? null : { body: object.bytes, httpMetadata: object.httpMetadata };
  }
}

function quotaBinding(coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() })) {
  return {
    coordinator,
    binding: {
      idFromName: () => 'quota-object',
      get: () => ({ fetch: (url, init) => coordinator.fetch(new Request(url, init)) }),
    },
  };
}

class FakeCache {
  entries = new Map();

  async match(request) {
    const entry = this.entries.get(request.url);
    return entry ? new Response(entry.body, { status: entry.status, headers: entry.headers }) : undefined;
  }

  async delete(request) {
    return this.entries.delete(request.url);
  }

  async put(request, response) {
    this.entries.set(request.url, {
      status: response.status,
      headers: [...response.headers],
      body: await response.arrayBuffer(),
    });
  }
}

function encode(value) {
  if (value === null) return { nullValue: null };
  if (typeof value === 'string') return { stringValue: value };
  if (typeof value === 'number' && Number.isInteger(value)) return { integerValue: String(value) };
  if (typeof value === 'boolean') return { booleanValue: value };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(encode) } };
  if (typeof value === 'object') return { mapValue: { fields: encodeFields(value) } };
  throw new Error(`unsupported fixture value: ${value}`);
}

function encodeFields(object) {
  return Object.fromEntries(Object.entries(object).map(([key, value]) => [key, encode(value)]));
}

function card(id, title) {
  return { id, title, thumb: 'https://img.prismwalls.com/previews/x.img', width: 1080, height: 2340 };
}

function seedDocs() {
  const nature = Array.from({ length: 13 }, (_, index) => card(`N${index + 2}`, `Nature ${index + 2}`));
  return {
    'webWalls/W1': {
      state: 'live',
      updatedAt: '2026-10-30T00:00:00.000Z',
      title: 'Sunset Ridge',
      description: 'Warm light over hills',
      category: 'Nature',
      categorySlug: 'nature',
      tags: ['sky', 'hills'],
      colors: [{ name: 'orange', hex: '#ff6600' }],
      width: 1080,
      height: 2340,
      createdAt: '2026-10-01T00:00:00.000Z',
      creatorName: 'Sam K',
      creator: { username: 'sam', name: 'Sam K' },
      thumb: THUMB,
    },
    'webWalls/G1': {
      state: 'gated',
      updatedAt: '2026-10-30T00:00:00.000Z',
      title: 'Locked Nebula',
      category: 'Space',
      categorySlug: 'space',
      width: 1080,
      height: 2340,
      creatorName: 'Sam K',
      creator: { username: 'sam', name: 'Sam K' },
      blur: 'data:image/jpeg;base64,AAAA',
    },
    'webWalls/DW1': {
      state: 'live',
      updatedAt: '2026-10-30T00:00:00.000Z',
      title: 'Desk Dawn',
      category: 'Nature',
      categorySlug: 'nature',
      width: 1080,
      height: 2340,
      creatorName: 'Sam K',
      creator: { username: 'sam', name: 'Sam K' },
      thumb: THUMB,
      desktop: { v: '0123456789abcdef', thumb: 'https://img.prismwalls.com/previews/desktop-dw1.jpg', width: 2560, height: 1600 },
    },
    'webWalls/H1': { state: 'hidden', updatedAt: 'x' },
    'webWalls/D1': { state: 'gone', updatedAt: 'x' },
    'webPages/category~nature~1': {
      kind: 'category',
      slug: 'nature',
      name: 'Nature',
      page: 1,
      pages: 2,
      total: 30,
      items: [card('W1', 'Sunset Ridge'), ...nature],
      categories: [{ slug: 'nature', name: 'Nature', count: 30 }],
    },
    'webPages/folder~F1': {
      kind: 'folder',
      id: 'F1',
      name: 'Calm',
      owner: { username: 'sam', name: 'Sam K', hasPage: true },
      total: 3,
      items: [card('W1', 'Sunset Ridge'), card('N2', 'Nature 2')],
      updatedAt: '2026-10-29T00:00:00.000Z',
    },
    'webPages/creator~sam~1': {
      kind: 'creator',
      page: 1,
      pages: 1,
      total: 1,
      items: [card('W1', 'Sunset Ridge')],
      creator: { username: 'sam', name: 'Sam K', bio: 'I make calm walls', photo: 'https://lh3.googleusercontent.com/p.jpg' },
      folders: [],
    },
    'webPages/latest~1': {
      kind: 'latest',
      page: 1,
      pages: 3,
      total: 60,
      items: [card('W1', 'Sunset Ridge')],
      categories: [{ slug: 'nature', name: 'Nature', count: 30 }],
    },
    'webPages/sitemap~index': {
      kind: 'sitemap-index',
      sitemaps: [
        { name: 'walls-1', lastmod: '2026-10-30T00:00:00.000Z' },
        { name: 'walls-2', lastmod: '2026-10-31T00:00:00.000Z' },
      ],
    },
    'webPages/sitemap~walls-1': {
      kind: 'sitemap',
      lastmod: '2026-10-30T00:00:00.000Z',
      entries: '/wallpaper/W1\t2026-10-30T00:00:00.000Z\n/wallpaper/N2\t2026-10-29T00:00:00.000Z',
    },
  };
}

/**
 * Installs the fake Firestore, Functions and edge cache for one test. Everything is restored by t.after.
 * Returns the request helpers plus the state the assertions read.
 */
function setup(t, { firestoreStatus = null } = {}) {
  const realFetch = globalThis.fetch;
  const state = {
    docs: seedDocs(),
    reads: [],
    batchMasks: [],
    otherFetches: [],
    previewCalls: [],
    previewAccepts: [],
    previewWebp: false,
    previewStatus: 200,
    pending: [],
    firestoreStatus,
    firestoreGate: null,
    invalidFirestoreJson: false,
  };
  const cache = new FakeCache();
  const maskedFields = (path, mask) => {
    const doc = state.docs[path];
    if (mask.length === 0) return encodeFields(doc);
    const out = {};
    for (const fieldPath of mask) {
      const parts = fieldPath.split('.');
      let src = doc;
      let valid = true;
      for (const part of parts) {
        if (src == null || typeof src !== 'object' || !Object.hasOwn(src, part)) {
          valid = false;
          break;
        }
        src = src[part];
      }
      if (!valid) continue;
      let dst = out;
      for (let i = 0; i < parts.length - 1; i += 1) {
        if (!Object.hasOwn(dst, parts[i]) || typeof dst[parts[i]] !== 'object' || dst[parts[i]] == null) {
          dst[parts[i]] = {};
        }
        dst = dst[parts[i]];
      }
      dst[parts[parts.length - 1]] = src;
    }
    return encodeFields(out);
  };

  globalThis.fetch = async (input, init) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
    if (url === BATCH_GET_URL && init?.method === 'POST') {
      state.reads.push(url);
      const { documents, mask } = JSON.parse(init.body);
      state.batchMasks.push(mask.fieldPaths);
      return Response.json(documents.map((name) => {
        const path = name.split('/documents/')[1];
        return Object.hasOwn(state.docs, path) ? { found: { name, fields: maskedFields(path, mask.fieldPaths) } } : { missing: name };
      }));
    }
    if (url.startsWith(FIRESTORE_PREFIX)) {
      state.reads.push(url);
      if (state.firestoreGate) await state.firestoreGate;
      if (state.firestoreStatus) return new Response('', { status: state.firestoreStatus });
      if (state.invalidFirestoreJson) return new Response('{', { status: 200 });
      const parsed = new URL(url);
      const rawPath = `${parsed.origin}${parsed.pathname}`.slice(FIRESTORE_PREFIX.length);
      const path = rawPath.split('/').map((segment) => decodeURIComponent(segment)).join('/');
      if (!Object.hasOwn(state.docs, path)) return new Response('{}', { status: 404, headers: { 'content-type': 'application/json' } });
      return Response.json({ fields: maskedFields(path, parsed.searchParams.getAll('mask.fieldPaths')) });
    }
    if (url.startsWith(PREVIEW_PREFIX)) {
      const accept = new Headers(init?.headers ?? (input instanceof Request ? input.headers : undefined)).get('accept');
      state.previewCalls.push(url);
      state.previewAccepts.push(accept);
      if (state.previewStatus !== 200) return new Response('Not found', { status: state.previewStatus });
      if (state.previewWebp && accept?.includes('image/webp')) {
        return new Response(new Uint8Array([0x52, 0x49, 0x46, 0x46]), { status: 200, headers: { 'content-type': 'image/webp' } });
      }
      return new Response(new Uint8Array([1, 2, 3]), { status: 200, headers: { 'content-type': 'image/jpeg' } });
    }
    state.otherFetches.push(url);
    return new Response('Not found', { status: 404 });
  };
  globalThis.caches = { default: cache };
  t.after(() => {
    globalThis.fetch = realFetch;
    delete globalThis.caches;
  });

  const env = {
    LINKS_KV: new MemoryKv(),
    AI_STATE_KV: new MemoryKv(),
    AI_QUOTA_DO: {
      idFromName: () => 'quota-object',
      get: () => ({ fetch: async () => { throw new Error('unexpected quota call'); } }),
    },
    FIREBASE_PROJECT_ID: 'prism-test',
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
    OG_FALLBACK_IMAGE: 'https://prismwalls.com/assets/og/home.jpg',
  };
  const ctx = { waitUntil(promise) { state.pending.push(promise); } };

  return {
    state,
    cache,
    env,
    get(path, ua = DESKTOP_UA, extraHeaders = {}) {
      const headers = { 'user-agent': ua, 'CF-Connecting-IP': '203.0.113.9', ...extraHeaders };
      if (!headers['CF-Connecting-IP']) delete headers['CF-Connecting-IP'];
      return worker.fetch(new Request(`https://prismwalls.com${path}`, { headers }), env, ctx);
    },
    async flush() {
      while (state.pending.length > 0) await Promise.all(state.pending.splice(0));
    },
  };
}

/** Freezes Date.now so the edge-cache age can be moved forward deterministically. */
function stubClock(t) {
  const realNow = Date.now;
  let now = realNow();
  Date.now = () => now;
  t.after(() => {
    Date.now = realNow;
  });
  return { advance(seconds) { now += seconds * 1000; } };
}

function ldJson(body) {
  return [...body.matchAll(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g)].map((match) => JSON.parse(match[1]));
}

function runOpenAppScript(html, navigator, host, hrefs) {
  const script = html.match(/<script>(if\(\/android[^<]*)<\/script>/)[1];
  const links = [...html.matchAll(/<a\b[^>]*href="([^"]*)"[^>]*data-android="([^"]*)"[^>]*>/g)];
  const anchors = (hrefs ?? links.map((link) => link[1])).map((href, index) => ({
    href,
    getAttribute: (name) => name === 'data-android' ? links[index % links.length][2].replaceAll('&amp;', '&') : null,
  }));
  assert.ok(anchors.length > 0, 'the rendered page has an Open in Prism anchor');
  vm.runInNewContext(script, { URL, navigator, location: { host }, document: { querySelectorAll: () => anchors } });
  return anchors.map((anchor) => anchor.href);
}

test('wall page renders the public metadata, structured data and related grid', async (t) => {
  const h = setup(t);
  const response = await h.get('/wallpaper/W1');
  const body = await response.text();

  assert.equal(response.status, 200);
  assert.match(response.headers.get('content-type'), /^text\/html/);
  assert.ok(body.includes('<title>Sunset Ridge by Sam K | Prism</title>'));
  assert.ok(body.includes('<meta name="description" content="Sunset Ridge by Sam K in 1080 × 2340: sky, hills. '
    + 'A free Nature phone wallpaper for Android and iPhone. Warm light over hills.">'));
  assert.ok(body.includes('<link rel="canonical" href="https://prismwalls.com/wallpaper/W1">'));
  assert.ok(body.includes('property="og:title"'));
  assert.ok(body.includes('property="og:image" content="https://prismwalls.com/og/wall/W1.jpg?v='));
  assert.ok(body.includes('name="twitter:card" content="summary_large_image"'));
  assert.ok(body.includes('name="robots" content="index,follow,max-image-preview:large"'));
  assert.ok(body.includes('href="/creator/sam"'));
  assert.ok(body.includes('Open in Prism'));
  assert.ok(body.includes('Google Play'));
  assert.ok(body.includes('App Store'));
  assert.ok(body.includes('src="/api/catalog/preview/W1.jpg"'));
  assert.ok(body.includes('width="1080" height="2340"'));

  const ld = ldJson(body);
  const image = ld.find((entry) => entry['@type'] === 'ImageObject');
  assert.ok(image, 'ImageObject JSON-LD present');
  assert.equal(image.contentUrl, 'https://prismwalls.com/api/catalog/preview/W1.jpg');
  assert.equal(image.creator.name, 'Sam K');
  assert.equal(image.creator.url, 'https://prismwalls.com/creator/sam');
  assert.equal(image.creditText, 'Sam K');
  const breadcrumb = ld.find((entry) => entry['@type'] === 'BreadcrumbList');
  assert.ok(breadcrumb, 'BreadcrumbList JSON-LD present');
  assert.equal(breadcrumb.itemListElement.length, 3);

  assert.equal(body.match(/<li><a href="\/wallpaper\/N\d+"/g)?.length, 12);
  assert.ok(!body.includes('<li><a href="/wallpaper/W1"'), 'the wall does not list itself');
  assert.equal(h.state.reads.length, 2);
  assert.ok(h.state.reads[0].endsWith('/webWalls/W1'));
  assert.ok(h.state.reads[1].endsWith('/webPages/category~nature~1'));
});

test('the small thumb is painted behind the preview, so the page is not empty while a first preview renders', async (t) => {
  const h = setup(t);
  const body = await (await h.get('/wallpaper/W1')).text();
  assert.ok(body.includes(`style="background-image: url('${THUMB}')"`));
});

test('a quote or a line break in the thumb URL cannot end the backdrop style', async (t) => {
  const h = setup(t);
  h.state.docs['webWalls/W1'].thumb = "https://img.prismwalls.com/previews/a')\n;b.img";
  const body = await (await h.get('/wallpaper/W1')).text();
  assert.ok(body.includes(`url('https://img.prismwalls.com/previews/a%27%29;b.img')`));
});

test('wall description clipping does not split a Unicode surrogate pair', async (t) => {
  const h = setup(t);
  h.state.docs['webWalls/W1'].title = 'x'.repeat(90);
  h.state.docs['webWalls/W1'].creator = null;
  h.state.docs['webWalls/W1'].creatorName = 'y'.repeat(40);
  h.state.docs['webWalls/W1'].tags = [`${'x'.repeat(7)}😀`];

  const body = await (await h.get('/wallpaper/W1')).text();
  const description = body.match(/<meta name="description" content="([^"]*)">/)?.[1];

  assert.ok(description);
  assert.equal(description, `${'x'.repeat(90)} by ${'y'.repeat(40)} in 1080 × 2340: ${'x'.repeat(7)}…`);
  assert.doesNotMatch(description, /[\uD800-\uDBFF](?![\uDC00-\uDFFF])/);
});

test('wall and folder creator links keep the stored username case', async (t) => {
  const h = setup(t);
  h.state.docs['webWalls/W1'].creator.username = 'SAM';
  h.state.docs['webPages/folder~F1'].owner.username = 'SAM';

  const wall = await (await h.get('/wallpaper/W1')).text();
  const folder = await (await h.get('/folder/F1')).text();

  assert.match(wall, /href="\/creator\/SAM"/);
  assert.match(folder, /href="\/creator\/SAM"/);
});

test('gated wall shows the blurred landing and no preview image', async (t) => {
  const h = setup(t);
  const response = await h.get('/wallpaper/G1');
  const body = await response.text();

  assert.equal(response.status, 200);
  assert.ok(body.includes('name="robots" content="noindex,follow"'));
  assert.ok(body.includes('Get it in Prism'));
  assert.ok(body.includes('data:image/jpeg;base64,AAAA'));
  assert.ok(!body.includes('img.prismwalls.com/previews'));
  assert.ok(!body.includes('/api/catalog/preview/G1.jpg'));
  assert.ok(!body.includes('"ImageObject"'));
  assert.ok(body.includes('property="og:image" content="https://prismwalls.com/assets/og/home.jpg"'));
});

test('hidden, removed and unknown walls answer 404, 410 and 404 with noindex', async (t) => {
  const h = setup(t);
  const cases = [
    ['/wallpaper/H1', 404],
    ['/wallpaper/D1', 410],
    ['/wallpaper/ZZZ9', 404],
  ];
  for (const [path, status] of cases) {
    const response = await h.get(path);
    const body = await response.text();
    assert.equal(response.status, status, path);
    assert.ok(body.includes('<meta name="robots" content="noindex">'), path);
    assert.equal(response.headers.get('x-robots-tag'), 'noindex', path);
    assert.ok(!body.includes('Sunset'), path);
  }
});

test('folder page renders the owner and canonical, and a missing folder is 404', async (t) => {
  const h = setup(t);
  const response = await h.get('/folder/F1');
  const body = await response.text();

  assert.equal(response.status, 200);
  assert.ok(body.includes('<title>Calm by Sam K: 3 wallpapers | Prism</title>'));
  assert.ok(body.includes('<link rel="canonical" href="https://prismwalls.com/folder/F1">'));
  assert.ok(body.includes('href="/creator/sam"'));

  const missing = await h.get('/folder/PRIVATE1');
  assert.equal(missing.status, 404);
  assert.equal(missing.headers.get('x-robots-tag'), 'noindex');
  assert.ok((await missing.text()).includes('<meta name="robots" content="noindex">'));
});

test('a folder owner without a creator page is plain text, not a link', async (t) => {
  const h = setup(t);
  h.state.docs['webPages/folder~F1'].owner = { username: 'sam', name: 'Sam K' };

  const body = await (await h.get('/folder/F1')).text();

  assert.ok(body.includes('A folder by Sam K · '));
  assert.ok(!body.includes('/creator/sam'));
});

test('a folder owner marked without a creator page is not linked', async (t) => {
  const h = setup(t);
  h.state.docs['webPages/folder~F1'].owner.hasPage = false;
  const readsBefore = h.state.reads.length;

  const body = await (await h.get('/folder/F1')).text();

  assert.ok(body.includes('A folder by Sam K · '));
  assert.doesNotMatch(body, /href="\/creator\/sam"/);
  assert.equal(h.state.reads.length - readsBefore, 1, 'a folder page reads only its own document');
});

test('folder page groups its walls under headings, with Unsorted first and no heading', async (t) => {
  const h = setup(t);
  h.state.docs['webPages/folder~F1'].groups = [{ name: '', count: 1 }, { name: 'Dark', count: 1 }];

  const body = await (await h.get('/folder/F1')).text();

  assert.equal(body.split('<section class="folder-section">').length - 1, 2);
  assert.match(body, /<section class="folder-section"><ul class="grid">/);
  assert.match(body, /<section class="folder-section"><h2>Dark <span class="section-count">1<\/span><\/h2>/);
  const [unsorted, dark] = body.split('<section class="folder-section">').slice(1);
  assert.ok(unsorted.includes('href="/wallpaper/W1"') && !unsorted.includes('href="/wallpaper/N2"'));
  assert.ok(dark.includes('href="/wallpaper/N2"') && !dark.includes('href="/wallpaper/W1"'));
});

test('folder page groups that do not add up to the item count render as one plain grid', async (t) => {
  const h = setup(t);
  h.state.docs['webPages/folder~F1'].groups = [{ name: 'Dark', count: 1 }];

  const body = await (await h.get('/folder/F1')).text();

  assert.equal(body.includes('class="folder-section"'), false);
  assert.equal(body.split('<ul class="grid">').length - 1, 1);
  assert.ok(body.includes('href="/wallpaper/W1"') && body.includes('href="/wallpaper/N2"'));
});

test('folder page escapes a section name', async (t) => {
  const h = setup(t);
  h.state.docs['webPages/folder~F1'].groups = [{ name: '<b>x</b>', count: 1 }, { name: '', count: 1 }];

  const body = await (await h.get('/folder/F1')).text();

  assert.ok(body.includes('<h2>&lt;b&gt;x&lt;/b&gt; <span class="section-count">1</span></h2>'));
  assert.equal(body.includes('<b>x</b>'), false);
});

test('folder page with malformed group entries still renders every wall in one grid', async (t) => {
  const h = setup(t);
  h.state.docs['webPages/folder~F1'].groups = [null, { name: 'Dark', count: 2 }];
  const response = await h.get('/folder/F1');
  assert.equal(response.status, 200);
  const body = await response.text();
  assert.equal(body.includes('class="folder-section"'), false);
  assert.ok(body.includes('/wallpaper/W1'));
  assert.ok(body.includes('/wallpaper/N2'));
});

test('folder page with groups still reads only its own document', async (t) => {
  const h = setup(t);
  h.state.docs['webPages/folder~F1'].groups = [{ name: '', count: 1 }, { name: 'Dark', count: 1 }];
  const readsBefore = h.state.reads.length;

  await (await h.get('/folder/F1')).text();

  assert.equal(h.state.reads.length - readsBefore, 1, 'a folder page reads only its own document');
});

test('a creator photo outside the profile photo hosts is dropped and the page still renders', async (t) => {
  const h = setup(t);
  h.state.docs['webPages/creator~sam~1'].creator.photo = 'https://tracker.example/pixel.gif';

  const response = await h.get('/creator/sam');
  const body = await response.text();

  assert.equal(response.status, 200);
  assert.ok(!body.includes('tracker.example'));
  assert.ok(body.includes('class="avatar initial"'));
});

for (const photo of [
  'https://raw.githubusercontent.com.evil.example/avatar.jpg',
  'https://user@raw.githubusercontent.com/avatar.jpg',
  'https://user:password@raw.githubusercontent.com/avatar.jpg',
  'https://raw.githubusercontent.com:8443/avatar.jpg',
  'http://raw.githubusercontent.com/avatar.jpg',
  'https://evil.googleusercontent.com.example/avatar.jpg',
  'https://evilgoogleusercontent.com/avatar.jpg',
  'https://googleusercontent.com/avatar.jpg',
  'https://googleusercontent.com。evil.example/avatar.jpg',
  'https://googlеusercontent.com/avatar.jpg',
]) {
  test(`creator photo rejects allowlist lookalike ${photo}`, async (t) => {
    const h = setup(t);
    h.state.docs['webPages/creator~sam~1'].creator.photo = photo;

    const response = await h.get('/creator/sam');
    const body = await response.text();
    const profile = ldJson(body).find((entry) => entry['@type'] === 'ProfilePage');

    assert.equal(response.status, 200);
    assert.equal((body.match(/property="og:image"/g) ?? []).length, 1);
    assert.ok(body.includes('property="og:image" content="https://prismwalls.com/assets/og/home.jpg"'));
    assert.ok(!body.includes(photo));
    assert.equal(profile.mainEntity.image, undefined);
    assert.ok(body.includes('class="avatar initial"'));
  });
}

for (const photo of [
  'https://raw.githubusercontent.com/avatar.jpg',
  'https://FIREBASESTORAGE.GOOGLEAPIS.COM/avatar.jpg',
  'https://LH3.GOOGLEUSERCONTENT.COM/avatar.jpg',
]) {
  test(`creator photo accepts allowlisted host ${photo}`, async (t) => {
    const h = setup(t);
    h.state.docs['webPages/creator~sam~1'].creator.photo = photo;

    const response = await h.get('/creator/sam');
    const body = await response.text();
    const profile = ldJson(body).find((entry) => entry['@type'] === 'ProfilePage');

    assert.equal(response.status, 200);
    assert.ok(body.includes(`class="avatar" src="${photo}"`));
    assert.ok(body.includes(`property="og:image" content="${photo}"`));
    assert.equal(profile.mainEntity.image, photo);
  });
}

test('cache headers: 200 is fresh for ten minutes, misses for five, and the stored-at marker never leaks', async (t) => {
  const h = setup(t);
  const first = await h.get('/wallpaper/W1');
  const firstBody = await first.text();
  await h.flush();
  assert.equal(first.headers.get('cache-control'), 'public, max-age=600, stale-while-revalidate=86400');

  const readsBefore = h.state.reads.length;
  const second = await h.get('/wallpaper/W1');
  const secondBody = await second.text();
  await h.flush();
  assert.equal(h.state.reads.length, readsBefore);
  assert.equal(secondBody, firstBody);
  assert.equal(second.headers.get('x-catalog-stored-at'), null);
  assert.equal(second.headers.get('cache-control'), 'public, max-age=600, stale-while-revalidate=86400');

  const miss = await h.get('/wallpaper/ZZZ9');
  assert.equal(miss.headers.get('cache-control'), 'public, max-age=300');

  for (const [path, expectedStatus] of [['/wallpaper/H1', 404], ['/wallpaper/D1', 410]]) {
    const absent = await h.get(path);
    assert.equal(absent.status, expectedStatus);
    await absent.text();
    await h.flush();
    const reads = h.state.reads.length;
    const cachedAbsent = await h.get(path);
    assert.equal(cachedAbsent.status, expectedStatus);
    await cachedAbsent.text();
    await h.flush();
    assert.equal(h.state.reads.length, reads, `${expectedStatus} should be cached`);
    assert.equal(cachedAbsent.headers.get('cache-control'), 'public, max-age=300');
  }
});

test('cache key ignores query strings and user agents', async (t) => {
  const h = setup(t);
  const cachedFirst = await h.get('/wallpaper/W1');
  await cachedFirst.text();
  await h.flush();

  const readsBefore = h.state.reads.length;
  const withQuery = await h.get('/wallpaper/W1?utm_source=x&evil=%3Cscript%3E', ANDROID_UA);
  const body = await withQuery.text();
  await h.flush();
  assert.equal(h.state.reads.length, readsBefore);
  assert.ok(!body.includes('evil'));
  assert.ok(!body.includes('%3Cscript'));

  h.cache.entries.clear();
  const androidHtml = await (await h.get('/wallpaper/W1', ANDROID_UA)).text();
  await h.flush();
  h.cache.entries.clear();
  const desktopHtml = await (await h.get('/wallpaper/W1', DESKTOP_UA)).text();
  await h.flush();
  assert.equal(androidHtml, desktopHtml);
  assert.match(desktopHtml, /data-android="intent:\/\/prismwalls\.com\/wallpaper\/W1#Intent;scheme=https;package=com\.hash\.prism;/);
  assert.equal(desktopHtml.match(/intent:\/\//g)?.length, 1);
});

test('on iOS the open link moves to the other associated host, so Safari hands it to the app', async (t) => {
  const h = setup(t);
  const devices = [
    { userAgent: IPHONE_UA, platform: 'iPhone', maxTouchPoints: 5 },
    { userAgent: 'Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X)', platform: 'iPad', maxTouchPoints: 5 },
    { userAgent: 'Mozilla/5.0 (iPod; CPU iPhone OS 18_0 like Mac OS X)', platform: 'iPod', maxTouchPoints: 5 },
    { userAgent: IPADOS_UA, platform: 'MacIntel', maxTouchPoints: 5 },
  ];
  for (const path of ['/wallpaper/W1', '/folder/F1']) {
    const html = await (await h.get(path)).text();
    await h.flush();
    for (const device of devices) {
      assert.deepEqual(runOpenAppScript(html, device, 'prismwalls.com'), [`https://www.prismwalls.com${path}`]);
      assert.deepEqual(runOpenAppScript(html, device, 'www.prismwalls.com'), [`https://prismwalls.com${path}`]);
    }
  }
});

test('the emitted script preserves the Android intent fallback and desktop canonical links on both hosts', async (t) => {
  const h = setup(t);
  const html = await (await h.get('/wallpaper/W1')).text();
  await h.flush();
  for (const host of ['prismwalls.com', 'www.prismwalls.com']) {
    assert.deepEqual(runOpenAppScript(html, { userAgent: ANDROID_UA, platform: 'Linux armv8l', maxTouchPoints: 5 }, host), [
      'intent://prismwalls.com/wallpaper/W1#Intent;scheme=https;package=com.hash.prism;'
        + 'S.browser_fallback_url=https%3A%2F%2Fplay.google.com%2Fstore%2Fapps%2Fdetails%3Fid%3Dcom.hash.prism%26referrer%3Dprism_path%253D%25252Fwallpaper%25252FW1;end',
    ]);
    for (const device of [
      { userAgent: DESKTOP_UA, platform: 'Linux x86_64', maxTouchPoints: 0 },
      { userAgent: IPADOS_UA, platform: 'MacIntel', maxTouchPoints: 0 },
    ]) {
      assert.deepEqual(runOpenAppScript(html, device, host), ['https://prismwalls.com/wallpaper/W1']);
    }
  }
});

test('iOS host switching preserves the path, query and fragment for either Prism host', async (t) => {
  const h = setup(t);
  const html = await (await h.get('/wallpaper/W1')).text();
  await h.flush();
  const device = { userAgent: IPHONE_UA, platform: 'iPhone', maxTouchPoints: 5 };
  for (const host of ['prismwalls.com', 'www.prismwalls.com']) {
    assert.deepEqual(runOpenAppScript(html, device, host, [
      'https://prismwalls.com/wallpaper/W1?ref=a%2Fb&source=x#preview',
      'https://www.prismwalls.com/folder/F1?ref=a%2Fb&source=x#preview',
    ]), host === 'prismwalls.com' ? [
      'https://www.prismwalls.com/wallpaper/W1?ref=a%2Fb&source=x#preview',
      'https://www.prismwalls.com/folder/F1?ref=a%2Fb&source=x#preview',
    ] : [
      'https://prismwalls.com/wallpaper/W1?ref=a%2Fb&source=x#preview',
      'https://prismwalls.com/folder/F1?ref=a%2Fb&source=x#preview',
    ]);
  }
});

test('the emitted iOS script never rewrites non-Prism hosts, even when they match the page host', async (t) => {
  const h = setup(t);
  const html = await (await h.get('/wallpaper/W1')).text();
  await h.flush();
  const device = { userAgent: IPHONE_UA, platform: 'iPhone', maxTouchPoints: 5 };
  for (const host of ['external.example', 'www.external.example', 'prismwalls.com.evil.example', 'sub.prismwalls.com']) {
    const external = `https://${host}/wallpaper/W1?ref=a%2Fb#preview`;
    for (const pageHost of ['prismwalls.com', host]) {
      assert.deepEqual(runOpenAppScript(html, device, pageHost, [external]), [external]);
    }
  }
  assert.deepEqual(runOpenAppScript(html, device, 'prismwalls.com', [
    'https://prismwalls.com/wallpaper/W1', 'mailto:hello@example.com', 'javascript:void(0)',
  ]), ['https://www.prismwalls.com/wallpaper/W1', 'mailto:hello@example.com', 'javascript:void(0)']);
});

test('cold and cached catalogue HTML is identical across both Prism hosts and all device classes', async (t) => {
  const h = setup(t);
  const expected = await (await h.get('/wallpaper/W1')).text();
  await h.flush();
  const ctx = { waitUntil(promise) { h.state.pending.push(promise); } };
  for (const cold of [false, true]) {
    for (const host of ['prismwalls.com', 'www.prismwalls.com']) {
      for (const ua of [IPHONE_UA, IPADOS_UA, ANDROID_UA, DESKTOP_UA]) {
        if (cold) h.cache.entries.clear();
        const before = h.state.reads.length;
        const response = await worker.fetch(new Request(`https://${host}/wallpaper/W1`, {
          headers: { 'user-agent': ua },
        }), h.env, ctx);
        assert.equal(response.status, 200);
        assert.equal(await response.text(), expected);
        await h.flush();
        assert.equal(h.state.reads.length - before, cold ? 2 : 0);
      }
    }
  }
});

test('host, request headers, and unrelated queries cannot alter the cached page body', async (t) => {
  const h = setup(t);
  const first = await h.get('/wallpaper/W1');
  const expected = await first.text();
  await h.flush();

  const request = new Request('https://attacker.example/wallpaper/W1?utm_source=changed', {
    headers: { 'user-agent': 'Crawler/1.0', accept: 'application/xml', referer: 'https://attacker.example/' },
  });
  const response = await worker.fetch(request, h.env, { waitUntil(promise) { h.state.pending.push(promise); } });
  assert.equal(await response.text(), expected);
});

test('stale entries are served once while a background refresh runs, then a gone wall reaches clients', async (t) => {
  const clock = stubClock(t);
  const h = setup(t);

  const first = await h.get('/wallpaper/W1');
  const liveBody = await first.text();
  await h.flush();

  clock.advance(700);
  const readsBeforeStale = h.state.reads.length;
  const stale = await h.get('/wallpaper/W1');
  const staleBody = await stale.text();
  await h.flush();
  assert.equal(staleBody, liveBody);
  assert.ok(h.state.reads.length > readsBeforeStale, 'a background revalidation read Firestore');

  h.state.docs['webWalls/W1'] = { state: 'gone', updatedAt: 'y' };
  clock.advance(700);
  const serveStale = await h.get('/wallpaper/W1');
  await serveStale.text();
  await h.flush();
  assert.equal(serveStale.status, 200);

  const gone = await h.get('/wallpaper/W1');
  await gone.text();
  await h.flush();
  assert.equal(gone.status, 410);
});

test('wall and desktop cache entries expire after the stale window when Firestore is unavailable', async (t) => {
  const clock = stubClock(t);
  const h = setup(t);
  const paths = ['/wallpaper/W1', '/wallpaper/DW1?view=desktop'];
  for (const path of paths) {
    const first = await h.get(path);
    assert.equal(first.status, 200, path);
    await first.text();
  }
  await h.flush();

  h.state.firestoreStatus = 503;
  clock.advance(600 + 86400 - 1);
  for (const path of paths) {
    const lastStaleSecond = await h.get(path);
    await lastStaleSecond.text();
    assert.equal(lastStaleSecond.headers.get('cache-control'), 'public, max-age=0, stale-while-revalidate=1', path);
  }
  await h.flush();

  clock.advance(2);
  for (const [path, oldTitle, expectedStatus] of [
    ['/wallpaper/W1', 'Sunset Ridge', 200], ['/wallpaper/DW1?view=desktop', 'Desk Dawn', 200],
  ]) {
    const expired = await h.get(path);
    const body = await expired.text();
    assert.equal(expired.status, expectedStatus, path);
    assert.ok(!body.includes(oldTitle), `${path} must not serve the expired cached page`);
  }
  await h.flush();
});

test('concurrent stale hits share one background refresh per cache key', async (t) => {
  const clock = stubClock(t);
  const h = setup(t);
  await (await h.get('/wallpaper/W1')).text();
  await h.flush();
  clock.advance(700);

  let release;
  h.state.firestoreGate = new Promise((resolve) => { release = resolve; });
  const before = h.state.reads.length;
  const responses = await Promise.all(Array.from({ length: 5 }, () => h.get('/wallpaper/W1')));
  for (const response of responses) await response.text();

  h.state.firestoreGate = null;
  release();
  await h.flush();
  assert.equal(h.state.reads.length - before, 2, 'one wall render reads wall and related page once');
});

test('a Firestore outage keeps the old landing for walls and answers 503 for hubs', async (t) => {
  const h = setup(t, { firestoreStatus: 500 });

  const wall = await h.get('/wallpaper/W1', ANDROID_UA);
  const wallBody = await wall.text();
  assert.equal(wall.status, 200);
  assert.ok(wallBody.includes('Open in Prism'));
  assert.ok(wallBody.includes('noindex,nofollow'));
  assert.ok(wall.headers.get('cache-control').includes('no-store'));

  const hub = await h.get('/wallpapers');
  await hub.text();
  assert.equal(hub.status, 503);
  assert.equal(hub.headers.get('cache-control'), 'no-store');

  const head = await worker.fetch(
    new Request('https://prismwalls.com/wallpaper/W1', { method: 'HEAD', headers: { 'user-agent': ANDROID_UA } }),
    h.env,
    { waitUntil(promise) { h.state.pending.push(promise); } },
  );
  assert.equal(head.status, 200);
  assert.equal(await head.text(), '');
});

test('invalid Firestore JSON is a no-store outage response and is not cached', async (t) => {
  const h = setup(t);
  h.state.invalidFirestoreJson = true;
  const response = await h.get('/wallpapers');
  assert.equal(response.status, 503);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  await response.text();
  await h.flush();
  assert.equal(h.cache.entries.size, 0);
});

test('hubs render with pagination, redirect page=1, and reject bad page numbers', async (t) => {
  const h = setup(t);

  const latest = await h.get('/wallpapers');
  const latestBody = await latest.text();
  assert.equal(latest.status, 200);
  assert.ok(latestBody.includes('<h1>New wallpapers</h1>'));
  assert.ok(latestBody.includes('<link rel="next" href="https://prismwalls.com/wallpapers?page=2">'));
  assert.ok(latestBody.includes('href="/wallpapers?page=2"'));

  const pageOne = await h.get('/wallpapers?page=1');
  await pageOne.text();
  assert.equal(pageOne.status, 301);
  assert.equal(pageOne.headers.get('location'), 'https://prismwalls.com/wallpapers');

  const bad = await h.get('/wallpapers?page=abc');
  await bad.text();
  assert.equal(bad.status, 404);

  const nature = await h.get('/wallpapers/nature');
  const natureBody = await nature.text();
  assert.equal(nature.status, 200);
  assert.ok(natureBody.includes('<h1>Nature wallpapers</h1>'));
  assert.ok(natureBody.includes('<link rel="canonical" href="https://prismwalls.com/wallpapers/nature">'));

  const missingPage = await h.get('/wallpapers/nature?page=2');
  await missingPage.text();
  assert.equal(missingPage.status, 404);
});

test('invalid catalogue routes cache their 404 while page-one redirects bypass the cache', async (t) => {
  const h = setup(t);
  const bad = await h.get('/wallpapers?page=bad');
  assert.equal(bad.status, 404);
  assert.equal(bad.headers.get('cache-control'), 'public, max-age=300');
  await bad.text();
  await h.flush();
  const count = h.cache.entries.size;
  const again = await h.get('/wallpapers?page=other');
  assert.equal(again.status, 404);
  await again.text();
  await h.flush();
  assert.equal(h.cache.entries.size, count);
  assert.equal(h.state.reads.length, 0);

  const redirect = await h.get('/wallpapers?page=1');
  assert.equal(redirect.status, 301);
  assert.equal(redirect.headers.get('cache-control'), null);
  await redirect.text();
  await h.flush();
  assert.equal(h.cache.entries.size, count);
});

test('creator page looks up the lower-case username and renders the profile', async (t) => {
  const h = setup(t);

  const response = await h.get('/creator/Sam');
  const body = await response.text();
  assert.equal(response.status, 200);
  assert.match(body, /<title>Sam K \(@sam\)[^<]*<\/title>/);
  assert.ok(body.includes('I make calm walls'));
  assert.ok(ldJson(body).some((entry) => entry['@type'] === 'ProfilePage'));
  assert.ok(body.includes('href="https://prismwalls.com/user/sam"'));

  const missing = await h.get('/creator/nobody');
  await missing.text();
  assert.equal(missing.status, 404);
});

test('the /folders discover page lists trending and new folders and escapes their names', async (t) => {
  const h = setup(t);
  h.state.docs['webPages/folders'] = {
    kind: 'folders',
    trending: [{ id: 'F1', name: 'Calm <b>Bold</b>', total: 3, covers: [THUMB], owner: null }],
    new: [{ id: 'F2', name: 'Fresh', total: 1, covers: [THUMB], owner: { username: 'sam', name: 'Sam K', hasPage: true } }],
  };

  const response = await h.get('/folders');
  const body = await response.text();

  assert.equal(response.status, 200);
  assert.ok(body.includes('Trending this week'));
  assert.ok(body.includes('New this week'));
  assert.ok(body.includes('Calm &lt;b&gt;Bold&lt;/b&gt;'));
  assert.equal(body.includes('<b>Bold</b>'), false);
  assert.ok(body.includes('href="/folder/F1"'));
  assert.ok(body.includes('href="/folder/F2"'));
});

test('a discover card with a cover that is not a public preview thumb falls back to the app landing', async (t) => {
  const h = setup(t);
  const badCover = 'https://example.com/original.jpg';
  h.state.docs['webPages/folders'] = {
    kind: 'folders',
    trending: [{ id: 'F1', name: 'Calm', total: 3, covers: [badCover], owner: null }],
    new: [],
  };

  const response = await h.get('/folders');
  const body = await response.text();

  assert.equal(response.status, 200);
  assert.equal(body.includes('Trending this week'), false);
  assert.equal(body.includes(badCover), false);
});

test('a missing webPages/folders doc serves the app landing, not the discover page', async (t) => {
  const h = setup(t);
  assert.equal(Object.hasOwn(h.state.docs, 'webPages/folders'), false);

  const response = await h.get('/folders');
  const body = await response.text();

  assert.equal(response.status, 200);
  assert.equal(body.includes('Trending this week'), false);
});

test('the /folders app landing is never stored in the shared edge cache', async (t) => {
  const h = setup(t);

  const android = await h.get('/folders', ANDROID_UA);
  assert.equal(android.status, 200);
  await h.flush();

  assert.equal([...h.cache.entries.keys()].some((key) => key.endsWith('/__catalog/v1/folders')), false);
  const desktop = await (await h.get('/folders')).text();
  assert.notEqual(desktop, await (await h.get('/folders', ANDROID_UA)).text());
});

test('an empty discover page refresh replaces stale discover HTML with the app landing', async (t) => {
  const h = setup(t);
  const clock = stubClock(t);
  h.state.docs['webPages/folders'] = {
    kind: 'folders',
    trending: [{ id: 'F1', name: 'Calm', total: 3, covers: [THUMB], owner: null }],
    new: [],
  };
  const initial = await h.get('/folders');
  const initialBody = await initial.text();
  assert.ok(initialBody.includes('Trending this week'));

  h.state.docs['webPages/folders'] = { kind: 'folders', trending: [], new: [] };
  clock.advance(601);
  const stale = await h.get('/folders');
  assert.ok((await stale.text()).includes('Trending this week'));
  await h.flush();

  const refreshed = await h.get('/folders');
  const body = await refreshed.text();
  assert.equal(body.includes('Trending this week'), false);
  assert.equal(body.includes('Calm'), false);
});

test('sitemaps list the page sitemap and each wall sitemap with its lastmod', async (t) => {
  const h = setup(t);

  const index = await h.get('/sitemap.xml');
  const indexBody = await index.text();
  assert.equal(index.status, 200);
  assert.match(index.headers.get('content-type'), /^application\/xml/);
  assert.ok(indexBody.includes('<loc>https://prismwalls.com/sitemap-pages.xml</loc>'));
  assert.ok(indexBody.includes('<loc>https://prismwalls.com/sitemaps/walls-1.xml</loc><lastmod>2026-10-30T00:00:00.000Z</lastmod>'));
  assert.ok(indexBody.includes('<loc>https://prismwalls.com/sitemaps/walls-2.xml</loc>'));

  const walls = await h.get('/sitemaps/walls-1.xml');
  const wallsBody = await walls.text();
  assert.equal(walls.status, 200);
  assert.equal(wallsBody.match(/<url>/g)?.length, 2);
  assert.ok(wallsBody.includes('<loc>https://prismwalls.com/wallpaper/W1</loc><lastmod>2026-10-30T00:00:00.000Z</lastmod>'));

  const missing = await h.get('/sitemaps/walls-9.xml');
  await missing.text();
  assert.equal(missing.status, 404);
});

test('wall text is escaped in HTML and JSON-LD and sitemap entries cannot break XML', async (t) => {
  const h = setup(t);
  h.state.docs['webWalls/W1'].title = '</script><script>HTML-XSS</script> & "title"';
  h.state.docs['webWalls/W1'].tags = ['</script><script>TAG-XSS</script>'];
  const wallBody = await (await h.get('/wallpaper/W1')).text();
  assert.ok(wallBody.includes('&lt;/script&gt;&lt;script&gt;HTML-XSS&lt;/script&gt;'));
  assert.ok(wallBody.includes('\\u003c/script>\\u003cscript>HTML-XSS\\u003c/script>'));
  assert.doesNotMatch(wallBody, /<script>HTML-XSS/);
  assert.doesNotMatch(wallBody, /<script>TAG-XSS/);
  assert.equal(ldJson(wallBody).find((entry) => entry['@type'] === 'ImageObject').keywords, '</script><script>TAG-XSS</script>');

  h.state.docs['webPages/sitemap~walls-1'].entries = '/wallpaper/W1</loc><script>XML-XSS</script>\t2026-10-30';
  const sitemapBody = await (await h.get('/sitemaps/walls-1.xml')).text();
  assert.ok(sitemapBody.includes('&lt;/loc&gt;&lt;script&gt;XML-XSS&lt;/script&gt;'));
  assert.doesNotMatch(sitemapBody, /<script>XML-XSS/);
});

test('agent wallpaper detail returns hostile public text as JSON and omits gated assets', async (t) => {
  const h = setup(t);
  const title = '</script><script>AGENT-XSS</script> & "title"';
  h.state.docs['webWalls/W1'].title = title;

  const liveResponse = await h.get('/api/v1/wallpapers/W1');
  const live = await liveResponse.json();
  assert.equal(liveResponse.status, 200);
  assert.match(liveResponse.headers.get('content-type'), /^application\/json/);
  assert.equal(live.data.title, title);

  const gatedResponse = await h.get('/api/v1/wallpapers/G1');
  const gated = await gatedResponse.json();
  assert.equal(gatedResponse.status, 200);
  assert.equal(gated.data.title, 'Locked Nebula');
  assert.equal(Object.hasOwn(gated.data, 'thumb'), false);
  assert.equal(Object.hasOwn(gated.data, 'desktop'), false);
});

test('public pages expose no private fields, and unknown stored fields are never printed', async (t) => {
  const h = setup(t);
  h.state.docs['webWalls/W1'].secretField = 'LEAK-123';
  h.state.docs['webPages/creator~sam~1'].creator.email = 'leak@example.com';
  const forbidden = /creatorUid|ownerId|"uid"|email|@example\.com|wallpaper_url|originalProtected|blurKey/i;
  const paths = ['/wallpaper/W1', '/wallpaper/G1', '/folder/F1', '/creator/sam', '/wallpapers', '/sitemap.xml'];

  for (const path of paths) {
    const body = await (await h.get(path)).text();
    assert.doesNotMatch(body, forbidden, path);
    assert.ok(!body.includes('LEAK-123'), path);
    assert.ok(!body.includes('leak@example.com'), path);
  }
});

for (const [name, malformed, leak] of [
  ['title map', { title: { uid: 'TITLE-UID-LEAK' } }, 'TITLE-UID-LEAK'],
  ['width injection', { width: '1\" onload=\"WIDTH-HTML-LEAK' }, 'WIDTH-HTML-LEAK'],
  ['createdAt map', { createdAt: { uid: 'DATE-UID-LEAK' } }, 'DATE-UID-LEAK'],
]) {
  test(`malformed wall ${name} is not printed or cached`, async (t) => {
    const h = setup(t);
    Object.assign(h.state.docs['webWalls/W1'], malformed);
    const response = await h.get('/wallpaper/W1');
    const body = await response.text();
    assert.doesNotMatch(body, new RegExp(leak));
    await h.flush();
    assert.equal(h.cache.entries.size, 0);
  });
}

test('unknown nested wall fields are ignored without rejecting the public projection', async (t) => {
  const h = setup(t);
  h.state.docs['webWalls/W1'].creator.uid = 'CREATOR-UID-LEAK';
  h.state.docs['webPages/creator~sam~1'].items[0].uid = 'CARD-UID-LEAK';

  const response = await h.get('/wallpaper/W1');
  const body = await response.text();
  assert.equal(response.status, 200);
  assert.doesNotMatch(body, /CREATOR-UID-LEAK/);
  const creator = await (await h.get('/creator/sam')).text();
  assert.doesNotMatch(creator, /CARD-UID-LEAK/);
});

for (const thumb of [
  'https://private.example/original.jpg',
  'https://img.prismwalls.com:8443/previews/aaa.img',
  'https://img.prismwalls.com/previews/aaa.img?token=secret',
  'https://img.prismwalls.com/previews/aaa.img#private',
  'https://img.prismwalls.com/previews/a%2F..%2Foriginal.img',
]) {
  test(`live wall rejects unsafe preview URL ${thumb}`, async (t) => {
    const h = setup(t);
    h.state.docs['webWalls/W1'].thumb = thumb;

    const response = await h.get('/wallpaper/W1');
    const body = await response.text();
    assert.equal(response.status, 200);
    assert.doesNotMatch(body, /private\.example|8443|token=secret|#private|original\.img/);
    assert.equal(h.state.previewCalls.length, 0);

    const preview = await h.get('/api/catalog/preview/W1.jpg');
    assert.equal(preview.status, 404);
    assert.equal(h.state.previewCalls.length, 0);

    const og = await h.get('/og/wall/W1.jpg');
    assert.equal(og.status, 302);
    assert.equal(og.headers.get('location'), h.env.OG_FALLBACK_IMAGE);
  });
}

test('preview URL validation follows the configured R2 preview origin and path', async (t) => {
  const h = setup(t);
  h.env.R2_PREVIEW_BASE_URL = 'https://cdn.example/media';
  h.state.docs['webWalls/W1'].thumb = 'https://cdn.example/media/previews/aaa.img';

  const response = await h.get('/og/wall/W1.jpg');
  assert.equal(response.status, 302);
  assert.equal(response.headers.get('location'), h.state.docs['webWalls/W1'].thumb);
});

test('existing share, short link and non-catalogue routes are unchanged and make no catalogue reads', async (t) => {
  const h = setup(t);

  const share = await h.get('/share?id=wall-1&source=prism', ANDROID_UA);
  const shareBody = await share.text();
  assert.equal(share.status, 200);
  assert.ok(shareBody.includes('Get it on Google Play'));
  assert.match(shareBody, /intent:\/\/prismwalls\.com\/share\?/);

  const wallhaven = await h.get('/wallpaper/W1?source=wallhaven');
  assert.equal(wallhaven.status, 200);
  assert.ok((await wallhaven.text()).includes('noindex,nofollow'));

  const position = await h.get('/wallpaper/W1/position');
  await position.text();
  assert.equal(position.status, 200);

  const shortLink = await h.get('/l/AbCdEfG', ANDROID_UA);
  const shortBody = await shortLink.text();
  assert.equal(shortLink.status, 404);
  assert.ok(shortBody.includes('This link is no longer available'));

  assert.equal(h.state.reads.length, 0);
});

test('preview image streams the wallpaperPreview derivative and falls back to the thumb', async (t) => {
  const h = setup(t);

  const preview = await h.get('/api/catalog/preview/W1.jpg');
  assert.equal(preview.status, 200);
  assert.equal(preview.headers.get('content-type'), 'image/jpeg');
  assert.deepEqual([...new Uint8Array(await preview.arrayBuffer())], [1, 2, 3]);
  assert.equal(h.state.reads.length, 1, 'cold miss reads webWalls once');
  assert.deepEqual(new URL(h.state.reads[0]).searchParams.getAll('mask.fieldPaths'), ['state', 'thumb', 'updatedAt']);
  assert.equal(h.state.previewCalls.length, 1);
  const called = new URL(h.state.previewCalls[0]);
  assert.equal(called.origin + called.pathname, PREVIEW_PREFIX);
  assert.equal(called.searchParams.get('id'), 'W1');
  assert.equal(called.searchParams.get('thumb'), THUMB);

  const gated = await h.get('/api/catalog/preview/G1.jpg');
  await gated.text();
  assert.equal(gated.status, 404);
  assert.equal(h.state.previewCalls.length, 1, 'the function was not called for G1');
});

test('preview stale refresh reuses the live check read and refreshes the cache', async (t) => {
  const clock = stubClock(t);
  const h = setup(t);
  const first = await h.get('/api/catalog/preview/W1.jpg');
  await first.arrayBuffer();
  await h.flush();
  assert.equal(h.state.reads.length, 1);
  assert.equal(h.state.previewCalls.length, 1);

  clock.advance(700);
  const nextThumb = 'https://img.prismwalls.com/previews/updated.img';
  h.state.docs['webWalls/W1'].thumb = nextThumb;
  const stale = await h.get('/api/catalog/preview/W1.jpg');
  await stale.arrayBuffer();
  await h.flush();
  assert.equal(stale.status, 200);
  assert.equal(h.state.reads.length, 2, 'stale hit reads webWalls once, not twice');
  assert.equal(h.state.previewCalls.length, 2);
  assert.equal(new URL(h.state.previewCalls[1]).searchParams.get('thumb'), nextThumb);

  await (await h.get('/api/catalog/preview/W1.jpg')).arrayBuffer();
  await h.flush();
  assert.equal(h.state.previewCalls.length, 2, 'the refreshed entry is stored, so the next view is a fresh hit');
});

test('preview stops serving a cached image once the wall is no longer live', async (t) => {
  const h = setup(t);

  const cachedPreview = await h.get('/api/catalog/preview/W1.jpg');
  await cachedPreview.arrayBuffer();
  assert.equal(cachedPreview.status, 200);
  assert.equal(h.state.previewCalls.length, 1);

  h.state.docs['webWalls/W1'].state = h.state.docs['webWalls/G1'].state;
  const priced = await h.get('/api/catalog/preview/W1.jpg');
  await priced.text();
  assert.equal(priced.status, 404);
  assert.equal(priced.headers.get('cache-control'), 'no-store');
  assert.equal(h.state.previewCalls.length, 1, 'the cached image is not served from the edge');
});

test('preview fails closed during a Firestore outage and recovers when the wall is live again', async (t) => {
  const h = setup(t);
  await (await h.get('/api/catalog/preview/W1.jpg')).arrayBuffer();
  assert.equal(h.state.previewCalls.length, 1);

  h.state.firestoreStatus = 503;
  const down = await h.get('/api/catalog/preview/W1.jpg');
  await down.text();
  assert.equal(down.status, 503);
  assert.equal(down.headers.get('cache-control'), 'no-store');
  assert.equal(h.state.previewCalls.length, 1, 'the cached image is not served without the live check');

  h.state.firestoreStatus = null;
  const back = await h.get('/api/catalog/preview/W1.jpg');
  await back.arrayBuffer();
  assert.equal(back.status, 200);
  assert.equal(h.state.previewCalls.length, 1, 'the cached image survives an outage and is served again');
});

test('preview of a deleted wall answers no-store 404 and drops its cached image', async (t) => {
  const h = setup(t);
  await (await h.get('/api/catalog/preview/W1.jpg')).arrayBuffer();
  delete h.state.docs['webWalls/W1'];
  const gone = await h.get('/api/catalog/preview/W1.jpg');
  await gone.text();
  assert.equal(gone.status, 404);
  assert.equal(gone.headers.get('cache-control'), 'no-store');
});

test('preview falls back to a redirect to the thumb when the function returns 404', async (t) => {
  const h = setup(t);
  h.state.previewStatus = 404;

  const response = await h.get('/api/catalog/preview/W1.jpg');
  await response.text();
  assert.equal(response.status, 302);
  assert.equal(response.headers.get('location'), THUMB);
});

test('HEAD on a wall returns 200 with an empty body', async (t) => {
  const h = setup(t);
  const response = await worker.fetch(
    new Request('https://prismwalls.com/wallpaper/W1', { method: 'HEAD', headers: { 'user-agent': DESKTOP_UA } }),
    h.env,
    { waitUntil(promise) { h.state.pending.push(promise); } },
  );
  assert.equal(response.status, 200);
  assert.equal(await response.text(), '');
});

test('desktop mode leads with the monitor and puts the phone beside it, with a Download 1920 × 1200 button', async (t) => {
  const h = setup(t);
  const response = await h.get('/wallpaper/DW1?view=desktop');
  const body = await response.text();

  assert.equal(response.status, 200);
  assert.match(body, /<main class="wall-layout desktop-mode" data-mode="desktop">/);
  const desktopAt = body.indexOf('/api/catalog/desktop/DW1.jpg?v=');
  const phoneAt = body.indexOf('src="/api/catalog/preview/DW1.jpg"');
  assert.ok(desktopAt > 0 && phoneAt > desktopAt, 'the desktop monitor comes before the phone preview');
  assert.ok(body.includes('Download 1920 × 1200'));
  assert.ok(body.includes('href="/api/catalog/download/DW1/desktop.jpg"'));
  assert.ok(body.includes('The full 2560 × 1600 desktop file is in Prism.'));
  assert.ok(!body.includes('role="tablist"'));
  assert.ok(body.includes('<link rel="canonical" href="https://prismwalls.com/wallpaper/DW1">'));
});

test('desktop mode without a desktop companion shows the phone file and set-as-background steps', async (t) => {
  const h = setup(t);
  const body = await (await h.get('/wallpaper/W1?view=desktop')).text();

  assert.match(body, /<main class="wall-layout" data-mode="desktop">/);
  assert.ok(body.includes('Use it on your computer'));
  assert.ok(body.includes('Set as desktop background'));
  assert.ok(body.includes('src="/api/catalog/preview/W1.jpg"'));
  assert.ok(!body.includes('/api/catalog/desktop/'));
});

test('desktop mode keeps the gated page and answers hidden walls with 404', async (t) => {
  const h = setup(t);
  const gated = await (await h.get('/wallpaper/G1?view=desktop')).text();

  assert.ok(gated.includes('Get it in Prism'));
  assert.ok(!gated.includes('/api/catalog/preview/'));
  assert.ok(!gated.includes('/api/catalog/desktop/'));
  assert.ok(!gated.includes('/api/catalog/download/'));
  assert.ok(!gated.includes('data-mode="desktop"'));

  const hidden = await h.get('/wallpaper/H1?view=desktop');
  await hidden.text();
  assert.equal(hidden.status, 404);
});

test('desktop mode reads the same two documents once, and its own cache entry serves the page after that', async (t) => {
  const h = setup(t);
  const cold = await h.get('/wallpaper/DW1?view=desktop');
  await cold.text();
  await h.flush();
  assert.equal(cold.status, 200);
  assert.equal(h.state.reads.length, 2);
  assert.ok(h.state.reads[0].endsWith('/webWalls/DW1'));
  assert.ok(h.state.reads[1].endsWith('/webPages/category~nature~1'));

  const warm = await h.get('/wallpaper/DW1?view=desktop');
  await warm.text();
  await h.flush();
  assert.equal(h.state.reads.length, 2);

  const sameEntry = await h.get('/wallpaper/DW1?view=desktop&utm_source=x');
  await sameEntry.text();
  await h.flush();
  assert.equal(h.state.reads.length, 2);

  const normal = await h.get('/wallpaper/DW1');
  const normalBody = await normal.text();
  await h.flush();
  assert.equal(h.state.reads.length, 4);
  assert.ok(normalBody.includes('role="tablist"'));
  assert.ok(!normalBody.includes('data-mode="desktop"'));

  const phoneView = await (await h.get('/wallpaper/DW1?view=phone')).text();
  await h.flush();
  assert.equal(h.state.reads.length, 4);
  assert.ok(phoneView.includes('role="tablist"'));
  assert.ok(!phoneView.includes('data-mode="desktop"'));
});

function enableCatalogOg(h, { quota = quotaBinding() } = {}) {
  h.env.BROWSER_RENDERING_ACCOUNT_ID = 'acct';
  h.env.BROWSER_RENDERING_API_TOKEN = 'token';
  h.env.AI_QUOTA_DO = quota.binding;
  h.env.OG_IMAGES = h.env.OG_IMAGES ?? new MemoryR2();
  return quota;
}

function mockCatalogScreenshot({ status = 200, reject = false, delay = 20 } = {}) {
  let screenshots = 0;
  let signals = 0;
  const inner = globalThis.fetch;
  globalThis.fetch = async (input, init) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.includes('/browser-rendering/screenshot')) {
      screenshots += 1;
      if (init?.signal) signals += 1;
      if (reject) throw new Error('screenshot failed');
      if (status !== 200) return new Response('down', { status });
      await new Promise((resolve) => setTimeout(resolve, delay));
      return new Response(new Uint8Array([0xff, 0xd8, 0xff, 0xd9]));
    }
    return inner(input, init);
  };
  return {
    count: () => screenshots,
    signals: () => signals,
    restore: () => { globalThis.fetch = inner; },
  };
}

test('catalog OG cold misses single-flight Browser Rendering and stay anonymously readable', async (t) => {
  const h = setup(t);
  enableCatalogOg(h);
  const shot = mockCatalogScreenshot();
  t.after(shot.restore);
  const [first, second] = await Promise.all([h.get('/og/wall/W1.jpg'), h.get('/og/wall/W1.jpg')]);
  assert.equal(first.status, 200);
  assert.equal(second.status, 200);
  assert.equal(first.headers.get('content-type'), 'image/jpeg');
  assert.equal(second.headers.get('content-type'), 'image/jpeg');
  assert.equal(shot.count(), 1);
  await first.arrayBuffer();
  await second.arrayBuffer();
});

test('catalog OG falls back without CF-Connecting-IP and does not store the redirect', async (t) => {
  const h = setup(t);
  enableCatalogOg(h);
  const shot = mockCatalogScreenshot();
  t.after(shot.restore);
  const response = await h.get('/og/wall/W1.jpg', DESKTOP_UA, { 'CF-Connecting-IP': '' });
  assert.equal(response.status, 302);
  assert.equal(response.headers.get('location'), THUMB);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.equal(shot.count(), 0);
  await h.flush();
  assert.equal(h.cache.entries.size, 0);
});

test('catalog OG falls back when the per-IP quota is exhausted and does not poison the card cache', async (t) => {
  const h = setup(t);
  enableCatalogOg(h);
  const shot = mockCatalogScreenshot();
  t.after(shot.restore);
  for (let i = 2; i <= 22; i += 1) {
    h.state.docs[`webWalls/W${i}`] = { ...h.state.docs['webWalls/W1'], title: `Wall ${i}` };
  }
  for (let i = 1; i <= 20; i += 1) {
    const response = await h.get(`/og/wall/W${i}.jpg`);
    assert.equal(response.status, 200, `W${i}`);
    await response.arrayBuffer();
  }
  const limited = await h.get('/og/wall/W21.jpg');
  assert.equal(limited.status, 302);
  assert.equal(limited.headers.get('location'), THUMB);
  assert.equal(limited.headers.get('cache-control'), 'no-store');
  assert.equal(shot.count(), 20);
  await h.flush();
  const cached = await h.get('/og/wall/W1.jpg');
  assert.equal(cached.status, 200);
  assert.equal(cached.headers.get('content-type'), 'image/jpeg');
  await cached.arrayBuffer();
});

test('catalog OG falls back when the Durable Object limiter fails', async (t) => {
  const h = setup(t);
  enableCatalogOg(h);
  h.env.AI_QUOTA_DO = {
    idFromName: () => 'quota-object',
    get: () => ({ fetch: async () => { throw new Error('DO down'); } }),
  };
  const shot = mockCatalogScreenshot();
  t.after(shot.restore);
  const response = await h.get('/og/wall/W1.jpg');
  assert.equal(response.status, 302);
  assert.equal(response.headers.get('location'), THUMB);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.equal(shot.count(), 0);
});

test('catalog OG R2 hits skip the paid limiter and keep the stored jpeg', async (t) => {
  const h = setup(t);
  enableCatalogOg(h);
  const shot = mockCatalogScreenshot();
  t.after(shot.restore);
  const first = await h.get('/og/wall/W1.jpg');
  assert.equal(first.status, 200);
  await first.arrayBuffer();
  assert.equal(shot.count(), 1);
  h.cache.entries.clear();
  h.env.AI_QUOTA_DO = {
    idFromName: () => 'quota-object',
    get: () => ({ fetch: async () => { throw new Error('limiter should not run'); } }),
  };
  const second = await h.get('/og/wall/W1.jpg');
  assert.equal(second.status, 200);
  assert.equal(second.headers.get('content-type'), 'image/jpeg');
  assert.equal(shot.count(), 1);
  await second.arrayBuffer();
});

test('catalog OG stale revalidation does not overwrite a cached jpeg with a rate-limited redirect', async (t) => {
  const clock = stubClock(t);
  const h = setup(t);
  enableCatalogOg(h);
  const shot = mockCatalogScreenshot();
  t.after(shot.restore);
  const first = await h.get('/og/wall/W1.jpg');
  assert.equal(first.status, 200);
  await first.arrayBuffer();
  await h.flush();
  h.env.OG_IMAGES.objects.clear();
  let limiterCalls = 0;
  h.env.AI_QUOTA_DO = {
    idFromName: () => 'quota-object',
    get: () => ({ fetch: async () => {
      limiterCalls += 1;
      return Response.json({ ok: true, allowed: false });
    } }),
  };
  clock.advance(601);
  const stale = await h.get('/og/wall/W1.jpg');
  assert.equal(stale.status, 200);
  await stale.arrayBuffer();
  await h.flush();
  assert.equal(limiterCalls, 1);
  const stillJpeg = await h.get('/og/wall/W1.jpg');
  assert.equal(stillJpeg.status, 200);
  assert.equal(stillJpeg.headers.get('content-type'), 'image/jpeg');
  await stillJpeg.arrayBuffer();
  assert.equal(shot.count(), 1);
});

test('catalog OG falls back ephemerally when the screenshot request is rejected', async (t) => {
  const h = setup(t);
  enableCatalogOg(h);
  const failing = mockCatalogScreenshot({ reject: true });
  t.after(failing.restore);
  const first = await h.get('/og/wall/W1.jpg');
  assert.equal(first.status, 302);
  assert.equal(first.headers.get('location'), THUMB);
  assert.equal(first.headers.get('cache-control'), 'no-store');
  assert.equal(failing.count(), 1);
  assert.equal(failing.signals(), 1);
  await h.flush();
  assert.equal(h.cache.entries.size, 0);
  failing.restore();
  const ok = mockCatalogScreenshot();
  t.after(ok.restore);
  const second = await h.get('/og/wall/W1.jpg');
  assert.equal(second.status, 200);
  assert.equal(second.headers.get('content-type'), 'image/jpeg');
  assert.equal(ok.count(), 1);
  await second.arrayBuffer();
});

test('catalog OG falls back ephemerally when the screenshot returns null', async (t) => {
  const h = setup(t);
  enableCatalogOg(h);
  const shot = mockCatalogScreenshot({ status: 500 });
  t.after(shot.restore);
  const response = await h.get('/og/wall/W1.jpg');
  assert.equal(response.status, 302);
  assert.equal(response.headers.get('location'), THUMB);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.equal(shot.count(), 1);
  await h.flush();
  assert.equal(h.cache.entries.size, 0);
});

test('catalog HTML links external immutable content-hashed CSS with ETag and 304 support', async (t) => {
  const h = setup(t);
  const page = await h.get('/wallpaper/W1');
  const html = await page.text();
  assert.equal(page.status, 200);
  assert.doesNotMatch(html, /<style>/);
  const match = html.match(/<link rel="stylesheet" href="(\/api\/catalog\/style\.[a-f0-9]{16}\.css)">/);
  assert.ok(match, 'catalog HTML should link external hashed stylesheet');

  const cssPath = match[1];
  const css = await h.get(cssPath);
  const cssBody = await css.text();
  assert.equal(css.status, 200);
  assert.equal(css.headers.get('content-type'), 'text/css; charset=utf-8');
  assert.equal(css.headers.get('cache-control'), 'public, max-age=31536000, immutable');
  assert.equal(css.headers.get('x-content-type-options'), 'nosniff');
  assert.equal(Number(css.headers.get('content-length')), Buffer.byteLength(cssBody));
  const etag = css.headers.get('etag');
  assert.match(etag ?? '', /^W\/"[a-f0-9]{16}"$/);
  assert.ok(cssBody.includes('.wall-layout'));

  const notModified = await h.get(cssPath, DESKTOP_UA, { 'if-none-match': etag });
  assert.equal(notModified.status, 304);
  assert.equal(await notModified.text(), '');
  assert.equal(notModified.headers.get('etag'), etag);
  assert.equal(notModified.headers.get('cache-control'), 'public, max-age=31536000, immutable');

  const head = await worker.fetch(new Request(`https://prismwalls.com${cssPath}`, { method: 'HEAD' }), h.env, { waitUntil() {} });
  assert.equal(head.status, 200);
  assert.equal(await head.text(), '');
  assert.equal(head.headers.get('etag'), etag);

  // Older rollover hash still serves CSS without immutable caching so cached HTML never renders unstyled.
  const rollover = await h.get('/api/catalog/style.0000000000000000.css');
  assert.equal(rollover.status, 200);
  assert.equal(rollover.headers.get('cache-control'), 'public, max-age=300');
  assert.equal(await rollover.text(), cssBody);
});

test('catalog cached HTML, sitemaps, previews and OG cards emit weak ETags and answer 304 on revalidation', async (t) => {
  const clock = stubClock(t);
  const h = setup(t);
  enableCatalogOg(h);
  const shot = mockCatalogScreenshot({ delay: 0 });
  t.after(shot.restore);

  for (const path of ['/wallpaper/W1', '/sitemaps/walls-1.xml', '/api/catalog/preview/W1.jpg', '/og/wall/W1.jpg']) {
    const first = await h.get(path);
    assert.equal(first.status, 200, path);
    const body = new Uint8Array(await first.arrayBuffer());
    await h.flush();
    const etag = first.headers.get('etag');
    assert.match(etag ?? '', /^W\/"[a-f0-9]{24}"$/, path);
    assert.equal(Number(first.headers.get('content-length')), body.byteLength, path);

    const readsBefore = h.state.reads.length;
    const imagesBefore = h.state.previewCalls.length;
    const revalidated = await h.get(path, DESKTOP_UA, { 'if-none-match': etag });
    assert.equal(revalidated.status, 304, path);
    assert.equal((await revalidated.arrayBuffer()).byteLength, 0, path);
    assert.equal(revalidated.headers.get('etag'), etag, path);
    assert.match(revalidated.headers.get('cache-control') ?? '', /^public, max-age=/, path);
    // A preview reads the wall once, so a wall that got a price stops serving. The image still comes from the cache.
    const gateReads = path.startsWith('/api/catalog/preview/') ? 1 : 0;
    assert.equal(h.state.reads.length, readsBefore + gateReads, `${path} 304 should come from edge cache`);
    assert.equal(h.state.previewCalls.length, imagesBefore, `${path} 304 should not fetch the image`);

    // Strong-quoted match per RFC 9110 weak comparison and multi-tag list.
    const strongTag = etag.slice(2);
    const multiMatch = await h.get(path, DESKTOP_UA, { 'if-none-match': `"other", ${strongTag}` });
    assert.equal(multiMatch.status, 304, `${path} multi-tag`);

    const mismatch = await h.get(path, DESKTOP_UA, { 'if-none-match': 'W/"000000000000000000000000"' });
    assert.equal(mismatch.status, 200, `${path} mismatch`);
    await mismatch.arrayBuffer();
  }

  // Stale-while-revalidate 304 still kicks off background refresh.
  const wallEtag = (await h.get('/wallpaper/W1')).headers.get('etag');
  clock.advance(700);
  const readsBeforeStale = h.state.reads.length;
  const stale304 = await h.get('/wallpaper/W1', DESKTOP_UA, { 'if-none-match': wallEtag });
  assert.equal(stale304.status, 304);
  await h.flush();
  assert.ok(h.state.reads.length > readsBeforeStale, 'stale 304 should still trigger background refresh');
});

test('catalog preview negotiates Accept: image/webp safely with Vary and isolated cache keys', async (t) => {
  const h = setup(t);
  h.state.previewWebp = true;

  const webp = await h.get('/api/catalog/preview/W1.jpg', DESKTOP_UA, { accept: 'image/webp,image/*,*/*;q=0.8' });
  assert.equal(webp.status, 200);
  assert.equal(webp.headers.get('content-type'), 'image/webp');
  assert.equal(webp.headers.get('vary'), 'Accept');
  assert.deepEqual([...new Uint8Array(await webp.arrayBuffer())], [0x52, 0x49, 0x46, 0x46]);
  await h.flush();
  assert.equal(h.state.previewAccepts[0], 'image/webp, image/jpeg');

  // A JPEG-only client must NOT get the cached WebP variant.
  const jpeg = await h.get('/api/catalog/preview/W1.jpg', DESKTOP_UA, { accept: 'image/jpeg,*/*' });
  assert.equal(jpeg.status, 200);
  assert.equal(jpeg.headers.get('content-type'), 'image/jpeg');
  assert.equal(jpeg.headers.get('vary'), 'Accept');
  assert.deepEqual([...new Uint8Array(await jpeg.arrayBuffer())], [1, 2, 3]);
  await h.flush();
  assert.equal(h.state.previewCalls.length, 2);

  // Subsequent hits for each variant come from their isolated cache keys.
  const webpHit = await h.get('/api/catalog/preview/W1.jpg', DESKTOP_UA, { accept: 'image/webp' });
  const jpegHit = await h.get('/api/catalog/preview/W1.jpg', DESKTOP_UA, { accept: 'image/jpeg' });
  assert.equal(webpHit.headers.get('content-type'), 'image/webp');
  assert.equal(jpegHit.headers.get('content-type'), 'image/jpeg');
  assert.equal(h.state.previewCalls.length, 2);

  // 304 on preview preserves Vary: Accept.
  const webp304 = await h.get('/api/catalog/preview/W1.jpg', DESKTOP_UA, {
    accept: 'image/webp',
    'if-none-match': webpHit.headers.get('etag'),
  });
  assert.equal(webp304.status, 304);
  assert.equal(webp304.headers.get('vary'), 'Accept');
});

test('agent endpoints cache in edge cache, emit ETags/304, and send Firestore mask.fieldPaths excluding blur', async (t) => {
  const h = setup(t);
  h.state.docs['webWalls/W1'].blur = 'data:image/jpeg;base64,' + 'A'.repeat(2048);

  // Static metadata endpoints: 1h cache + 24h SWR + ETag + 304.
  for (const path of ['/openapi.json', '/api/v1/pricing', '/.well-known/agent-card.json', '/.well-known/api-catalog']) {
    const first = await h.get(path);
    assert.equal(first.status, 200, path);
    assert.equal(first.headers.get('cache-control'), 'public, max-age=3600, stale-while-revalidate=86400', path);
    const etag = first.headers.get('etag');
    assert.match(etag ?? '', /^W\/"[a-f0-9]{16}"$/, path);
    await first.text();

    const revalidated = await h.get(path, DESKTOP_UA, { 'if-none-match': etag });
    assert.equal(revalidated.status, 304, path);
    assert.equal(await revalidated.text(), '', path);
    assert.equal(revalidated.headers.get('etag'), etag, path);
  }

  // Dynamic catalog endpoints: mask.fieldPaths excludes blur, edge-cached with ETag/304.
  const list = await h.get('/api/v1/wallpapers');
  assert.equal(list.status, 200);
  assert.equal(list.headers.get('cache-control'), 'public, max-age=60, stale-while-revalidate=240');
  const listEtag = list.headers.get('etag');
  assert.match(listEtag ?? '', /^W\/"[a-f0-9]{24}"$/);
  const listBody = await list.json();
  assert.equal(listBody.data[0].id, 'W1');
  await h.flush();

  assert.equal(h.state.batchMasks.length, 1, 'expected one webWalls batch read');
  const [wallListMask] = h.state.batchMasks;
  assert.ok(wallListMask.includes('state') && wallListMask.includes('title'));
  assert.ok(!wallListMask.includes('blur'), 'mask.fieldPaths must exclude blur');
  assert.ok(!wallListMask.includes('desktop'), 'list read mask.fieldPaths should exclude detail-only desktop field');

  const readsAfterList = h.state.reads.length;
  const listCached = await h.get('/api/v1/wallpapers?utm_source=ignored');
  assert.equal(listCached.status, 200);
  assert.equal(h.state.reads.length, readsAfterList, 'second list read should hit caches.default');
  await listCached.text();

  const list304 = await h.get('/api/v1/wallpapers', DESKTOP_UA, { 'if-none-match': listEtag });
  assert.equal(list304.status, 304);
  assert.equal(await list304.text(), '');
  assert.equal(h.state.reads.length, readsAfterList);

  const detail = await h.get('/api/v1/wallpapers/W1');
  assert.equal(detail.status, 200);
  const detailEtag = detail.headers.get('etag');
  await detail.json();
  await h.flush();
  const wallDetailReads = h.state.reads.filter((u) => new URL(u).pathname.endsWith('/webWalls/W1'));
  const detailMask = new URL(wallDetailReads.at(-1)).searchParams.getAll('mask.fieldPaths');
  assert.ok(detailMask.includes('description') && detailMask.includes('desktop'));
  assert.ok(!detailMask.includes('blur'));

  const readsAfterDetail = h.state.reads.length;
  const detail304 = await h.get('/api/v1/wallpapers/W1', DESKTOP_UA, { 'if-none-match': detailEtag });
  assert.equal(detail304.status, 304);
  assert.equal(h.state.reads.length, readsAfterDetail);

  const cats = await h.get('/api/v1/categories');
  assert.equal(cats.status, 200);
  const catsEtag = cats.headers.get('etag');
  assert.deepEqual((await cats.json()).data, [{ slug: 'nature', name: 'Nature', count: 30 }]);
  await h.flush();
  const catsRead = h.state.reads.at(-1);
  assert.deepEqual(new URL(catsRead).searchParams.getAll('mask.fieldPaths'), ['categories']);
  const readsAfterCats = h.state.reads.length;
  const cats304 = await h.get('/api/v1/categories', DESKTOP_UA, { 'if-none-match': catsEtag });
  assert.equal(cats304.status, 304);
  assert.equal(h.state.reads.length, readsAfterCats);
});

const PLAY = 'https://play.google.com/store/apps/details?id=com.hash.prism';
const INVITE = 'ABCDEFGHJK';

/** The app path in every Google Play link of a page, read the way the app reads it: decode once, then once more. */
function installPaths(html) {
  const direct = [...html.matchAll(/href="(https:\/\/play\.google\.com[^"]*)"/g)].map((match) => match[1]);
  const fallbacks = [...html.matchAll(/S\.browser_fallback_url=([^;]+);end/g)].map((match) => decodeURIComponent(match[1]));
  assert.ok(direct.length > 0, 'the page has a Google Play link');
  return [...new Set([...direct, ...fallbacks].map((href) => {
    const referrer = new URL(href.replaceAll('&amp;', '&')).searchParams.get('referrer');
    return referrer == null ? null : decodeURIComponent(referrer.replace(/^prism_path=/, ''));
  }))];
}

async function storeLink(h, code, type, path, preview = {}) {
  await h.env.LINKS_KV.put(code, JSON.stringify({ code, type, canonical_url: `https://prismwalls.com${path}`, preview, version: 2 }));
}

test('Google Play links carry the page to open after the install', async (t) => {
  const h = setup(t);
  const longThumb = encodeURIComponent(`https://img.prismwalls.com/previews/${'a'.repeat(64)}.img`);
  await storeLink(h, 'WaLLshare', 'share', `/share?id=W1&source=prism&provider=Prism&thumb=${longThumb}`);
  await storeLink(h, 'WaLLhaven', 'share', '/share?id=abc123&source=wallhaven&provider=Wallhaven');
  await storeLink(h, 'InviteAA', 'refer', '/refer/uid-1');
  for (const [path, expected] of [
    ['/l/WaLLshare', '/wallpaper/W1'],
    ['/l/WaLLhaven', '/wallpaper/abc123?source=wallhaven'],
    ['/l/InviteAA', '/refer/uid-1'],
    ['/user/nopage', '/user/nopage'],
    ['/user/nopage?fbclid=x1', '/user/nopage'],
    [`/refer/uid-1?fbclid=${'x'.repeat(500)}`, '/refer/uid-1'],
    [`/folder/F1?invite=${INVITE}`, `/folder/F1?invite=${INVITE}`],
    ['/wallpaper/W1', '/wallpaper/W1'],
    ['/folder/F1', '/folder/F1'],
    ['/creator/sam', '/user/sam'],
  ]) {
    assert.deepEqual(installPaths(await (await h.get(path, ANDROID_UA)).text()), [expected], path);
  }
});

test('the install path stops at 512 bytes and is never cut', () => {
  const referrer = (path) => new URL(playStoreLink(`https://prismwalls.com${path}`, PLAY)).searchParams.get('referrer');
  const longest = `/user/${'a'.repeat(512 - 'prism_path='.length - '%2Fuser%2F'.length)}`;
  assert.equal(referrer(longest).length, 512);
  assert.equal(decodeURIComponent(referrer(longest).slice('prism_path='.length)), longest);
  assert.equal(playStoreLink(`https://prismwalls.com${longest}a`, PLAY), PLAY);
});

test('a folder invite opened on the web keeps the invite, for public and private folders', async (t) => {
  const h = setup(t);
  for (const id of ['F1', 'privateFolder']) {
    for (const query of [`invite=${INVITE}`, `invite=${INVITE}&fbclid=x1`]) {
      const response = await h.get(`/folder/${id}?${query}`, ANDROID_UA);
      const body = await response.text();
      assert.equal(response.status, 200, `${id}?${query}`);
      assert.ok(body.includes('An invite to a folder on Prism'));
      assert.ok(body.includes(`href="intent://prismwalls.com/folder/${id}?invite=${INVITE}#Intent`), `${id}?${query}`);
    }
  }
  assert.ok((await (await h.get('/folder/F1?invite=bad')).text()).includes('Calm'), 'a bad code still shows the folder');
});

test('a computer that opens a wall share gets the wall page, and only when that page has the wall', async (t) => {
  const h = setup(t);
  await storeLink(h, 'WaLLshare', 'share', '/share?id=W1&source=prism');
  for (const path of ['/l/WaLLshare', '/share?id=W1&source=prism']) {
    const laptop = await h.get(path, DESKTOP_UA);
    assert.equal(laptop.status, 302, path);
    assert.equal(laptop.headers.get('location'), '/wallpaper/W1?view=desktop');
    assert.equal(laptop.headers.get('cache-control'), 'no-store');
    for (const ua of [ANDROID_UA, IPHONE_UA, 'facebookexternalhit/1.1']) {
      assert.equal((await h.get(path, ua)).status, 200, `${path} ${ua}`);
    }
  }
  for (const id of ['G1', 'H1', 'D1', 'missing']) {
    assert.equal((await h.get(`/share?id=${id}&source=prism`, DESKTOP_UA)).status, 200, id);
  }
  assert.equal((await h.get('/share?id=W1&source=wallhaven', DESKTOP_UA)).status, 200);
  h.state.firestoreStatus = 503;
  const outage = await h.get('/l/WaLLshare', DESKTOP_UA);
  assert.equal(outage.status, 200);
  assert.ok((await outage.text()).includes('Get it on Google Play'));
});

test('a link never leads to a public page that cannot show the wall or the creator', async (t) => {
  const h = setup(t);
  h.state.docs['webWalls/BAD'] = { state: 'live' };
  h.state.docs['webWalls/NOTHUMB'] = { state: 'live', updatedAt: 'x', title: 'No thumb' };
  h.state.docs['webPages/creator~bad~1'] = { creator: { username: 'bad' } };
  for (const path of ['/share?id=BAD', '/share?id=NOTHUMB', '/user/bad']) {
    assert.equal((await h.get(path, DESKTOP_UA)).status, 200, path);
  }
});

test('a Firestore outage shows the card for a page link with extra query keys, not the store', async (t) => {
  const h = setup(t, { firestoreStatus: 503 });
  for (const path of ['/wallpaper/W1?view=desktop', '/wallpaper/W1?fbclid=x1', '/folder/F1?fbclid=x1', '/folders?fbclid=x1']) {
    const response = await h.get(path, ANDROID_UA);
    assert.equal(response.status, 200, path);
    assert.ok((await response.text()).includes(`href="intent://prismwalls.com${path.split('?')[0]}#Intent`), path);
  }
});

test('a link gives up on a slow Firestore after two seconds and shows the card', async (t) => {
  const h = setup(t);
  const waits = [];
  t.mock.method(AbortSignal, 'timeout', (ms) => { waits.push(ms); return new AbortController().signal; });
  for (const [path, ua] of [['/share?id=W1', DESKTOP_UA], ['/user/nopage', ANDROID_UA], ['/refer/uid-1', 'WhatsApp/2.23']]) {
    await h.get(path, ua);
  }
  assert.deepEqual(waits, [2000, 2000, 2000]);
});

test('a shared profile leads to the creator page, or to a card with a round photo', async (t) => {
  const h = setup(t);
  const photo = 'https://lh3.googleusercontent.com/a/photo';
  await storeLink(h, 'Prof1eAA', 'user', '/user/Sam', { image_source_url: photo });
  await storeLink(h, 'NoPageAA', 'user', '/user/nopage', { image_source_url: photo });
  for (const path of ['/user/sam', '/l/Prof1eAA']) {
    for (const ua of [ANDROID_UA, IPHONE_UA, DESKTOP_UA]) {
      const response = await h.get(path, ua);
      assert.equal(response.status, 302, `${path} ${ua}`);
      assert.equal(response.headers.get('location'), '/creator/sam');
    }
  }
  assert.equal((await h.get('/l/Prof1eAA', 'WhatsApp/2.23')).status, 200);
  const card = await h.get('/l/NoPageAA', ANDROID_UA);
  assert.equal(card.status, 200);
  assert.ok((await card.text()).includes(`<img class="hero avatar" src="${photo}"`));
  assert.equal((await h.get('/user/someone%40example.com', ANDROID_UA)).status, 200);
});

test('the invite page and preview state the reward from the economy config, and never guess it', async (t) => {
  const h = setup(t);
  await storeLink(h, 'InviteAA', 'refer', '/refer/uid-1', { title: 'Maya invited you to Prism', description: 'Old text.' });
  const read = async (ua) => (await h.get('/l/InviteAA', ua)).text();
  for (const award of [undefined, {}, { referral: 0 }, { referral: 'many' }, { referral: 1001 }]) {
    h.state.docs['economyConfig/current'] = award ? { award } : {};
    const body = await read(ANDROID_UA);
    assert.ok(body.includes('Old text.'), JSON.stringify(award));
    assert.doesNotMatch(body, /coins/);
  }
  h.state.docs['economyConfig/current'] = { award: { referral: 70 } };
  for (const ua of [ANDROID_UA, IPHONE_UA, DESKTOP_UA, 'WhatsApp/2.23']) {
    const body = await read(ua);
    assert.ok(body.includes('property="og:description" content="New to Prism? Join from this invite and you both get 70 coins."'), ua);
  }
  const iphone = await read(IPHONE_UA);
  assert.ok(iphone.includes('After you install Prism, come back here and tap Open in Prism, so your invite counts.'));
  assert.equal(iphone.match(/og\/invite-\d\.jpg/g).length, 3, 'no photo shows the invite gallery');
});

/** Runs the emitted script against the few DOM calls it makes. */
function runNotOpened({ userAgent, host = 'prismwalls.com', referrer = '' }) {
  const listeners = {};
  const windowListeners = {};
  const timers = [];
  const order = ['open', 'store'];
  let primary = 'open';
  const open = { classList: { remove: () => { primary = null; } }, addEventListener: (name, run) => { listeners[name] = run; },
    parentNode: { insertBefore: () => order.reverse() } };
  const store = { classList: { add: () => { primary = 'store'; } }, closest: () => null };
  const note = { textContent: '', scrollIntoView() {} };
  const document = { referrer, visibilityState: 'visible',
    querySelector: (selector) => selector === '[data-open]' ? open : selector === '[data-open-note]' ? note : store,
    addEventListener: (name, run) => { listeners[name] = run; }, removeEventListener() {} };
  const window = { addEventListener: (name, run) => { windowListeners[name] = run; }, removeEventListener() {} };
  vm.runInNewContext(NOT_OPENED_SCRIPT, { URL, document, window, navigator: { userAgent, platform: '', maxTouchPoints: 5 },
    location: { host }, setTimeout: (run) => timers.push(run) });
  return { listeners, windowListeners, timers, document, result: () => ({ note: note.textContent, first: order[0], primary }) };
}

test('iPhone: the App Store leads only when the tap came back from the other Prism host', () => {
  const quiet = { note: '', first: 'open', primary: 'open' };
  for (const [host, referrer, bounced] of [
    ['www.prismwalls.com', 'https://prismwalls.com/', true],
    ['prismwalls.com', 'https://www.prismwalls.com/', true],
    ['prismwalls.com', '', false],
    ['prismwalls.com', 'https://prismwalls.com/wallpapers', false],
    ['prismwalls.com', 'https://www.example.com/', false],
  ]) {
    assert.deepEqual(runNotOpened({ userAgent: IPHONE_UA, host, referrer }).result(), bounced
      ? { note: 'Prism did not open. Get it from the App Store first.', first: 'store', primary: 'store' } : quiet, `${host} ${referrer}`);
  }
  assert.deepEqual(runNotOpened({ userAgent: DESKTOP_UA, host: 'www.prismwalls.com', referrer: 'https://prismwalls.com/' }).result(), quiet);
});

test('Android: Google Play leads only when the page is still on screen after the tap', () => {
  const ignored = runNotOpened({ userAgent: ANDROID_UA });
  assert.equal(ignored.result().note, '');
  ignored.listeners.click();
  ignored.timers[0]();
  assert.match(ignored.result().note, /^Prism did not open\. .*Google Play\.$/);
  assert.equal(ignored.result().first, 'store');

  const opened = runNotOpened({ userAgent: ANDROID_UA });
  opened.listeners.click();
  opened.document.visibilityState = 'hidden';
  opened.listeners.visibilitychange();
  opened.document.visibilityState = 'visible';
  opened.timers[0]();
  assert.equal(opened.result().note, '', 'the app opened and the person came back');

  const asked = runNotOpened({ userAgent: ANDROID_UA });
  asked.listeners.click();
  asked.windowListeners.blur();
  asked.timers[0]();
  assert.equal(asked.result().note, '', 'the browser still asks whether to open the app');
});

test('the open link sends the referrer that the iPhone check reads, and no marker', async (t) => {
  const h = setup(t);
  for (const path of ['/share?id=W1', '/wallpaper/W1']) {
    const body = await (await h.get(path, IPHONE_UA)).text();
    assert.match(body, /<a class="btn primary" data-open referrerpolicy="origin" href="[^"#]+"/, path);
    assert.ok(body.includes(`<script>${NOT_OPENED_SCRIPT}</script>`), path);
    assert.ok(!body.includes('opened=1'), path);
  }
});

test('the "did not open" note stays in the accessibility tree while it is empty, so a screen reader announces it', async (t) => {
  const h = setup(t);
  const landing = await (await h.get('/refer/uid-1', ANDROID_UA)).text();
  const page = await (await h.get('/wallpapers', ANDROID_UA)).text();
  const css = await (await h.get(page.match(/href="(\/api\/catalog\/style\.[^"]+)"/)[1])).text();
  for (const style of [landing, css]) assert.doesNotMatch(style, /\.open-note:empty\s*\{[^}]*display/);
});

test('Get the app goes to /download from the header and the footer, on phones too', async (t) => {
  const h = setup(t);
  const body = await (await h.get('/wallpapers', ANDROID_UA)).text();
  assert.equal(body.match(/href="\/download">Get the app</g).length, 2);
  assert.ok(!body.includes('#download'));
  const css = await (await h.get(body.match(/href="(\/api\/catalog\/style\.[^"]+)"/)[1])).text();
  assert.doesNotMatch(css, /a\.get\{display:none\}/);
});

test('catalogue pages use sized favicon icons instead of the 1024px ios.png', async (t) => {
  const h = setup(t);
  for (const path of ['/wallpapers', '/wallpaper/W1', '/folder/F1', '/wallpapers/not/a/page']) {
    const body = await (await h.get(path)).text();
    assert.ok(body.includes('<link rel="icon" href="/assets/favicon-32.png" sizes="32x32" type="image/png">'), path);
    assert.ok(body.includes('<link rel="icon" href="/assets/ios-192.png" sizes="192x192" type="image/png">'), path);
    assert.ok(body.includes('<link rel="apple-touch-icon" href="/assets/apple-touch-icon.png" sizes="180x180" type="image/png">'), path);
    assert.ok(!body.includes('/assets/ios.png'), path);
  }
});

test('preview forwards snapped w= param with separate cache keys and supports Range 206 and 416', async (t) => {
  const h = setup(t);
  const full = await h.get('/api/catalog/preview/W1.jpg');
  assert.equal(full.status, 200);
  assert.equal(full.headers.get('accept-ranges'), 'bytes');
  await full.arrayBuffer();
  await h.flush();
  assert.equal(new URL(h.state.previewCalls[0]).searchParams.get('w'), null);

  const small = await h.get('/api/catalog/preview/W1.jpg?w=600');
  assert.equal(small.status, 200);
  await small.arrayBuffer();
  await h.flush();
  assert.equal(new URL(h.state.previewCalls[1]).searchParams.get('w'), '600');

  const snapped = await h.get('/api/catalog/preview/W1.jpg?w=800');
  assert.equal(snapped.status, 200);
  await snapped.arrayBuffer();
  await h.flush();
  assert.equal(new URL(h.state.previewCalls[2]).searchParams.get('w'), '1170');

  const partial = await worker.fetch(
    new Request('https://prismwalls.com/api/catalog/preview/W1.jpg', { headers: { range: 'bytes=0-1' } }),
    h.env,
    { waitUntil(p) { h.state.pending.push(p); } },
  );
  assert.equal(partial.status, 206);
  assert.equal(partial.headers.get('content-range'), 'bytes 0-1/3');
  assert.deepEqual([...new Uint8Array(await partial.arrayBuffer())], [1, 2]);

  const invalid = await worker.fetch(
    new Request('https://prismwalls.com/api/catalog/preview/W1.jpg', { headers: { range: 'bytes=99-' } }),
    h.env,
    { waitUntil(p) { h.state.pending.push(p); } },
  );
  assert.equal(invalid.status, 416);
  assert.equal(invalid.headers.get('content-range'), 'bytes */3');
});

test('catalog OG image uses mask.fieldPaths and supports Range 206 and 416 on R2-backed image', async (t) => {
  const h = setup(t);
  const ogBytes = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 5, 6]);
  // Seed R2 object under the exact key renderOgImage will check.
  const wall = h.state.docs['webWalls/W1'];
  const ogR2 = {
    async get() {
      return { body: ogBytes, httpMetadata: { contentType: 'image/jpeg' } };
    },
    async put() {},
  };
  h.env.OG_IMAGES = ogR2;

  const first = await h.get('/og/wall/W1.jpg');
  assert.equal(first.status, 200);
  assert.equal(first.headers.get('accept-ranges'), 'bytes');
  await first.arrayBuffer();
  await h.flush();
  assert.deepEqual(
    new URL(h.state.reads[0]).searchParams.getAll('mask.fieldPaths'),
    ['state', 'thumb', 'updatedAt', 'title', 'category', 'creator', 'creatorName', 'width', 'height'],
  );

  const partial = await worker.fetch(
    new Request('https://prismwalls.com/og/wall/W1.jpg', { headers: { range: 'bytes=2-5' } }),
    h.env,
    { waitUntil(p) { h.state.pending.push(p); } },
  );
  assert.equal(partial.status, 206);
  assert.equal(partial.headers.get('content-range'), `bytes 2-5/${ogBytes.length}`);
  assert.deepEqual(new Uint8Array(await partial.arrayBuffer()), ogBytes.subarray(2, 6));

  const oob = await worker.fetch(
    new Request('https://prismwalls.com/og/wall/W1.jpg', { headers: { range: 'bytes=99-' } }),
    h.env,
    { waitUntil(p) { h.state.pending.push(p); } },
  );
  assert.equal(oob.status, 416);
  assert.equal(oob.headers.get('content-range'), `bytes */${ogBytes.length}`);
  assert.ok(wall.thumb);
});

test('hasLiveWallPage and referralCoins use mask.fieldPaths and referralCoins edge-caches for 5 minutes', async (t) => {
  const clock = stubClock(t);
  const h = setup(t);
  await storeLink(h, 'Share1AA', 'share', '/share?id=W1&source=prism&provider=Prism', {});
  const shareResp = await h.get('/l/Share1AA', DESKTOP_UA);
  assert.equal(shareResp.status, 302);
  assert.deepEqual(new URL(h.state.reads[0]).searchParams.getAll('mask.fieldPaths'), ['state', 'thumb', 'updatedAt']);

  h.state.reads.length = 0;
  h.state.docs['economyConfig/current'] = { award: { referral: 75, daily: 10 }, other: 'ignored' };
  await storeLink(h, 'Ref1AAAA', 'refer', '/refer/uid-1', { title: 'Invite', description: 'Old' });

  const first = await (await h.get('/l/Ref1AAAA', ANDROID_UA)).text();
  await h.flush();
  assert.ok(first.includes('75 coins'));
  assert.equal(h.state.reads.length, 1);
  assert.deepEqual(new URL(h.state.reads[0]).searchParams.getAll('mask.fieldPaths'), ['award.referral']);

  // Second request within 5 minutes hits edgeCache and skips Firestore.
  const second = await (await h.get('/l/Ref1AAAA', IPHONE_UA)).text();
  assert.ok(second.includes('75 coins'));
  assert.equal(h.state.reads.length, 1, 'referralCoins should hit edgeCache within 5 minutes');

  // After 5 minutes (301s), referralCoins refreshes from Firestore.
  clock.advance(301);
  h.state.docs['economyConfig/current'] = { award: { referral: 90 } };
  const third = await (await h.get('/l/Ref1AAAA', ANDROID_UA)).text();
  await h.flush();
  assert.ok(third.includes('90 coins'));
  assert.equal(h.state.reads.length, 2, 'referralCoins refreshes after 5 minute TTL');
});
