import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { webcrypto } from 'node:crypto';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { AiQuotaCoordinator, classifyCategory, gptImageSize, seedreamImageSize, thumbnailDimensions } from '../src/ai.ts';
import {composeDuoPrompt, parseDuoPrompt, imageDimensions} from '../src/ai_duo_prompt.ts';
import {hasBannedDuoPhrase} from '../src/duo_reveal_spec.ts';
import { verifyFirebaseIdTokenFromRequest } from '../src/firebase_auth.ts';
import { FIRESTORE_ORIGIN, computeWeakEtag } from '../src/http_cache.ts';
import worker from '../src/index.ts';
import { formatCount, renderOgCardHtml } from '../src/og_card.ts';
import { iosUniversalLinkUrl } from '../src/page_kit.ts';

// Landings read public Firestore documents. No test in this file may reach the real database.
const networkFetch = globalThis.fetch;
const blockedFirestore = (url) => url.startsWith('https://firestore.googleapis.com/')
  || url.startsWith(`${FIRESTORE_ORIGIN}/`);
globalThis.fetch = (input, init) => blockedFirestore(`${input?.url ?? input}`)
  ? Promise.resolve(new Response('', { status: 503 })) : networkFetch(input, init);

globalThis.crypto ??= webcrypto;

const projectId = 'prism-test-project';
const { publicKey, privateKey } = await crypto.subtle.generateKey(
  {
    name: 'RSASSA-PKCS1-v1_5',
    modulusLength: 2048,
    publicExponent: new Uint8Array([1, 0, 1]),
    hash: 'SHA-256',
  },
  true,
  ['sign', 'verify'],
);
const publicJwk = {
  ...await crypto.subtle.exportKey('jwk', publicKey),
  kid: 'test-key',
  use: 'sig',
  alg: 'RS256',
};
const jwksCache = JSON.stringify({
  fetchedAt: new Date().toISOString(),
  expiresAtMs: Date.now() + 60_000,
  keys: [publicJwk],
});

test('Firebase verifier accepts a valid signed token and rejects tampering', async () => {
  const token = await makeToken({ sub: 'user-1' });
  const env = authEnv();
  const request = new Request('https://worker.test/api/ai/generations', {
    headers: { authorization: `Bearer ${token}` },
  });

  assert.equal((await verifyFirebaseIdTokenFromRequest(request, env))?.userId, 'user-1');

  const parts = token.split('.');
  parts[2] = `${parts[2][0] === 'A' ? 'B' : 'A'}${parts[2].slice(1)}`;
  const tampered = new Request(request, { headers: { authorization: `Bearer ${parts.join('.')}` } });
  assert.equal(await verifyFirebaseIdTokenFromRequest(tampered, env), null);
});

test('malformed JWT segments and non-object claims return unauthorized without outbound calls', async () => {
  const signed = (await makeToken({ sub: 'alice' })).split('.');
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async () => { throw new Error('must not fetch keys or providers'); };
  try {
    for (const token of [
      '!!!!!!!!!!!!!!!!!!!!.e30.signature',
      'eyJhbGciOiJSUzI1NiJ9.!!!!!!!!!.signature',
      `${base64Url(JSON.stringify({ alg: 'RS256', kid: 'test-key' }))}.${base64Url('null')}.signature`,
      `${base64Url('null')}.${base64Url('{}')}.signature`,
      `${base64Url('not json')}.${base64Url('{}')}.signature`,
      `${base64Url('[]')}.${base64Url('{}')}.signature`,
      `${signed[0]}.${signed[1]}.!!!!!!!!!!!!`,
    ]) {
      const response = await postGeneration(workerEnv(), {}, token);
      assert.equal(response.status, 401, token);
    }
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test('Firebase verifier rejects missing or invalid project claims before key lookup', async () => {
  const env = {
    FIREBASE_PROJECT_ID: projectId,
    AI_STATE_KV: { get: async () => { throw new Error('unexpected JWKS lookup'); } },
  };

  const invalidClaims = [
    { sub: 'user-1', aud: 'other-project' },
    { sub: 'user-1', iss: 'https://securetoken.google.com/other-project' },
    { sub: 'user-1', exp: Math.floor(Date.now() / 1000) - 3600 },
    { sub: '' },
  ];
  for (const claims of invalidClaims) {
    const token = await makeToken(claims);
    assert.equal(
      await verifyFirebaseIdTokenFromRequest(
        new Request('https://worker.test', { headers: { authorization: `Bearer ${token}` } }),
        env,
      ),
      null,
      `Expected claims ${JSON.stringify(claims)} to be rejected`,
    );
  }
});

test('Worker routes association requests and rejects unauthenticated AI generation', async () => {
  const association = await worker.fetch(
    new Request('https://prismwalls.com/.well-known/apple-app-site-association'),
    workerEnv(),
    { waitUntil() {} },
  );
  assert.equal(association.status, 200);
  const associatedPaths = (await association.json()).applinks.details[0].paths;
  for (const path of ['/share', '/share/*', '/user/*', '/shop', '/drops', '/leaderboard', '/draw', '/coin-history']) {
    assert.ok(associatedPaths.includes(path), `AASA paths missing ${path}`);
  }

  const aiResponse = await worker.fetch(
    new Request('https://prismwalls.com/api/ai/generations', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ prompt: 'A quiet mountain lake', qualityTier: 'fast' }),
    }),
    workerEnv(),
    { waitUntil() {} },
  );
  assert.equal(aiResponse.status, 401);
});

test('AI variations enforce generation ownership before quota or provider work', async () => {
  const token = await makeToken({ sub: 'alice' });
  const kv = new MemoryKv([
    ['ai:firebase:jwks:v1', jwksCache],
    ['ai:gen:gen-owned-by-bob', JSON.stringify({
      generationId: 'gen-owned-by-bob',
      userId: 'bob',
      prompt: 'A quiet mountain lake',
      stylePreset: 'minimal',
      qualityTier: 'fast',
      width: 1080,
      height: 1920,
    })],
  ]);
  let quotaCalls = 0;
  const env = workerEnv({
    AI_STATE_KV: kv,
    AI_QUOTA_DO: {
      idFromName: () => 'quota-object',
      get: () => ({ fetch: async () => { quotaCalls += 1; throw new Error('unexpected quota call'); } }),
    },
  });

  const originalFetch = globalThis.fetch;
  let outboundCalls = 0;
  globalThis.fetch = async () => {
    outboundCalls += 1;
    throw new Error('unexpected outbound network or provider call');
  };
  let response;
  try {
    response = await worker.fetch(
      new Request('https://prismwalls.com/api/ai/generations/gen-owned-by-bob/variations', {
        method: 'POST',
        headers: {
          authorization: `Bearer ${token}`,
          'content-type': 'application/json',
        },
        body: JSON.stringify({ variationPrompt: 'warmer light' }),
      }),
      env,
      { waitUntil() {} },
    );
  } finally {
    globalThis.fetch = originalFetch;
  }

  assert.equal(response.status, 403);
  assert.equal(quotaCalls, 0);
  assert.equal(outboundCalls, 0);
});

test('quota coordinator enforces user caps and provider budgets, then releases reservations', async () => {
  const storage = new MemoryStorage();
  const coordinator = new AiQuotaCoordinator({ storage });
  const capRequest = (userId) => quotaRequest({
    op: 'user_daily_cap_try_increment', userId, dayKey: '2026-09-29', cap: 1,
  });

  assert.deepEqual(await responseJson(await coordinator.fetch(capRequest('alice'))), {
    ok: true, allowed: true, current: 1,
  });
  assert.deepEqual(await responseJson(await coordinator.fetch(capRequest('alice'))), {
    ok: true, allowed: false, current: 1,
  });

  const reserve = () => quotaRequest({
    op: 'provider_budget_reserve',
    provider: 'fal',
    dayKey: '2026-09-29',
    monthKey: '2026-09',
    estimatedCostUsd: 0.01,
    dailyBudgetUsd: 0.01,
    monthlyBudgetUsd: 0.01,
  });
  const firstReservation = await responseJson(await coordinator.fetch(reserve()));
  assert.equal(firstReservation.allowed, true);
  assert.equal((await responseJson(await coordinator.fetch(reserve()))).allowed, false);
  assert.deepEqual(
    await responseJson(await coordinator.fetch(quotaRequest({
      op: 'provider_budget_release', reservationId: firstReservation.reservationId,
    }))),
    { ok: true, released: true },
  );
  assert.equal((await responseJson(await coordinator.fetch(reserve()))).allowed, true);
});

const ANDROID_UA = 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/126.0 Mobile Safari/537.36';
const IOS_UA = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1';
const DESKTOP_UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/126.0 Safari/537.36';
const PUBLIC_OG_THUMB = `https://img.prismwalls.com/previews/${'a'.repeat(64)}.img`;
const SHARE_PATH = `/share?id=wall-1&source=prism&provider=Prism&thumb=${encodeURIComponent(PUBLIC_OG_THUMB)}`;

async function getShare(userAgent, path = SHARE_PATH, env = workerEnv({
  PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
  APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
})) {
  return worker.fetch(
    new Request(`https://prismwalls.com${path}`, { headers: { 'user-agent': userAgent } }),
    env,
    { waitUntil() {} },
  );
}

test('share landing page renders on Android with an intent link and no instant redirect', async () => {
  const response = await getShare(ANDROID_UA);
  assert.equal(response.status, 200);
  assert.match(response.headers.get('content-type'), /text\/html/);
  const body = await response.text();
  assert.doesNotMatch(body, /cloudfunctions\.net\/ownedThumbnail/);
  assert.doesNotMatch(body, /x\.jpg/);
  assert.match(body, /wall-1 - Prism/);
  assert.match(body, /Open in Prism/);
  assert.match(body, /intent:\/\/prismwalls\.com\/share\?[^"]*#Intent;scheme=https;package=com\.hash\.prism;S\.browser_fallback_url=/);
  assert.match(body, />Get it on Google Play</);
  assert.doesNotMatch(body, />Download on the App Store</);
  assert.doesNotMatch(body, /http-equiv="refresh"/);
  assert.doesNotMatch(body, /location\.replace/);
  assert.match(body, /property="og:image"/);
});

test('share landing page offers the universal link and App Store on iOS, both stores on desktop', async () => {
  const ios = await (await getShare(IOS_UA)).text();
  // A link to the page's own host stays in Safari, so iOS gets the other associated host.
  assert.match(ios, /href="https:\/\/www\.prismwalls\.com\/share\?id=wall-1[^"]*"[^>]*>Open in Prism/);
  assert.match(ios, /Download on the App Store/);
  assert.doesNotMatch(ios, /Get it on Google Play/);

  const desktop = await (await getShare(DESKTOP_UA)).text();
  assert.match(desktop, /Get it on Google Play/);
  assert.match(desktop, /Download on the App Store/);
  assert.doesNotMatch(desktop, />Open in Prism</);
});

test('iOS universal links switch only the exact Prism hosts', () => {
  const suffix = '/share?id=wall-1&utm_campaign=warm%2Fwood#preview';
  for (const [pageHost, otherHost] of [
    ['prismwalls.com', 'www.prismwalls.com'],
    ['www.prismwalls.com', 'prismwalls.com'],
  ]) {
    assert.equal(iosUniversalLinkUrl(`https://${pageHost}${suffix}`, pageHost), `https://${otherHost}${suffix}`);
    assert.equal(iosUniversalLinkUrl(`https://${otherHost}${suffix}`, pageHost), `https://${otherHost}${suffix}`);
  }
  for (const target of [
    'https://example.com/share?id=wall-1',
    'https://www.example.com/share?id=wall-1',
    'https://prismwalls.com.example.com/share?id=wall-1',
    'https://prismwalls.com:8443/share?id=wall-1',
  ]) {
    assert.equal(iosUniversalLinkUrl(target, new URL(target).host), target, target);
  }
});

test('legacy iOS landings hand off to a different associated host without changing the canonical host', async () => {
  const env = workerEnv({
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
    LINKS_KV: new MemoryKv([storedLink('AbCdEfGh', 'share', '/share?id=wall-1', {})]),
  });
  for (const host of ['prismwalls.com', 'www.prismwalls.com']) {
    for (const path of ['/share?id=wall-1', '/user/alice', '/setup/desk', '/refer/alice',
      '/dashboard/search?utm_campaign=warm%2Fwood', '/l/AbCdEfGh']) {
      const response = await worker.fetch(
        new Request(`https://${host}${path}`, { headers: { 'user-agent': IOS_UA } }), env, { waitUntil() {} },
      );
      assert.equal(response.status, 200, `${host}${path}`);
      const body = await response.text();
      const openUrl = new URL(body.match(/href="([^"]+)"[^>]*>Open in Prism/)[1].replaceAll('&amp;', '&'));
      assert.equal(openUrl.host, host === 'prismwalls.com' ? 'www.prismwalls.com' : 'prismwalls.com', `${host}${path}`);
      assert.equal(openUrl.pathname, path.startsWith('/l/') ? '/share' : new URL(`https://${host}${path}`).pathname);
      assert.match(body, /<link rel="canonical" href="https:\/\/prismwalls\.com\//);
      assert.match(body, /app-id=6670200846, app-argument=https:\/\/prismwalls\.com\//);
      assert.doesNotMatch(body, /Get it on Google Play/);
    }
  }
});

test('both universal-link hosts retain Worker routes, AASA paths and app entitlements', async () => {
  const routes = [...readFileSync(new URL('../wrangler.toml', import.meta.url), 'utf8').matchAll(/^pattern = "([^"]+)"$/gm)]
    .map((match) => match[1]);
  const entitlements = readFileSync(new URL('../../../../ios/Runner/Runner.entitlements', import.meta.url), 'utf8');
  const matchesGlob = (value, pattern) => new RegExp(`^${pattern.split('*')
    .map((part) => part.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('.*')}$`).test(value);
  for (const host of ['prismwalls.com', 'www.prismwalls.com']) {
    assert.ok(entitlements.includes(`<string>applinks:${host}</string>`), host);
    for (const associationPath of ['/.well-known/apple-app-site-association', '/apple-app-site-association']) {
      assert.ok(routes.some((route) => matchesGlob(`${host}${associationPath}`, route)), `${host}${associationPath}`);
      const response = await worker.fetch(new Request(`https://${host}${associationPath}`), workerEnv(), { waitUntil() {} });
      assert.equal(response.status, 200);
      const details = (await response.json()).applinks.details[0];
      assert.equal(details.appID, 'X2955Z4CKQ.com.hash.prism');
      for (const path of ['/wallpaper/wall-1', '/folder/folder-1', '/share', '/user/alice', '/setup/desk', '/refer/alice',
        '/dashboard/search', '/l/AbCdEfGh']) {
        assert.ok(details.paths.some((pattern) => matchesGlob(path, pattern)), `${host}${path} must be associated`);
        assert.ok(routes.some((route) => matchesGlob(`${host}${path}`, route)), `${host}${path} must reach the Worker`);
      }
    }
    assert.ok(routes.some((route) => matchesGlob(`${host}/creator/alice`, route)), `${host}/creator/alice`);
  }
});

test('share landing page drops preview images from hosts that are not allowlisted', async () => {
  const body = await (await getShare(
    ANDROID_UA,
    '/share?id=wall-2&thumb=https%3A%2F%2Fevil.example.com%2Fx.jpg',
  )).text();
  assert.doesNotMatch(body, /src="[^"]*evil\.example\.com/);
  assert.doesNotMatch(body, /og:image" content="[^"]*evil\.example\.com/);
  assert.equal((await getShare(ANDROID_UA, '/share')).status, 200);
});

test('share previews allow only configured opaque R2 objects or GitHub thumbnail paths', async () => {
  const hash = 'a'.repeat(64);
  const base = 'https://cdn.example.test/assets';
  const endpoint = `${base}/previews/${hash}.img`;
  for (const [image, allowed] of [
    [endpoint, true],
    [endpoint.replace('https:', 'http:'), false],
    [`${base}/previews/${'A'.repeat(64)}.img`, false],
    [endpoint.replace('https://', 'https://user:pass@'), false],
    [`${endpoint}?token=secret`, false],
    [`${endpoint}#fragment`, false],
    [`${base}/previews/${hash}.jpg`, false],
    [`${base}/originals/${hash}.img`, false],
    [`${endpoint}/extra`, false],
    ['https://raw.githubusercontent.com/Hash-Studios/Prism/main/walls/thumb_wall-1.jpg', true],
    ['https://raw.githubusercontent.com/hash-studios/Prism/main/thumb_wall-1.jpg', true],
    ['https://prismwalls.com/api/ai/assets/ai/studio/thumb_job-1.jpg', true],
    ['https://prismwalls.com/api/ai/assets/ai/studio/job-1.jpg', false],
    ['https://prismwalls.com/api/ai/assets/ai/studio/thumb_job-1.jpg?original=1', false],
    ['https://raw.githubusercontent.com/Hash-Studios/Prism/main/walls/wall-1.jpg', false],
    ['https://raw.githubusercontent.com/Hash-Studios/Prism/main/walls/thumb_wall-1.jpg?token=secret', false],
    ['https://raw.githubusercontent.com/Hash-Studios/Prism/main/walls/private-original.jpg', false],
    ['https://raw.githubusercontent.com/Attacker/Prism/main/walls/thumb_wall-1.jpg', false],
    [`https://cdn.example.test:8443/assets/previews/${hash}.img`, false],
  ]) {
    const body = await (await getShare(ANDROID_UA, `/share?id=wall&source=prism&thumb=${encodeURIComponent(image)}`,
      workerEnv({
        R2_PREVIEW_BASE_URL: base,
        GH_USERNAME: 'Hash-Studios',
        GH_REPO_WALLS: 'Prism',
        PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
        APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
      }))).text();
    assert.equal(body.includes(image), allowed, image);
  }
});

test('allowlisted app pages have safe generic landings on both web hosts', async () => {
  for (const host of ['prismwalls.com', 'www.prismwalls.com']) {
    const response = await worker.fetch(
      new Request(`https://${host}/dashboard/search?utm_campaign=a%2Fb`, { headers: { 'user-agent': ANDROID_UA } }),
      workerEnv({
        PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
        APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
      }),
      { waitUntil() {} },
    );
    assert.equal(response.status, 200);
    const body = await response.text();
    assert.match(body, /Open in Prism/);
    assert.match(body, /Get it on Google Play/);
    assert.match(body, /intent:\/\/prismwalls\.com\/dashboard\/search\?utm_campaign=a%2Fb#Intent;scheme=https/);
  }
});

test('broader Cloudflare route prefixes pass unrelated website paths to the origin', async () => {
  const originalFetch = globalThis.fetch;
  const originRequests = [];
  globalThis.fetch = async (request) => {
    originRequests.push(new Request(request));
    return new Response('Next.js origin', { status: 200 });
  };
  try {
    for (const url of [
      'https://prismwalls.com/shopper',
      'https://prismwalls.com/shareholder?campaign=summer',
      'https://www.prismwalls.com/library-tools',
    ]) {
      const response = await worker.fetch(new Request(url), workerEnv(), { waitUntil() {} });
      assert.equal(response.status, 200, url);
      assert.equal(await response.text(), 'Next.js origin', url);
    }
    const postResponse = await worker.fetch(
      new Request('https://prismwalls.com/shopper', { method: 'POST', body: 'submitted' }),
      workerEnv(),
      { waitUntil() {} },
    );
    assert.equal(postResponse.status, 200);
    assert.equal(await postResponse.text(), 'Next.js origin');

    for (const url of [
      'https://prismwalls.com/api/not-a-worker-route',
      'https://prismwalls.com/.well-known/not-a-file',
    ]) {
      const ownedMiss = await worker.fetch(new Request(url), workerEnv(), { waitUntil() {} });
      assert.equal(ownedMiss.status, 404, url);
    }
    const unsupportedMethod = await worker.fetch(
      new Request('https://prismwalls.com/shop', { method: 'POST', body: 'submitted' }),
      workerEnv(),
      { waitUntil() {} },
    );
    assert.equal(unsupportedMethod.status, 404);
  } finally {
    globalThis.fetch = originalFetch;
  }
  assert.deepEqual(originRequests.map((request) => [request.url, request.method]), [
    ['https://prismwalls.com/shopper', 'GET'],
    ['https://prismwalls.com/shareholder?campaign=summer', 'GET'],
    ['https://www.prismwalls.com/library-tools', 'GET'],
    ['https://prismwalls.com/shopper', 'POST'],
  ]);
  assert.equal(await originRequests.at(-1).text(), 'submitted');
});

test('every Dart deep-link catalog example resolves to a Worker landing', async () => {
  const catalogPath = new URL('../../../../lib/core/router/deep_link_route_catalog.dart', import.meta.url);
  const source = readFileSync(fileURLToPath(catalogPath), 'utf8');
  const examples = [
    ...[...source.matchAll(/DeepLinkRouteExample\(\s*'([^']+)'/g)].map((match) => match[1]),
    '/wallpaper/wall1/position?provider=wallhaven&utm_campaign=warm%2Fwood',
    '/clock-preview?wallpaperId=wall1&provider=prism',
    '/choose-wallpaper?workflow=photoPreview',
    '/choose-wallpaper?workflow=clockPreview',
  ];
  assert.ok(examples.length > 0, 'expected deep-link route catalog examples');

  for (const example of examples) {
    const uri = new URL(example, 'https://prismwalls.com');
    if (uri.pathname === '/') continue; // Next.js owns the marketing homepage.
    for (const host of ['prismwalls.com', 'www.prismwalls.com']) {
      const response = await worker.fetch(
        new Request(`https://${host}${uri.pathname}${uri.search}`, { headers: { 'user-agent': ANDROID_UA } }),
        workerEnv({
          PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
          APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
        }),
        { waitUntil() {} },
      );
      assert.equal(response.status, 200, `${host}${uri.pathname}${uri.search}`);
    }
  }
});

test('challenge links cover both hosts, campaigns, associations and app fallbacks', async (t) => {
  t.mock.method(globalThis, 'fetch', async () => { throw new Error('Challenge links must not fetch remote data'); });
  const env = workerEnv({
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
  });
  for (const host of ['prismwalls.com', 'www.prismwalls.com']) {
    for (const suffix of ['', '?utm_source=mail', '?utm_medium=social', '?utm_campaign=warm%2Fwood',
      '?utm_source=mail&utm_medium=social&utm_campaign=warm%2Fwood']) {
      const path = `/challenges/2026-10-26${suffix}`;
      for (const ua of [ANDROID_UA, IOS_UA, 'Twitterbot']) {
        const response = await worker.fetch(new Request(`https://${host}${path}`, {
          headers: { 'user-agent': ua },
        }), env, { waitUntil() {} });
        assert.equal(response.status, 200, `${host}${path}`);
        const html = await response.text();
        assert.match(html, /Weekly challenge - Prism/);
        assert.match(html, /Explore this weekly wallpaper challenge in Prism\./);
        assert.ok(html.includes(path.replaceAll('&', '&amp;')), path);
        if (ua === ANDROID_UA) assert.match(html, /#Intent;scheme=https/);
      }
    }
    for (const path of ['/.well-known/apple-app-site-association', '/apple-app-site-association']) {
      const response = await worker.fetch(new Request(`https://${host}${path}`), env, { waitUntil() {} });
      assert.ok((await response.json()).applinks.details[0].paths.includes('/challenges/*'));
    }
  }
  for (const path of ['/challenges/2026-10-26', '/challenges/2024-02-26', '/challenges/0000-01-03',
    '/challenges/9999-12-27?utm_source=mail&utm_campaign=a%2Fb']) {
    const response = await postLink(env, { type: 'page', payload: { path } });
    assert.equal(response.status, 201, path);
    const record = JSON.parse(await env.LINKS_KV.get((await response.json()).code));
    assert.equal(record.canonical_url, `https://prismwalls.com${path}`);
    assert.equal(record.preview.title, 'Weekly challenge - Prism');
  }
});

test('challenge links reject unsupported roots, invalid dates, extra segments and query keys', async (t) => {
  t.mock.method(globalThis, 'fetch', async () => { throw new Error('Challenge links must not fetch remote data'); });
  const env = workerEnv({ PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism' });
  for (const path of ['/challenges', '/challenges/', '/challenges/2026-10-27', '/challenges/2026-02-30',
    '/challenges/2026-13-01', '/challenges/2026-00-01', '/challenges/2026-10-00',
    '/challenges/2026-1-26', '/challenges/26-10-26', '/challenges/+010000-01-03',
    '/challenges/2026-10-26T00:00:00Z', '/challenges/2026-10-26/entries',
    '/challenges/2026-10-26%2Fentries', '/challenges/not-a-date',
    '/challenges/2026-10-26?next=other', '/challenges/2026-10-26?utm_source=a&utm_source=b']) {
    for (const host of ['prismwalls.com', 'www.prismwalls.com']) {
      const response = await worker.fetch(new Request(`https://${host}${path}`), env, { waitUntil() {} });
      assert.equal(response.status, 302, `${host}${path}`);
    }
    const response = await postLink(env, { type: 'page', payload: { path } });
    assert.equal(response.status, 400, path);
    assert.equal((await response.json()).error, 'invalid_canonical_url', path);
  }
});

test('direct app landings preserve encoded query values and reject unsupported workflows', async () => {
  const env = workerEnv({
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
  });
  const path = '/wallpaper/wall1/position?provider=wallhaven&utm_campaign=warm%2Fwood';
  const response = await worker.fetch(
    new Request(`https://prismwalls.com${path}`, { headers: { 'user-agent': ANDROID_UA } }),
    env,
    { waitUntil() {} },
  );
  assert.equal(response.status, 200);
  assert.match(await response.text(), /intent:\/\/prismwalls\.com\/wallpaper\/wall1\/position\?provider=wallhaven&amp;utm_campaign=warm%2Fwood#Intent;scheme=https/);

  for (const path of [
    '/choose-wallpaper?workflow=unsupported',
    '/choose-wallpaper?workflow=photoPreview&workflow=clockPreview',
    '/clock-preview?wallpaperId=wall1&provider=unsupported',
    '/wallpaper/wall1/position?provider=downloaded',
    '/dashboard/search?query=sunset',
    '/gallery?ids=W1',
    '/gallery?ids=W1,bad%2Fid',
    '/gallery?ids=W1,W2&title=Picks',
  ]) {
    const invalid = await worker.fetch(new Request(`https://prismwalls.com${path}`), env, { waitUntil() {} });
    assert.equal(invalid.status, 302, path);
    assert.match(invalid.headers.get('location') ?? '', /^https:\/\/play\.google\.com\//, path);
  }
});

test('page short links preserve typed app paths and reject schemes, hosts and unlisted paths', async () => {
  const env = workerEnv();
  const valid = await postLink(env, { type: 'page', payload: { path: '/drops/week-42?utm_source=mail&utm_campaign=a%2Fb' } });
  assert.equal(valid.status, 201);
  const saved = JSON.parse(await env.LINKS_KV.get((await valid.json()).code));
  assert.equal(saved.type, 'page');
  assert.equal(saved.canonical_url, 'https://prismwalls.com/drops/week-42?utm_source=mail&utm_campaign=a%2Fb');

  const encodedCollection = await postLink(env, {
    type: 'page',
    payload: { path: '/collection/soft%20light?utm_source=mail&utm_campaign=room%2Fone' },
  });
  assert.equal(encodedCollection.status, 201);
  const encodedRecord = JSON.parse(await env.LINKS_KV.get((await encodedCollection.json()).code));
  assert.equal(encodedRecord.canonical_url, 'https://prismwalls.com/collection/soft%20light?utm_source=mail&utm_campaign=room%2Fone');

  for (const path of [
    'https://evil.example/redirect', '//evil.example/redirect', 'prism://shop', '/privacy',
    '/drops/..%2Fprivacy', '/collection/%2Fsecret', '/coin-history?next=javascript%3Aalert%281%29',
  ]) {
    const response = await postLink(env, { type: 'page', payload: { path } });
    assert.equal(response.status, 400, path);
    assert.equal((await response.json()).error, 'invalid_canonical_url', path);
  }
});

test('legacy user, setup and referral aliases remain safe on web landings', async () => {
  for (const path of [
    '/profile/maya?utm_source=mail',
    '/fprofile?username=maya',
    '/share-setup?setupName=calm-room',
    '/referral?inviterId=inviter-1&utm_campaign=summer',
    '/user?identifier=maya&utm_source=mail',
    '/refer?userID=inviter-1',
  ]) {
    const response = await getShare(
      ANDROID_UA,
      path,
      workerEnv({
        PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
        APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
      }),
    );
    assert.equal(response.status, 200, path);
    assert.match(await response.text(), /Open in Prism/, path);
  }
});

test('redeem deep link returns the direct app landing that carries the code to the app', async () => {
  const response = await getShare(
    ANDROID_UA,
    '/redeem?code=ABCDEFGH23',
    workerEnv({
      PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
      APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
    }),
  );
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('referrer-policy'), 'no-referrer');
  const body = await response.text();
  assert.match(body, /Open in Prism/);
  assert.match(body, /prismwalls\.com\/redeem\?code=ABCDEFGH23/);
});

test('redeem short links do not print codes when stored record types drift', async () => {
  const warnings = [];
  const originalWarn = console.warn;
  console.warn = (...args) => warnings.push(args);
  try {
    const env = workerEnv({
      LINKS_KV: new MemoryKv([storedLink('AbCdEfGh', 'share', '/redeem?code=ABCDEFGH23', {})]),
      PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
      APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
    });
    const response = await getShare(ANDROID_UA, '/l/AbCdEfGh', env);
    assert.equal(response.status, 200);
    assert.equal(warnings.length, 1);
    assert.doesNotMatch(JSON.stringify(warnings), /ABCDEFGH23/);
    assert.equal(response.headers.get('referrer-policy'), 'no-referrer');
  } finally {
    console.warn = originalWarn;
  }
});

test('short link page for a stored share record renders the same landing', async () => {
  const links = new MemoryKv([['AbCdEfGh', JSON.stringify({
    code: 'AbCdEfGh',
    type: 'share',
    canonical_url: `https://prismwalls.com${SHARE_PATH}`,
    created_at: new Date().toISOString(),
    preview: { title: 'Sunset - Prism', username: 'maya', image_source_url: 'https://images.pexels.com/a.jpg' },
    version: 1,
  })]]);
  const env = workerEnv({
    LINKS_KV: links,
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
  });
  const body = await (await getShare(ANDROID_UA, '/l/AbCdEfGh', env)).text();
  assert.match(body, /Sunset - Prism/);
  assert.match(body, /by @maya/);
  assert.doesNotMatch(body, /cloudfunctions\.net\/ownedThumbnail/);
  assert.doesNotMatch(body, /http-equiv="refresh"/);

  const queryAlias = await getShare(ANDROID_UA, '/l?code=AbCdEfGh&utm_source=campaign', env);
  assert.equal(queryAlias.status, 200);
  assert.match(await queryAlias.text(), /Sunset - Prism/);
  for (const invalid of [
    '/l?code=short',
    '/l?code=AbCdEfGh&code=Another1',
    '/l?code=AbCdEfGh&redirect=https%3A%2F%2Fevil.example',
  ]) {
    assert.equal((await getShare(ANDROID_UA, invalid, env)).status, 400, invalid);
  }
});

function aiEnv(kv, coordinator, overrides = {}) {
  return workerEnv({
    AI_STATE_KV: kv,
    AI_QUOTA_DO: {
      idFromName: () => 'quota-object',
      get: () => ({ fetch: (url, init) => coordinator.fetch(new Request(url, init)) }),
    },
    FAL_API_KEY: 'test-key',
    ...overrides,
  });
}

async function postGeneration(env, extra = {}, token = undefined) {
  const bearer = token ?? await makeToken({ sub: 'alice' });
  return worker.fetch(
    new Request('https://prismwalls.com/api/ai/generations', {
      method: 'POST',
      headers: { authorization: `Bearer ${bearer}`, 'content-type': 'application/json' },
      body: JSON.stringify({ prompt: 'A quiet mountain lake', qualityTier: 'fast', ...extra }),
    }),
    env,
    { waitUntil() {} },
  );
}

function mockFal({
  providerStatus = 200, imageSize = 4096, imageStatus = 200, contentType = 'image/png', firestore = null,
  stats = {}, falPayload = {},
} = {}) {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (input, init) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.startsWith('https://firestore.googleapis.com/') && firestore != null) {
      stats.firestore = (stats.firestore ?? 0) + 1;
      return firestore(url, init);
    }
    if (url.startsWith('https://fal.run/')) {
      stats.fal = (stats.fal ?? 0) + 1;
      stats.falRequest = { url, authorization: new Headers(init.headers).get('authorization'), body: JSON.parse(init.body) };
      const image = { url: 'https://fal.media/image.png' };
      return providerStatus === 200
        ? Response.json({ images: [image], ...falPayload })
        : new Response('boom', { status: providerStatus });
    }
    if (url === 'https://fal.media/image.png') {
      if (imageStatus !== 200) return new Response('gone', { status: imageStatus });
      return new Response(new Uint8Array(imageSize), { headers: { 'content-type': contentType } });
    }
    throw new Error(`unexpected fetch ${url}`);
  };
  return () => { globalThis.fetch = originalFetch; };
}

function fakeClock() {
  const original = { now: Date.now, setTimeout: globalThis.setTimeout, clearTimeout: globalThis.clearTimeout };
  let now = original.now();
  let id = 0;
  const timers = new Map();
  const firedAt = [];
  Date.now = () => now;
  globalThis.setTimeout = (callback, delay) => {
    const timerId = ++id;
    timers.set(timerId, { at: now + Number(delay), callback });
    return timerId;
  };
  globalThis.clearTimeout = (timerId) => timers.delete(timerId);
  return {
    firedAt,
    now: () => now,
    advance(duration) {
      const target = now + duration;
      while (true) {
        const due = [...timers].sort((a, b) => a[1].at - b[1].at).find(([, timer]) => timer.at <= target);
        if (due == null) break;
        const [timerId, timer] = due;
        now = timer.at;
        timers.delete(timerId);
        firedAt.push(now);
        timer.callback();
      }
      now = target;
    },
    restore() {
      Date.now = original.now;
      globalThis.setTimeout = original.setTimeout;
      globalThis.clearTimeout = original.clearTimeout;
    },
  };
}

function aiKv(hardUserDailyCap = 1) {
  const kv = new MemoryKv([
    ['ai:firebase:jwks:v1', jwksCache],
    ['ai:routing:active', JSON.stringify({ hardUserDailyCap })],
  ]);
  kv.delete = async (key) => kv.del(key);
  return kv;
}

test('a failed generation gives the daily cap back so the user can retry', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  const env = aiEnv(aiKv(), coordinator);

  const restoreFailing = mockFal({ providerStatus: 500 });
  try {
    assert.equal((await postGeneration(env)).status, 502);
  } finally {
    restoreFailing();
  }

  const restoreWorking = mockFal();
  try {
    assert.equal((await postGeneration(env)).status, 200);
    assert.equal((await postGeneration(env)).status, 429);
  } finally {
    restoreWorking();
  }
});

test('an unsafe output keeps the daily cap because the provider already billed', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  const env = aiEnv(aiKv(), coordinator);

  const restoreUnsafe = mockFal({ imageSize: 16 });
  try {
    assert.equal((await postGeneration(env)).status, 502);
  } finally {
    restoreUnsafe();
  }

  const restoreWorking = mockFal();
  try {
    assert.equal((await postGeneration(env)).status, 429);
  } finally {
    restoreWorking();
  }
});

test('an unsafe output stops the request so a second provider is never billed', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  const kv = aiKv();
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    fallbackOrder: ['fal', 'gemini'],
    providers: { gemini: { enabled: true, weight: 0 } },
  }));
  const env = aiEnv(kv, coordinator, { GEMINI_API_KEY: 'test-gemini-key' });

  let providerCalls = 0;
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (input) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.startsWith('https://fal.run/')) {
      providerCalls += 1;
      return Response.json({ images: [{ url: 'https://fal.media/image.png' }] });
    }
    if (url === 'https://fal.media/image.png') {
      return new Response(new Uint8Array(16), { headers: { 'content-type': 'image/png' } });
    }
    if (url.startsWith('https://generativelanguage.googleapis.com/')) {
      providerCalls += 1;
      return Response.json({
        candidates: [{ content: { parts: [{ inlineData: { data: 'AAAA', mimeType: 'image/png' } }] } }],
      });
    }
    throw new Error(`unexpected fetch ${url}`);
  };
  try {
    assert.equal((await postGeneration(env)).status, 502);
  } finally {
    globalThis.fetch = originalFetch;
  }
  assert.equal(providerCalls, 1);
});

test('a failed image download keeps the daily cap and the budget spend because fal already billed', async () => {
  const storage = new MemoryStorage();
  const coordinator = new AiQuotaCoordinator({ storage });
  const env = aiEnv(aiKv(), coordinator);

  const restoreBroken = mockFal({ imageStatus: 500 });
  try {
    assert.equal((await postGeneration(env)).status, 502);
    assert.equal((await postGeneration(env)).status, 429);
  } finally {
    restoreBroken();
  }

  const spent = await storage.get(`provider:fal:daily:${new Date().toISOString().slice(0, 10)}`);
  assert.equal(spent, 0.010368);
});

test('a watermark failure still returns success, keeps the original and defers the public image', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  const kv = aiKv();
  const env = aiEnv(kv, coordinator);

  const restore = mockFal();
  let payload;
  try {
    const response = await postGeneration(env);
    assert.equal(response.status, 200);
    payload = await response.json();
  } finally {
    restore();
  }

  const { imageUrl, watermarkedImageUrl } = payload.imageUrls;
  const original = await worker.fetch(new Request(imageUrl), env, { waitUntil() {} });
  assert.equal(original.status, 200);
  const pending = await worker.fetch(new Request(watermarkedImageUrl), env, { waitUntil() {} });
  assert.equal(pending.status, 503);
  assert.equal(pending.headers.get('retry-after'), '30');

  const budget = await coordinator.fetch(quotaRequest({
    op: 'provider_budget_read', provider: 'fal', dayKey: new Date().toISOString().slice(0, 10),
    monthKey: new Date().toISOString().slice(0, 7),
  }));
  assert.ok((await responseJson(budget)).dailySpentUsd > 0);
});

test('AI prefill files the Space and 3D Render styles under their app categories', () => {
  assert.equal(classifyCategory('space art', []), 'Space');
  assert.equal(classifyCategory('3d render', []), '3D Render');
  assert.equal(classifyCategory('nature', []), 'Nature');
  assert.equal(classifyCategory('cyberpunk', []), 'Technology');
  assert.equal(classifyCategory('pixel art', []), 'General');
  assert.equal(classifyCategory('workspace sketch', []), 'General');
  assert.equal(classifyCategory('cyberpunk workspace', []), 'Technology');
  assert.equal(classifyCategory('3d renderer', []), 'General');
});

test('Seedream sizing keeps the requested aspect ratio and meets the fal pixel minimum', () => {
  const minPixels = 2560 * 1440;
  const phone = seedreamImageSize(944, 2048);
  assert.ok(Math.abs(phone.width / phone.height - 944 / 2048) < 0.002, JSON.stringify(phone));
  assert.ok(phone.width * phone.height >= minPixels, JSON.stringify(phone));
  assert.deepEqual(seedreamImageSize(1080, 1920), { width: 1440, height: 2560 });
  assert.deepEqual(seedreamImageSize(1440, 3200), { width: 1440, height: 3200 });
  assert.deepEqual(seedreamImageSize(1024, 1024), { width: 1920, height: 1920 });

  const inputs = [[944, 2048], [1080, 1920], [1179, 2556], [1080, 2400], [2048, 944], [777, 1333], [512, 4096], [4096, 512]];
  for (const [width, height] of inputs) {
    const size = seedreamImageSize(width, height);
    const label = `${width}x${height} -> ${size.width}x${size.height}`;
    assert.equal(size.width % 8, 0, label);
    assert.equal(size.height % 8, 0, label);
    assert.ok(size.width <= 4096 && size.height <= 4096, label);
    assert.ok(size.width * size.height >= minPixels, label);
  }
});

test('a Seedream generation sends and reports a size with the requested aspect ratio', async () => {
  const kv = aiKv(5);
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    providers: { fal: { modelByQuality: { quality: 'fal-ai/bytedance/seedream/v4.5/text-to-image' } } },
  }));
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const stats = {};
  const restore = mockFal({ stats });
  let body;
  try {
    const response = await postGeneration(env, { qualityTier: 'quality', targetSize: '944x2048' });
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }
  assert.equal(stats.falRequest.url, 'https://fal.run/fal-ai/bytedance/seedream/v4.5/text-to-image');
  assert.deepEqual(stats.falRequest.body.image_size, seedreamImageSize(944, 2048));
  assert.deepEqual({ width: body.width, height: body.height }, stats.falRequest.body.image_size);
});

async function generateWith(extra, falPayload = {}, modelByQuality = null) {
  const kv = aiKv(5);
  if (modelByQuality != null) {
    await kv.put('ai:routing:active', JSON.stringify({ hardUserDailyCap: 5, providers: { fal: { modelByQuality } } }));
  }
  const storage = new MemoryStorage();
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
  const stats = {};
  const restore = mockFal({ stats, falPayload });
  try {
    const response = await postGeneration(env, extra);
    assert.equal(response.status, 200);
    return { stats, body: await response.json(), kv, storage };
  } finally {
    restore();
  }
}

test('the quality tier sends GPT Image 2.5 its own body and size, with no seed', async () => {
  const { stats } = await generateWith({ qualityTier: 'quality', targetSize: '944x2048', seed: 7 });
  assert.equal(stats.falRequest.url, 'https://fal.run/openai/gpt-image-2.5/sunburst/text-to-image');
  assert.equal(stats.falRequest.body.quality, 'high');
  assert.deepEqual(stats.falRequest.body.image_size, gptImageSize(944, 2048));
  assert.equal('seed' in stats.falRequest.body, false);
});

test('the balanced default sends Seedream 5 Lite and commits its cost and result', async () => {
  const { stats, body, kv, storage } = await generateWith(
    { qualityTier: 'balanced', targetSize: '944x2048', seed: 7 },
    { images: [{ url: 'https://fal.media/image.png', width: 1880, height: 4080 }] },
  );
  assert.equal(stats.falRequest.url, 'https://fal.run/fal-ai/bytedance/seedream/v5/lite/text-to-image');
  assert.deepEqual(stats.falRequest.body.image_size, { width: 1304, height: 2832 });
  assert.equal('seed' in stats.falRequest.body, false);
  assert.deepEqual({ width: body.width, height: body.height }, { width: 1880, height: 4080 });
  assert.equal(body.qualityTier, 'balanced');
  assert.equal(body.seed, null);
  const record = JSON.parse(await kv.get(`ai:gen:${body.generationId}`));
  assert.equal(record.seed, null);
  assert.equal(record.model, 'fal-ai/bytedance/seedream/v5/lite/text-to-image');
  assert.equal(record.estimatedCostUsd, 0.04);
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.04);
  assert.equal(await storage.get(`provider:fal:monthly:${today().slice(0, 7)}`), 0.04);
});

test('the balanced default rejects its full reservation when only a smaller budget remains', async () => {
  const kv = aiKv(5);
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    providers: { fal: { dailyBudgetUsd: 0.035 } },
  }));
  const storage = new MemoryStorage();
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
  const stats = {};
  const restore = mockFal({ stats });
  try {
    const response = await postGeneration(env, { qualityTier: 'balanced', targetSize: '944x2048' });
    assert.equal(response.status, 429);
    assert.equal((await response.json()).error, 'budget_exhausted');
  } finally {
    restore();
  }
  assert.equal(stats.fal ?? 0, 0);
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), undefined);
  assert.equal(await storage.get(`provider:fal:monthly:${today().slice(0, 7)}`), undefined);
});

test('a balanced variation inherits Seedream default sizing, model and cost', async () => {
  const kv = aiKv(5);
  await kv.put('ai:gen:gen-balanced-parent', JSON.stringify({
    generationId: 'gen-balanced-parent', userId: 'alice', prompt: 'A quiet mountain lake',
    stylePreset: '3d render', qualityTier: 'balanced', width: 1880, height: 4080,
  }));
  const storage = new MemoryStorage();
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
  const token = await makeToken({ sub: 'alice' });
  const stats = {};
  const restore = mockFal({ stats });
  const falFetch = globalThis.fetch;
  globalThis.fetch = async (input, init) => {
    if (String(input).startsWith('https://fal.run/')) {
      assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.04);
      assert.equal(await storage.get(`provider:fal:monthly:${today().slice(0, 7)}`), 0.04);
    }
    return falFetch(input, init);
  };
  let body;
  try {
    const response = await worker.fetch(new Request(
      'https://prismwalls.com/api/ai/generations/gen-balanced-parent/variations', {
        method: 'POST',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify({ variationPrompt: 'warmer light', seed: 7 }),
      }), env, { waitUntil() {} });
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }
  assert.equal(body.qualityTier, 'balanced');
  assert.equal(body.seed, null);
  assert.equal(stats.falRequest.url, 'https://fal.run/fal-ai/bytedance/seedream/v5/lite/text-to-image');
  assert.equal(
    stats.falRequest.body.prompt,
    'A quiet mountain lake. Variation request (0.45): warmer light, stylized 3D render, smooth matte clay-like '
      + 'materials, soft global illumination, rendered CGI look',
  );
  assert.deepEqual(stats.falRequest.body.image_size, { width: 1880, height: 4080 });
  assert.equal('seed' in stats.falRequest.body, false);
  const record = JSON.parse(await kv.get(`ai:gen:${body.generationId}`));
  assert.equal(record.parentGenerationId, 'gen-balanced-parent');
  assert.equal(record.seed, null);
  assert.equal(record.estimatedCostUsd, 0.04);
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.04);
  assert.equal(await storage.get(`provider:fal:monthly:${today().slice(0, 7)}`), 0.04);
});

test('a style without a description adds its name, and 3D render adds what it looks like', async () => {
  const anime = await generateWith({ stylePreset: 'anime', targetSize: '944x2048' });
  assert.equal(anime.stats.falRequest.body.prompt, 'A quiet mountain lake, anime style');
  const render = await generateWith({ stylePreset: '  3D Render  ', targetSize: '944x2048' });
  assert.equal(
    render.stats.falRequest.body.prompt,
    'A quiet mountain lake, stylized 3D render, smooth matte clay-like materials, soft global illumination, '
      + 'rendered CGI look',
  );
  const unknown = await generateWith({ stylePreset: 'constructor', targetSize: '944x2048' });
  assert.equal(unknown.stats.falRequest.body.prompt, 'A quiet mountain lake, constructor style');
  for (const stylePreset of ['__proto__', 'toString']) {
    const builtInLikeName = await generateWith({ stylePreset, targetSize: '944x2048' });
    assert.equal(builtInLikeName.stats.falRequest.body.prompt, `A quiet mountain lake, ${stylePreset} style`);
  }
  const bounded = await generateWith({ prompt: 'p'.repeat(200), stylePreset: 's'.repeat(50) });
  assert.equal(bounded.stats.falRequest.body.prompt.length, 208);
  assert.equal(bounded.stats.falRequest.body.prompt, `${'p'.repeat(160)}, ${'s'.repeat(40)} style`);
  const boundedRender = await generateWith({ prompt: 'p'.repeat(200), stylePreset: '3d render' });
  assert.equal(boundedRender.stats.falRequest.body.prompt.length, 259);
  assert.equal(
    boundedRender.stats.falRequest.body.prompt,
    `${'p'.repeat(160)}, stylized 3D render, smooth matte clay-like materials, soft global illumination, rendered CGI look`,
  );
});

test('the fast tier sends Z-Image the requested size and seed', async () => {
  const { stats, body } = await generateWith({ qualityTier: 'fast', targetSize: '944x2048', seed: 7 });
  assert.equal(stats.falRequest.url, 'https://fal.run/fal-ai/z-image/turbo');
  assert.deepEqual(stats.falRequest.body.image_size, { width: 944, height: 2048 });
  assert.equal(stats.falRequest.body.seed, 7);
  assert.deepEqual({ width: body.width, height: body.height }, { width: 944, height: 2048 });
});

test('seedless consumer models return and store a null seed', async () => {
  for (const [qualityTier, model] of [
    ['balanced', 'fal-ai/bytedance/seedream/v5/lite/text-to-image'],
    ['quality', 'openai/gpt-image-2.5/sunburst/text-to-image'],
  ]) {
    const { stats, body, kv } = await generateWith({ qualityTier, targetSize: '944x2048', seed: 7 });
    assert.equal(stats.falRequest.url, `https://fal.run/${model}`);
    assert.equal('seed' in stats.falRequest.body, false);
    assert.equal(body.seed, null);
    assert.equal(JSON.parse(await kv.get(`ai:gen:${body.generationId}`)).seed, null);
  }

  const { stats, body, kv } = await generateWith({
    qualityTier: 'quality', targetSize: '944x2048', seed: 7,
  }, {}, { quality: 'fal-ai/bytedance/seedream/v5/lite/text-to-image' });
  assert.equal(stats.falRequest.url, 'https://fal.run/fal-ai/bytedance/seedream/v5/lite/text-to-image');
  assert.equal(body.seed, null);
  assert.equal(JSON.parse(await kv.get(`ai:gen:${body.generationId}`)).seed, null);
});

test('Z-Image uses fal returned seed when valid and falls back to the requested seed', async () => {
  for (const [payloadSeed, expectedSeed] of [[123, 123], ['123', 7], [-1, 7], [undefined, 7]]) {
    const { body, kv } = await generateWith({ qualityTier: 'fast', targetSize: '944x2048', seed: 7 },
      payloadSeed === undefined ? {} : { seed: payloadSeed });
    assert.equal(body.seed, expectedSeed, `${payloadSeed} -> ${expectedSeed}`);
    assert.equal(JSON.parse(await kv.get(`ai:gen:${body.generationId}`)).seed, expectedSeed);
  }
});

test('a size-aware Z-Image estimate can be denied before provider dispatch', async () => {
  const kv = aiKv(5);
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    providers: { fal: { dailyBudgetUsd: 0.02 } },
  }));
  const storage = new MemoryStorage();
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
  const stats = {};
  const restore = mockFal({ stats });
  try {
    const response = await postGeneration(env, { qualityTier: 'fast', targetSize: '2048x2048' });
    assert.equal(response.status, 429);
    assert.equal((await response.json()).error, 'budget_exhausted');
  } finally {
    restore();
  }
  assert.equal(stats.fal ?? 0, 0);
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), undefined);
});

test('a 45s provider response leaves only 5s for image body under the 50s request deadline', async () => {
  const clock = fakeClock();

  const kv = aiKv(5);
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    fallbackOrder: ['fal', 'gemini'],
    providers: {
      fal: { timeoutMs: 60000, modelByQuality: { quality: 'openai/gpt-image-2.5/sunburst/text-to-image' } },
      gemini: { enabled: true, weight: 0 },
    },
  }));
  const storage = new MemoryStorage();
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage }), { GEMINI_API_KEY: 'test-gemini-key' });
  const originalFetch = globalThis.fetch;
  const calls = [];
  globalThis.fetch = async (input, init) => {
    const url = String(input);
    calls.push(url);
    if (url.startsWith('https://fal.run/')) {
      clock.advance(45000);
      assert.equal(init.signal.aborted, false, 'provider POST should finish before the deadline');
      return Response.json({ images: [{ url: 'https://fal.media/image.png' }] });
    }
    if (url === 'https://fal.media/image.png') {
      const image = new Response(new Uint8Array(4096), { headers: { 'content-type': 'image/png' } });
      image.arrayBuffer = async () => {
        clock.advance(5000);
        if (!init.signal.aborted) return new Uint8Array(4096).buffer;
        throw new Error('timeout');
      };
      return image;
    }
    throw new Error(`unexpected fetch ${url}`);
  };
  try {
    const response = await postGeneration(env, { qualityTier: 'quality', targetSize: '1440x3200' });
    assert.equal(response.status, 502);
    assert.equal((await response.json()).error, 'provider_timeout');
  } finally {
    globalThis.fetch = originalFetch;
    clock.restore();
  }
  assert.deepEqual(calls.map((url) => url.startsWith('https://fal.run/') ? 'fal' : 'image'), ['fal', 'image']);
  assert.ok(clock.firedAt.includes(clock.now()), 'shared request deadline fired at 50s');
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.07);
});

test('Seedream minimum timeout is 45s and remains bounded by the 50s consumer deadline', async () => {
  for (const [label, elapsedMs, timeoutMs, expectedStatus, expectedError] of [
    ['default timeout', 35000, undefined, 200, undefined],
    ['Seedream minimum', 45000, undefined, 502, 'provider_timeout'],
    ['consumer deadline', 50000, 60000, 502, 'provider_timeout'],
  ]) {
    const clock = fakeClock();
    const startedAt = clock.now();
    const storage = new MemoryStorage();
    const kv = aiKv(5);
    if (timeoutMs != null) {
      await kv.put('ai:routing:active', JSON.stringify({
        hardUserDailyCap: 5,
        providers: { fal: { timeoutMs } },
      }));
    }
    const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
    const originalFetch = globalThis.fetch;
    let falCalls = 0;
    globalThis.fetch = async (input, init) => {
      if (String(input).startsWith('https://fal.run/')) {
        falCalls += 1;
        clock.advance(elapsedMs);
        if (init.signal.aborted) throw new Error('timeout');
        return Response.json({ images: [{ url: 'https://fal.media/image.png' }] });
      }
      if (String(input) === 'https://fal.media/image.png') {
        return new Response(new Uint8Array(4096), { headers: { 'content-type': 'image/png' } });
      }
      throw new Error(`unexpected fetch ${String(input)}`);
    };
    try {
      const response = await postGeneration(env, { qualityTier: 'balanced', targetSize: '944x2048' });
      assert.equal(response.status, expectedStatus, label);
      if (expectedError == null) {
        assert.equal((await response.json()).qualityTier, 'balanced', label);
      } else {
        assert.equal((await response.json()).error, expectedError, label);
      }
    } finally {
      globalThis.fetch = originalFetch;
      clock.restore();
    }
    assert.equal(falCalls, 1, label);
    assert.equal(clock.now() - startedAt, elapsedMs, `${label}: elapsed`);
    if (expectedError == null) {
      assert.ok(clock.firedAt.length === 0, `${label}: default 25s timeout must not fire`);
      assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.04, label);
    } else {
      assert.ok(clock.firedAt.includes(clock.now()), `${label}: deadline must fire at ${elapsedMs}ms`);
      assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0, label);
      assert.equal(await storage.get(`provider:fal:monthly:${today().slice(0, 7)}`), 0, label);
    }
  }
});

test('Fal JSON body parsing also uses the remaining provider deadline', async () => {
  const clock = fakeClock();
  const storage = new MemoryStorage();
  const env = aiEnv(aiKv(5), new AiQuotaCoordinator({ storage }));
  const originalFetch = globalThis.fetch;
  let calls = 0;
  globalThis.fetch = async (_input, init) => {
    calls += 1;
    clock.advance(45000);
    assert.equal(init.signal.aborted, false);
    return {
      ok: true,
      json: async () => {
        clock.advance(5000);
        if (!init.signal.aborted) return { images: [{ url: 'https://fal.media/image.png' }] };
        throw new Error('timeout');
      },
    };
  };
  try {
    const response = await postGeneration(env, { qualityTier: 'quality', targetSize: '1440x3200' });
    assert.equal(response.status, 502);
    assert.equal((await response.json()).error, 'provider_timeout');
  } finally {
    globalThis.fetch = originalFetch;
    clock.restore();
  }
  assert.equal(calls, 1);
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.07);
});

test('paid and unpaid generations defer watermarking when rendering crosses the 55s request deadline', async () => {
  for (const paid of [false, true]) {
    const clock = fakeClock();
    const kv = aiKv(5);
    const storage = new MemoryStorage();
    const coordinator = new AiQuotaCoordinator({ storage });
    const env = paid ? chargedEnv(kv, coordinator) : aiEnv(kv, coordinator);
    Object.assign(env, {
      BROWSER_RENDERING_ACCOUNT_ID: 'test-account',
      BROWSER_RENDERING_API_TOKEN: 'test-token',
    });
    const originalFetch = globalThis.fetch;
    const calls = [];
    globalThis.fetch = async (input, init) => {
      const url = String(input);
      calls.push(url);
      if (url.startsWith('https://firestore.googleapis.com/')) return chargeDoc({ delta: -100 });
      if (url.startsWith('https://fal.run/')) {
        clock.advance(40000);
        return Response.json({ images: [{ url: 'https://fal.media/image.png' }] });
      }
      if (url === 'https://fal.media/image.png') {
        return new Response(new Uint8Array(4096), { headers: { 'content-type': 'image/png' } });
      }
      if (url.includes('/browser-rendering/screenshot')) {
        clock.advance(15000);
        assert.equal(init.signal.aborted, true, 'watermark renderer should stop at request start + 55s');
        throw new Error('timeout');
      }
      throw new Error(`unexpected fetch ${url}`);
    };
    try {
      const response = await postGeneration(env, {
        qualityTier: 'quality', targetSize: '1440x3200', ...(paid ? { chargeTxId: TX_ID } : {}),
      });
      assert.equal(response.status, 200, `paid=${paid}`);
      const body = await response.json();
      assert.ok(await kv.get(`ai:wmpending:${body.generationId}`), `paid=${paid}`);
      assert.ok(await kv.get(`ai:gen:${body.generationId}`), `paid=${paid}`);
      assert.ok(await kv.get(`ai:asset:ai/original/${body.generationId}.png`), `paid=${paid}`);
      assert.equal(await kv.get(`ai:asset:ai/public/${body.generationId}.png`), null, `paid=${paid}`);
    } finally {
      globalThis.fetch = originalFetch;
      clock.restore();
    }
    assert.equal(calls.filter((url) => url.startsWith('https://fal.run/')).length, 1, `paid=${paid}`);
    assert.equal(calls.filter((url) => url.includes('/browser-rendering/screenshot')).length, 1, `paid=${paid}`);
    assert.ok(clock.firedAt.includes(clock.now()), `paid=${paid}: watermark deadline is 55s`);
    assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.07, `paid=${paid}`);
  }
});

test('GPT sizing keeps extreme consumer requests inside fal schema limits', () => {
  for (const [width, height] of [[256, 2032], [512, 1552], [768, 2048], [1552, 512], [2032, 256],
    [2048, 768], [3000, 4096], [3840, 4096], [4096, 256], [4096, 4096]]) {
    const size = gptImageSize(width, height);
    const pixels = size.width * size.height;
    assert.equal(size.width % 16, 0, `${width}x${height}: width alignment`);
    assert.equal(size.height % 16, 0, `${width}x${height}: height alignment`);
    assert.ok(size.width >= 1 && size.height >= 1, `${width}x${height}: positive edges`);
    assert.ok(Math.max(size.width, size.height) <= 3840, `${width}x${height}: max edge`);
    assert.ok(Math.max(size.width, size.height) / Math.min(size.width, size.height) <= 3, `${width}x${height}: max aspect`);
    assert.ok(pixels >= 655360 && pixels <= 8294400, `${width}x${height}: fal pixel range (${pixels})`);
  }
});

test('known model cost follows the selected model and image size, not its tier or tier price', async () => {
  const kv = aiKv(5);
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    providers: {
      fal: {
        modelByQuality: { balanced: 'fal-ai/z-image/turbo' },
        estimatedCostByQualityUsd: { balanced: 0.01 },
      },
    },
  }));
  const storage = new MemoryStorage();
  const coordinator = new AiQuotaCoordinator({ storage });
  const env = aiEnv(kv, coordinator);
  const stats = {};
  const restore = mockFal({ stats });
  let body;
  try {
    const response = await postGeneration(env, { qualityTier: 'balanced', targetSize: '2048x2048' });
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }
  assert.equal(stats.falRequest.url, 'https://fal.run/fal-ai/z-image/turbo');
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.020972);
  const record = JSON.parse(await kv.get(`ai:gen:${body.generationId}`));
  assert.equal(record.estimatedCostUsd, 0.020972);
  assert.equal(body.qualityTier, 'balanced');
});

test('unknown configured fal models retain their configured tier estimate', async () => {
  const kv = aiKv(5);
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    providers: {
      fal: {
        modelByQuality: { fast: 'fal-ai/custom-image-v9' },
        estimatedCostByQualityUsd: { fast: 0.123456 },
      },
    },
  }));
  const storage = new MemoryStorage();
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
  const stats = {};
  const restore = mockFal({ stats });
  let body;
  try {
    const response = await postGeneration(env, { targetSize: '2048x2048', seed: 7 });
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }
  assert.equal(stats.falRequest.url, 'https://fal.run/fal-ai/custom-image-v9');
  assert.deepEqual(Object.keys(stats.falRequest.body).sort(), ['image_size', 'prompt', 'seed']);
  assert.deepEqual(stats.falRequest.body.image_size, { width: 2048, height: 2048 });
  assert.equal(stats.falRequest.body.seed, 7);
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.123456);
  assert.equal(JSON.parse(await kv.get(`ai:gen:${body.generationId}`)).estimatedCostUsd, 0.123456);
});

test('the 95 percent budget guardrail chooses the cheaper default model by requested size', async () => {
  for (const [targetSize, effectiveTier, model, cost] of [
    ['944x2048', 'fast', 'fal-ai/z-image/turbo', 0.009667],
    ['2048x2048', 'fast', 'fal-ai/z-image/turbo', 0.020972],
    ['4096x4096', 'balanced', 'fal-ai/bytedance/seedream/v5/lite/text-to-image', 0.04],
  ]) {
    const kv = aiKv(5);
    const storage = new MemoryStorage();
    await storage.put(`provider:fal:daily:${today()}`, 28.5);
    const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
    const stats = {};
    const restore = mockFal({ stats });
    const falFetch = globalThis.fetch;
    globalThis.fetch = async (input, init) => {
      if (String(input).startsWith('https://fal.run/')) {
        assert.equal(await storage.get(`provider:fal:daily:${today()}`), 28.5 + cost,
          `${targetSize}: reserved daily budget`);
        assert.equal(await storage.get(`provider:fal:monthly:${today().slice(0, 7)}`), cost,
          `${targetSize}: reserved monthly budget`);
      }
      return falFetch(input, init);
    };
    let body;
    try {
      let response;
      if (targetSize === '4096x4096') {
        await kv.put('ai:gen:gen-balanced-parent', JSON.stringify({
          generationId: 'gen-balanced-parent', userId: 'alice', prompt: 'A quiet mountain lake',
          stylePreset: 'minimal', qualityTier: 'balanced', width: 4096, height: 4096,
        }));
        const token = await makeToken({ sub: 'alice' });
        response = await worker.fetch(new Request(
          'https://prismwalls.com/api/ai/generations/gen-balanced-parent/variations', {
            method: 'POST',
            headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
            body: JSON.stringify({ variationPrompt: 'warmer light' }),
          }), env, { waitUntil() {} });
      } else {
        response = await postGeneration(env, { qualityTier: 'balanced', targetSize });
      }
      assert.equal(response.status, 200, targetSize);
      body = await response.json();
    } finally {
      restore();
    }
    assert.equal(body.qualityTier, effectiveTier, `${targetSize}: effective tier`);
    assert.equal(stats.falRequest.url, `https://fal.run/${model}`, `${targetSize}: model`);
    const record = JSON.parse(await kv.get(`ai:gen:${body.generationId}`));
    assert.equal(record.qualityTier, effectiveTier, `${targetSize}: stored tier`);
    assert.equal(record.estimatedCostUsd, cost, `${targetSize}: estimated cost`);
    assert.equal(await storage.get(`provider:fal:daily:${today()}`), 28.5 + cost, `${targetSize}: daily budget`);
    assert.equal(await storage.get(`provider:fal:monthly:${today().slice(0, 7)}`), cost,
      `${targetSize}: monthly budget`);
  }
});

test('the 95 percent budget guardrail keeps a configured balanced model when it is cheaper', async () => {
  const kv = aiKv(5);
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    providers: {
      fal: {
        modelByQuality: { balanced: 'fal-ai/custom-cheap' },
        estimatedCostByQualityUsd: { balanced: 0.01 },
      },
    },
  }));
  const storage = new MemoryStorage();
  await storage.put(`provider:fal:daily:${today()}`, 28.5);
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
  const stats = {};
  const restore = mockFal({ stats });
  const falFetch = globalThis.fetch;
  globalThis.fetch = async (input, init) => {
    if (String(input).startsWith('https://fal.run/')) {
      assert.equal(await storage.get(`provider:fal:daily:${today()}`), 28.51);
    }
    return falFetch(input, init);
  };
  let body;
  try {
    const response = await postGeneration(env, { qualityTier: 'balanced', targetSize: '2048x2048' });
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }
  assert.equal(body.qualityTier, 'balanced');
  assert.equal(stats.falRequest.url, 'https://fal.run/fal-ai/custom-cheap');
  const record = JSON.parse(await kv.get(`ai:gen:${body.generationId}`));
  assert.equal(record.estimatedCostUsd, 0.01);
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), 28.51);
  assert.equal(await storage.get(`provider:fal:monthly:${today().slice(0, 7)}`), 0.01);
});

test('the full consumer handler sends GPT a schema-valid body for a 256x768 request', async () => {
  const { stats, body } = await generateWith({ qualityTier: 'quality', targetSize: '256x768' });
  const size = stats.falRequest.body.image_size;
  const pixels = size.width * size.height;
  assert.equal(size.width % 16, 0);
  assert.equal(size.height % 16, 0);
  assert.ok(Math.max(size.width, size.height) <= 3840);
  assert.ok(Math.max(size.width, size.height) / Math.min(size.width, size.height) <= 3);
  assert.ok(pixels >= 655360 && pixels <= 8294400, `${size.width}x${size.height}: ${pixels}`);
  assert.equal(body.width, size.width);
  assert.equal(body.height, size.height);
});

test('a variation uses its stored reported dimensions to size the known model estimate', async () => {
  const kv = aiKv(5);
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    providers: { fal: { modelByQuality: { balanced: 'fal-ai/z-image/turbo' } } },
  }));
  await kv.put('ai:gen:gen-balanced-parent', JSON.stringify({
    generationId: 'gen-balanced-parent', userId: 'alice', prompt: 'A quiet mountain lake',
    stylePreset: 'minimal', qualityTier: 'balanced', width: 1072, height: 2336,
  }));
  const storage = new MemoryStorage();
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
  const token = await makeToken({ sub: 'alice' });
  const stats = {};
  const restore = mockFal({ stats });
  let body;
  try {
    const response = await worker.fetch(new Request(
      'https://prismwalls.com/api/ai/generations/gen-balanced-parent/variations', {
        method: 'POST',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify({ variationPrompt: 'warmer light' }),
      }), env, { waitUntil() {} });
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }
  assert.equal(body.qualityTier, 'balanced');
  assert.deepEqual(stats.falRequest.body.image_size, { width: 1072, height: 2336 });
  assert.equal(body.estimatedCostUsd, 0.012521);
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.012521);
});

test('reported invalid fal dimensions never reach the consumer record', async () => {
  const kv = aiKv(5);
  const storage = new MemoryStorage();
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
  const restore = mockFal({ falPayload: { images: [{ url: 'https://fal.media/image.png', width: 0, height: -1 }] } });
  let body;
  try {
    const response = await postGeneration(env, { targetSize: '944x2048' });
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }
  const expected = { width: 944, height: 2048 };
  assert.deepEqual({ width: body.width, height: body.height }, expected);
  const record = JSON.parse(await kv.get(`ai:gen:${body.generationId}`));
  assert.deepEqual({ width: record.width, height: record.height }, expected);
});

test('an unknown Seedream-like model keeps legacy sizing, generic body and configured cost', async () => {
  const kv = aiKv(5);
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    providers: {
      fal: {
        modelByQuality: { fast: 'fal-ai/custom-seedream-compatible' },
        estimatedCostByQualityUsd: { fast: 0.123456 },
      },
    },
  }));
  const storage = new MemoryStorage();
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage }));
  const stats = {};
  const restore = mockFal({ stats });
  let body;
  try {
    const response = await postGeneration(env, { targetSize: '944x2048', seed: 7 });
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }
  assert.equal(stats.falRequest.url, 'https://fal.run/fal-ai/custom-seedream-compatible');
  assert.deepEqual(Object.keys(stats.falRequest.body).sort(), ['image_size', 'prompt', 'seed']);
  assert.deepEqual(stats.falRequest.body.image_size, seedreamImageSize(944, 2048));
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), 0.123456);
  assert.equal(JSON.parse(await kv.get(`ai:gen:${body.generationId}`)).estimatedCostUsd, 0.123456);
});

function chargeDoc(overrides = {}) {
  const f = {
    userId: 'alice',
    action: 'aiGeneration',
    type: 'debit',
    status: 'completed',
    delta: -10,
    createdAt: new Date().toISOString(),
    ...overrides,
  };
  return Response.json({
    name: 'projects/p/databases/(default)/documents/coinTransactions/x',
    fields: {
      userId: { stringValue: f.userId },
      action: { stringValue: f.action },
      type: { stringValue: f.type },
      status: { stringValue: f.status },
      delta: { integerValue: String(f.delta) },
      createdAt: { timestampValue: f.createdAt },
      ...(f.qualityTier == null ? {} : { qualityTier: { stringValue: f.qualityTier } }),
      ...(f.basePrice == null ? {} : { basePrice: { integerValue: String(f.basePrice) } }),
    },
  });
}

const TX_ID = 'spend_alice_req12345';
const chargedEnv = (kv, coordinator) => aiEnv(kv, coordinator, { AI_REQUIRE_CHARGE: 'true' });

async function cancelCharge(env, txId = TX_ID, token = undefined) {
  return worker.fetch(new Request(`https://prismwalls.com/api/ai/charges/${txId}/cancel`, {
    method: 'POST', headers: { authorization: `Bearer ${token ?? await makeToken({ sub: 'alice' })}` },
  }), env, { waitUntil() {} });
}

test('invalid optional generation and variation inputs are rejected before charge or quota work', async () => {
  const kv = aiKv(5);
  await kv.put('ai:gen:parent', JSON.stringify({ userId: 'alice', prompt: 'A lake', qualityTier: 'fast' }));
  const env = chargedEnv(kv, { fetch: async () => { throw new Error('must not claim'); } });
  const token = await makeToken({ sub: 'alice' });
  for (const invalid of [42, {}, [], null]) {
    for (const field of ['stylePreset', 'targetSize', 'seed']) {
      const value = field === 'seed' && invalid === 42 ? '42' : invalid;
      assert.equal((await postGeneration(env, { chargeTxId: TX_ID, [field]: value }, token)).status, 400);
    }
    for (const field of ['variationPrompt', 'strength']) {
      const value = field === 'strength' && invalid === 42 ? '0.5' : invalid;
      const response = await worker.fetch(new Request('https://prismwalls.com/api/ai/generations/parent/variations', {
        method: 'POST', headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify({ chargeTxId: TX_ID, [field]: value }),
      }), env, { waitUntil() {} });
      assert.equal(response.status, 400);
    }
  }
});

test('a foreign caller cannot replay or poison a victim charge before the owner claims it', async () => {
  const stats = {};
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const alice = await makeToken({ sub: 'alice' });
  const bob = await makeToken({ sub: 'bob' });
  const restore = mockFal({ stats, firestore: () => chargeDoc() });
  try {
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID }, bob)).status, 402);
    assert.equal((await getChargeEvidence(env, TX_ID)).body.status, 'not_started');
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID }, alice)).status, 200);
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID }, bob)).status, 402);
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID }, alice)).status, 200);
    assert.equal(stats.fal, 1);
  } finally { restore(); }
});

test('an attacker paused in receipt verification never holds the victim charge', async () => {
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const bob = await makeToken({ sub: 'bob' });
  let resume;
  let entered;
  const started = new Promise((resolve) => { entered = resolve; });
  const paused = new Promise((resolve) => { resume = resolve; });
  const restore = mockFal({ firestore: async (_url, init) => {
    if (new Headers(init.headers).get('authorization') === `Bearer ${bob}`) { entered(); await paused; }
    return chargeDoc();
  } });
  try {
    const attack = postGeneration(env, { chargeTxId: TX_ID }, bob);
    await started;
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID })).status, 200);
    resume();
    assert.equal((await attack).status, 402);
  } finally { resume(); restore(); }
});

test('cancellation before claim is durable and idempotent; a foreign caller cannot cancel', async () => {
  const stats = {};
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const restore = mockFal({ stats, firestore: () => chargeDoc() });
  try {
    assert.equal((await worker.fetch(new Request(`https://prismwalls.com/api/ai/charges/${TX_ID}/cancel`, {
      method: 'POST',
    }), env, { waitUntil() {} })).status, 401);
    assert.equal((await cancelCharge(env, TX_ID, await makeToken({ sub: 'bob' }))).status, 402);
    for (let i = 0; i < 2; i++) {
      assert.deepEqual(await (await cancelCharge(env)).json(), { status: 'cancelled' });
    }
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID })).status, 402);
    assert.equal(stats.fal ?? 0, 0);
  } finally { restore(); }
});

test('a paused generation denies cancellation and final success denies later refunds', async () => {
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const token = await makeToken({ sub: 'alice' });
  const restore = mockFal({ firestore: () => chargeDoc() });
  const delegate = globalThis.fetch;
  let resume;
  let entered;
  const started = new Promise((resolve) => { entered = resolve; });
  const paused = new Promise((resolve) => { resume = resolve; });
  globalThis.fetch = async (url, init) => {
    if (String(url).startsWith('https://fal.run/')) { entered(); await paused; }
    return delegate(url, init);
  };
  try {
    const generation = postGeneration(env, { chargeTxId: TX_ID }, token);
    await started;
    assert.deepEqual(await (await cancelCharge(env, TX_ID, token)).json(), { status: 'in_progress' });
    resume();
    assert.equal((await generation).status, 200);
    assert.deepEqual(await (await cancelCharge(env, TX_ID, token)).json(), { status: 'succeeded' });
  } finally { resume(); restore(); }
});

test('failed final coordinator writes never return a usable generated response', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  let stagedResponse;
  const env = chargedEnv(aiKv(5), { fetch: async (request) => {
    const body = await request.clone().json();
    if (body.op === 'charge_finish') {
      stagedResponse = JSON.parse(body.response);
      return new Response('down', { status: 503 });
    }
    return coordinator.fetch(request);
  } });
  env.AI_IMAGES = new MemoryR2();
  const restore = mockFal({ firestore: () => chargeDoc() });
  try {
    const response = await postGeneration(env, { chargeTxId: TX_ID });
    assert.equal(response.status, 502);
    assert.equal((await response.json()).imageUrl, undefined);
    await assertUnpublished(env, stagedResponse);
    assert.equal(env.AI_IMAGES.objects.size, 0);
  } finally { restore(); }
});

async function assertUnpublished(env, result) {
  assert.ok(result?.generationId, 'provider generated a result');
  assert.equal(await env.AI_STATE_KV.get(`ai:gen:${result.generationId}`), null, 'no published history record');
  const token = await makeToken({ sub: 'alice' });
  const history = await worker.fetch(new Request('https://prismwalls.com/api/ai/metadata/prefill', {
    method: 'POST', headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({ generationId: result.generationId }),
  }), env, { waitUntil() {} });
  assert.equal(history.status, 404, 'history/metadata cannot discover an uncommitted image');
  for (const url of Object.values(result.imageUrls)) {
    const headers = String(url).includes('/ai/original/') ? { authorization: `Bearer ${token}` } : {};
    assert.equal((await worker.fetch(new Request(url, { headers }), env, { waitUntil() {} })).status, 404);
  }
}

test('cancellation of a stale provider fences final response, history and usable assets', async () => {
  const storage = new MemoryStorage();
  const coordinator = new AiQuotaCoordinator({ storage });
  let stagedResponse;
  const env = chargedEnv(aiKv(5), { fetch: async (request) => {
    const body = await request.clone().json();
    if (body.op === 'charge_finish' && body.outcome === 'succeeded') {
      stagedResponse = JSON.parse(body.response);
      const record = await storage.get(`charge:${TX_ID}`);
      await storage.put(`charge:${TX_ID}`, { ...record, at: Date.now() - 6 * 60 * 1000 });
      assert.deepEqual(await (await cancelCharge(env)).json(), { status: 'cancelled' });
    }
    return coordinator.fetch(request);
  } });
  const restore = mockFal({ firestore: () => chargeDoc() });
  try {
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID })).status, 502);
    await assertUnpublished(env, stagedResponse);
  } finally { restore(); }
});

test('a lost success acknowledgement stays unpublished until owner replay confirms the commit', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  let stagedResponse;
  let dropAck = true;
  const env = chargedEnv(aiKv(5), { fetch: async (request) => {
    const body = await request.clone().json();
    const response = await coordinator.fetch(request);
    if (body.op === 'charge_finish' && dropAck) {
      dropAck = false;
      stagedResponse = JSON.parse(body.response);
      return new Response('lost acknowledgement', { status: 503 });
    }
    return response;
  } });
  const stats = {};
  const restore = mockFal({ stats, firestore: () => chargeDoc() });
  try {
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID })).status, 502);
    await assertUnpublished(env, stagedResponse);
    assert.deepEqual(await (await cancelCharge(env)).json(), { status: 'succeeded' });
    const replay = await postGeneration(env, { chargeTxId: TX_ID });
    assert.equal(replay.status, 200);
    assert.deepEqual(await replay.json(), stagedResponse);
    assert.ok(await env.AI_STATE_KV.get(`ai:gen:${stagedResponse.generationId}`));
    assert.equal((await worker.fetch(new Request(stagedResponse.imageUrls.imageUrl), env, { waitUntil() {} })).status, 200);
    assert.equal(stats.fal, 1);
  } finally { restore(); }
});

test('an ambiguous final mutation acknowledgement is not treated as a committed image', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  let stagedResponse;
  const env = chargedEnv(aiKv(5), { fetch: async (request) => {
    const body = await request.clone().json();
    if (body.op === 'charge_finish') {
      stagedResponse = JSON.parse(body.response);
      return Response.json({ ok: true });
    }
    return coordinator.fetch(request);
  } });
  const restore = mockFal({ firestore: () => chargeDoc() });
  try {
    const response = await postGeneration(env, { chargeTxId: TX_ID });
    assert.equal(response.status, 502);
    assert.equal((await response.json()).imageUrl, undefined);
    await assertUnpublished(env, stagedResponse);
  } finally { restore(); }
});

test('claim and cancellation serialize, and cancellation fences a late finish', async () => {
  for (const cancelFirst of [true, false]) {
    const storage = new MemoryStorage();
    const coordinator = new AiQuotaCoordinator({ storage });
    const send = async (body) => (await coordinator.fetch(quotaRequest({
      txId: TX_ID, userId: 'alice', createdAtMs: Date.now(), ...body,
    }))).json();
    const ops = [{ op: 'charge_cancel' }, { op: 'charge_claim' }];
    if (!cancelFirst) ops.reverse();
    const outcomes = await Promise.all(ops.map(send));
    const cancellation = outcomes[cancelFirst ? 0 : 1];
    const claim = outcomes[cancelFirst ? 1 : 0];
    assert.equal(cancellation.status === 'cancelled' && claim.status === 'new', false);
    if (claim.status === 'new') {
      const record = await storage.get(`charge:${TX_ID}`);
      await storage.put(`charge:${TX_ID}`, { ...record, at: Date.now() - 6 * 60 * 1000 });
      assert.equal((await send({ op: 'charge_cancel' })).status, 'cancelled');
    }
    assert.equal((await send({ op: 'charge_finish', outcome: 'succeeded', response: '{"imageUrl":"usable"}' })).ok, false);
    assert.equal((await send({ op: 'charge_claim' })).status, 'cancelled');
  }
});

test('cancellation tombstones expire only after both claim and refund receipt windows close', async () => {
  const storage = new MemoryStorage();
  const coordinator = new AiQuotaCoordinator({ storage });
  const receiptAt = Date.now();
  const send = async (op) => (await coordinator.fetch(quotaRequest({
    op, txId: TX_ID, userId: 'alice', createdAtMs: receiptAt,
  }))).json();
  assert.equal((await send('charge_cancel')).status, 'cancelled');
  const tombstone = await storage.get(`charge:${TX_ID}`);
  assert.equal(tombstone.expiresAt, receiptAt + 86_400_000 + 60_000);
  const realNow = Date.now;
  try {
    Date.now = () => tombstone.expiresAt + 1;
    assert.equal((await send('charge_claim')).status, 'failed');
    assert.equal((await send('charge_cancel')).ok, false);
    assert.equal(await storage.get(`charge:${TX_ID}`), undefined);
  } finally { Date.now = realNow; }
});

test('an owner can replay an expired-for-new-claims receipt but cannot generate a second image after expiry', async () => {
  const receiptAt = Date.now();
  const kv = aiKv(5);
  await kv.put('ai:firebase:jwks:v1', JSON.stringify({
    ...JSON.parse(jwksCache), expiresAtMs: receiptAt + 2 * 86_400_000,
  }));
  const env = chargedEnv(kv, new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const token = await makeToken({ sub: 'alice' });
  const stats = {};
  const restore = mockFal({ stats, firestore: () => chargeDoc({ createdAt: new Date(receiptAt).toISOString() }) });
  const realNow = Date.now;
  try {
    const result = await (await postGeneration(env, { chargeTxId: TX_ID }, token)).json();
    Date.now = () => receiptAt + 16 * 60_000;
    const replay = await postGeneration(env, { chargeTxId: TX_ID }, token);
    assert.equal(replay.status, 200);
    assert.deepEqual(await replay.json(), result);
    Date.now = () => receiptAt + 86_400_000 + 1000;
    const freshToken = await makeToken({ sub: 'alice' });
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID }, freshToken)).status, 402);
    assert.equal(stats.fal, 1);
  } finally { Date.now = realNow; restore(); }
});

test('legacy ownerless records fail closed for replay and cancellation', async () => {
  const storage = new MemoryStorage();
  await storage.put(`charge:${TX_ID}`, {
    state: 'succeeded', at: Date.now(), expiresAt: Date.now() + 86_400_000,
    response: '{"imageUrl":"legacy"}',
  });
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage }));
  const restore = mockFal({ firestore: () => chargeDoc() });
  try {
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID })).status, 502);
    assert.equal((await cancelCharge(env)).status, 502);
  } finally { restore(); }
});

async function getChargeEvidence(env, txId, token = undefined) {
  const headers = {};
  if (token !== null) {
    headers.authorization = `Bearer ${token ?? await makeToken({ sub: 'alice' })}`;
  }
  const response = await worker.fetch(
    new Request(`https://prismwalls.com/api/ai/charges/${txId}`, { headers }),
    env,
    { waitUntil() {} },
  );
  return { status: response.status, cache: response.headers.get('cache-control'), body: await response.json() };
}

test('with the charge flag on, a request without chargeTxId gets 402 and no provider call', async () => {
  const stats = {};
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const restore = mockFal({ stats, firestore: () => chargeDoc() });
  try {
    const response = await postGeneration(env);
    assert.equal(response.status, 402);
    assert.equal((await response.json()).error, 'charge_required');
  } finally {
    restore();
  }
  assert.equal(stats.fal ?? 0, 0);
});

test('with the charge flag on, each user gets one free trial that replays without a second provider call', async () => {
  const stats = {};
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const alice = await makeToken({ sub: 'alice' });
  const restore = mockFal({ stats, firestore: () => { throw new Error('a free trial must not read the coin ledger'); } });
  try {
    const first = await postGeneration(env, { freeTrial: true, stylePreset: '3d render' }, alice);
    assert.equal(first.status, 200);
    assert.equal(
      stats.falRequest.body.prompt,
      'A quiet mountain lake, stylized 3D render, smooth matte clay-like materials, soft global illumination, '
        + 'rendered CGI look',
    );
    const firstBody = await first.json();
    const replay = await postGeneration(env, { freeTrial: true, prompt: 'A second wallpaper' }, alice);
    assert.equal(replay.status, 200);
    assert.deepEqual(await replay.json(), firstBody);
    assert.equal((await postGeneration(env, {}, alice)).status, 402);
    assert.equal((await postGeneration(env, { freeTrial: true }, await makeToken({ sub: 'bob' }))).status, 200);
  } finally {
    restore();
  }
  assert.equal(stats.fal, 2);
  assert.equal(stats.firestore ?? 0, 0);
});

test('a failed free trial can be retried and bad free trial requests are refused before any provider call', async () => {
  const stats = {};
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const token = await makeToken({ sub: 'alice' });
  const restoreFailing = mockFal({ providerStatus: 500 });
  try {
    assert.equal((await postGeneration(env, { freeTrial: true }, token)).status, 502);
  } finally {
    restoreFailing();
  }
  const restore = mockFal({ stats });
  try {
    for (const invalid of [
      { freeTrial: 'true' },
      { freeTrial: 1 },
      { freeTrial: true, qualityTier: 'quality' },
      { freeTrial: true, chargeTxId: TX_ID },
    ]) {
      assert.equal((await postGeneration(env, invalid, token)).status, 400, JSON.stringify(invalid));
    }
    assert.equal((await postGeneration(env, { freeTrial: false }, token)).status, 402);
    assert.equal(stats.fal ?? 0, 0);
    assert.equal((await postGeneration(env, { freeTrial: true }, token)).status, 200);
  } finally {
    restore();
  }
  assert.equal(stats.fal, 1);
});

test('anonymous users and tokens without a sign-in provider get 403 for the free trial and no provider call', async () => {
  const stats = {};
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const restore = mockFal({ stats, firestore: () => chargeDoc() });
  try {
    for (const firebase of [{ sign_in_provider: 'anonymous' }, {}, undefined]) {
      const token = await makeToken({ sub: 'anon', firebase });
      const response = await postGeneration(env, { freeTrial: true }, token);
      assert.equal(response.status, 403, JSON.stringify(firebase));
      assert.equal((await response.json()).error, 'trial_not_allowed');
    }
  } finally {
    restore();
  }
  assert.equal(stats.fal ?? 0, 0);
  assert.equal(stats.firestore ?? 0, 0);
});

test('an account that linked Google gets the free trial even when its token still says anonymous', async () => {
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const restore = mockFal({ firestore: () => chargeDoc() });
  try {
    const linked = { sign_in_provider: 'anonymous', identities: { 'google.com': ['1'] } };
    assert.equal((await postGeneration(env, { freeTrial: true }, await makeToken({ sub: 'linked', firebase: linked }))).status, 200);
    const nameless = { sign_in_provider: 'anonymous', identities: {} };
    assert.equal((await postGeneration(env, { freeTrial: true }, await makeToken({ sub: 'phone', firebase: nameless }))).status, 403);
  } finally {
    restore();
  }
});

test('anonymous users keep paid generations', async () => {
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const token = await makeToken({ sub: 'alice', firebase: { sign_in_provider: 'anonymous' } });
  const restore = mockFal({ firestore: () => chargeDoc() });
  try {
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID }, token)).status, 200);
  } finally {
    restore();
  }
});

test('a free trial that is still running gets 409, and only its owner can finish it', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  const rpc = async (body) => (await coordinator.fetch(new Request('https://quota.internal/rpc', {
    method: 'POST', body: JSON.stringify(body),
  }))).json();
  assert.equal((await rpc({ op: 'trial_claim', userId: 'alice' })).status, 'new');
  assert.equal((await rpc({ op: 'trial_claim', userId: 'alice' })).status, 'in_progress');
  assert.equal((await rpc({ op: 'trial_finish', userId: 'bob', outcome: 'succeeded', response: '{}' })).ok, false);
  assert.equal((await rpc({ op: 'trial_finish', userId: 'alice', outcome: 'succeeded', response: '{"a":1}' })).committed, true);
  assert.deepEqual(await rpc({ op: 'trial_claim', userId: 'alice' }), { ok: true, status: 'done', response: '{"a":1}' });
});

test('with the charge flag off, a request without chargeTxId still works and a bad id shape is rejected', async () => {
  const env = aiEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const restore = mockFal();
  try {
    assert.equal((await postGeneration(env)).status, 200);
    const bad = await postGeneration(env, { chargeTxId: 'a/b' });
    assert.equal(bad.status, 400);
    assert.equal((await postGeneration(env, { chargeTxId: 42 })).status, 400);
  } finally {
    restore();
  }
});

test('a valid charge succeeds once and a replay returns the stored image without a second provider call', async () => {
  const stats = {};
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const token = await makeToken({ sub: 'alice' });
  const bobToken = await makeToken({ sub: 'bob' });
  const seen = [];
  const restore = mockFal({
    stats,
    firestore: (url, init) => {
      seen.push({ url, authorization: new Headers(init.headers).get('authorization') });
      return chargeDoc();
    },
  });
  try {
    const first = await postGeneration(env, { chargeTxId: TX_ID }, token);
    assert.equal(first.status, 200);
    const firstBody = await first.json();
    const replay = await postGeneration(env, { chargeTxId: TX_ID }, token);
    assert.equal(replay.status, 200);
    assert.deepEqual(await replay.json(), firstBody);
    assert.equal((await getChargeEvidence(env, TX_ID, token)).body.status, 'succeeded');
    assert.equal((await getChargeEvidence(env, TX_ID, bobToken)).status, 404);
    assert.equal((await getChargeEvidence(env, TX_ID, null)).status, 401);
  } finally {
    restore();
  }
  assert.equal(stats.fal, 1);
  assert.equal(stats.firestore, 4, 'two generation receipts plus owner and foreign evidence reads');
  for (const request of seen) {
    assert.equal(request.url,
      `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/coinTransactions/${TX_ID}`);
  }
  assert.deepEqual(seen.map((request) => request.authorization), [
    `Bearer ${token}`, `Bearer ${token}`, `Bearer ${token}`, `Bearer ${bobToken}`,
  ]);
});

test('a charge that does not match the caller, tier, ledger state or age is refused and the claim is released', async () => {
  const cases = {
    'foreign user': { userId: 'bob' },
    'wrong tier amount': { delta: -75 },
    'refunded debit': { status: 'refunded' },
    'credit row': { type: 'credit', delta: 10 },
    'other action': { action: 'wallpaperDownload' },
    'old debit': { createdAt: new Date(Date.now() - 20 * 60 * 1000).toISOString() },
  };
  for (const [label, overrides] of Object.entries(cases)) {
    const stats = {};
    const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
    const restore = mockFal({ stats, firestore: () => chargeDoc(overrides) });
    try {
      const response = await postGeneration(env, { chargeTxId: TX_ID });
      assert.equal(response.status, 402, label);
      assert.equal((await response.json()).error, 'charge_invalid', label);
      const evidence = await getChargeEvidence(env, TX_ID);
      if (label === 'wrong tier amount' || label === 'old debit') {
        assert.equal(evidence.status, 200, label);
        assert.equal(evidence.body.status, 'not_started', label);
      } else {
        assert.equal(evidence.status, 404, label);
      }
    } finally {
      restore();
    }
    assert.equal(stats.fal ?? 0, 0, label);
  }

  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const restore = mockFal({ firestore: () => new Response('missing', { status: 404 }) });
  try {
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID })).status, 402);
  } finally {
    restore();
  }
});

test('a Firestore outage gives 502 without a charge_invalid verdict and frees the claim', async () => {
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const restore = mockFal({ firestore: () => new Response('down', { status: 503 }) });
  try {
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID })).status, 502);
    assert.equal((await getChargeEvidence(env, TX_ID)).status, 502);
  } finally {
    restore();
  }
});

test('a charge that is still running gets 409 and a failed provider call marks the charge failed', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  const env = chargedEnv(aiKv(5), coordinator);
  const claim = await coordinator.fetch(quotaRequest({
    op: 'charge_claim', txId: TX_ID, userId: 'alice', createdAtMs: Date.now(),
  }));
  assert.equal((await responseJson(claim)).status, 'new');

  const restore = mockFal({ providerStatus: 500, firestore: () => chargeDoc() });
  try {
    const busy = await postGeneration(env, { chargeTxId: TX_ID });
    assert.equal(busy.status, 409);
    assert.equal((await busy.json()).error, 'charge_in_progress');
    assert.equal((await getChargeEvidence(env, TX_ID)).body.status, 'in_progress');

    const other = 'spend_alice_req99999';
    assert.equal((await postGeneration(env, { chargeTxId: other })).status, 502);
    assert.equal((await getChargeEvidence(env, other)).body.status, 'failed');
    const retry = await postGeneration(env, { chargeTxId: other });
    assert.equal(retry.status, 402);
    assert.equal((await retry.json()).error, 'charge_invalid');
  } finally {
    restore();
  }
});

test('a Pro half-price debit is accepted for its tier', async () => {
  const stats = {};
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const restore = mockFal({ stats, firestore: () => chargeDoc({ delta: -5 }) });
  try {
    const response = await postGeneration(env, { chargeTxId: TX_ID, qualityTier: 'fast' });
    assert.equal(response.status, 200);
  } finally {
    restore();
  }
  assert.equal(stats.fal, 1);
});

test('a v2 receipt is checked against its own tier and base price', async () => {
  const cases = [
    ['config price, Pro half', { qualityTier: 'fast', basePrice: 12, delta: -6 }, 'fast', 200],
    ['config price, full', { qualityTier: 'fast', basePrice: 12, delta: -12 }, 'fast', 200],
    ['tier mismatch', { qualityTier: 'fast', basePrice: 10, delta: -10 }, 'balanced', 402],
    ['delta off the base price', { qualityTier: 'fast', basePrice: 12, delta: -10 }, 'fast', 402],
    ['base price without tier', { basePrice: 10, delta: -10 }, 'fast', 402],
    ['zero base price', { qualityTier: 'fast', basePrice: 0, delta: 0 }, 'fast', 402],
  ];
  for (const [label, overrides, qualityTier, status] of cases) {
    const stats = {};
    const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
    const restore = mockFal({ stats, firestore: () => chargeDoc(overrides) });
    try {
      const response = await postGeneration(env, { chargeTxId: TX_ID, qualityTier });
      assert.equal(response.status, status, label);
    } finally {
      restore();
    }
    assert.equal(stats.fal ?? 0, status === 200 ? 1 : 0, label);
  }
});

test('charge evidence requires the owner, 404s invalid ids, and reports not_started for an unused own receipt', async () => {
  const env = aiEnv(aiKv(), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  assert.equal((await getChargeEvidence(env, 'spend_alice_unseen01', null)).status, 401);
  assert.equal((await getChargeEvidence(env, 'bad.id')).status, 404);
  assert.equal((await getChargeEvidence(env, 'abc')).status, 404);

  const restoreMissing = mockFal({ firestore: () => new Response('missing', { status: 404 }) });
  try {
    assert.equal((await getChargeEvidence(env, 'spend_alice_unseen01')).status, 404);
  } finally {
    restoreMissing();
  }

  const restoreOwn = mockFal({ firestore: () => chargeDoc() });
  try {
    const unseen = await getChargeEvidence(env, 'spend_alice_unseen01');
    assert.equal(unseen.status, 200);
    assert.deepEqual(unseen.body, { status: 'not_started' });
    assert.equal(unseen.cache, 'private, no-store');
    assert.equal((await getChargeEvidence(env, 'spend_alice_unseen01', await makeToken({ sub: 'bob' }))).status, 404);
  } finally {
    restoreOwn();
  }
});

test('a paid request is never downgraded by the budget guardrail but an unpaid one still is', async () => {
  const storage = new MemoryStorage();
  await storage.put(`provider:fal:daily:${new Date().toISOString().slice(0, 10)}`, 29);
  const stats = {};
  const env = chargedEnv(aiKv(5), new AiQuotaCoordinator({ storage }));
  const restore = mockFal({ stats, firestore: () => chargeDoc({ delta: -75 }) });
  try {
    const paid = await postGeneration(env, { chargeTxId: TX_ID, qualityTier: 'balanced', targetSize: '256x256' });
    assert.equal(paid.status, 429);
    assert.equal((await paid.json()).error, 'budget_exhausted');
    assert.equal(stats.fal ?? 0, 0);
    assert.equal((await getChargeEvidence(env, TX_ID)).body.status, 'failed');
  } finally {
    restore();
  }

  const unpaidEnv = aiEnv(aiKv(5), new AiQuotaCoordinator({ storage }));
  const restoreUnpaid = mockFal({ stats });
  try {
    const unpaid = await postGeneration(unpaidEnv, { qualityTier: 'balanced', targetSize: '256x256' });
    assert.equal(unpaid.status, 200);
    assert.equal((await unpaid.json()).qualityTier, 'fast');
  } finally {
    restoreUnpaid();
  }
});

test('a variation request is charged at the stored tier of its parent', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  const kv = aiKv(5);
  await kv.put('ai:gen:gen-parent', JSON.stringify({
    generationId: 'gen-parent', userId: 'alice', prompt: 'A quiet mountain lake', stylePreset: 'minimal',
    qualityTier: 'fast', width: 1080, height: 1920,
  }));
  const env = chargedEnv(kv, coordinator);
  const token = await makeToken({ sub: 'alice' });
  const variation = (chargeTxId) => worker.fetch(
    new Request('https://prismwalls.com/api/ai/generations/gen-parent/variations', {
      method: 'POST',
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: JSON.stringify(chargeTxId == null ? {} : { chargeTxId }),
    }),
    env,
    { waitUntil() {} },
  );
  let doc = () => chargeDoc({ delta: -100 });
  const restore = mockFal({ firestore: () => doc() });
  try {
    assert.equal((await variation(null)).status, 402);
    assert.equal((await variation(TX_ID)).status, 402);
    doc = () => chargeDoc({ delta: -10 });
    assert.equal((await variation(TX_ID)).status, 200);
  } finally {
    restore();
  }
});

test('charge records expire after 24 hours and a stuck claim reads as failed', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  const send = async (body) => responseJson(await coordinator.fetch(quotaRequest({
    userId: 'alice', createdAtMs: Date.now(), ...body,
  })));
  const realNow = Date.now;
  try {
    assert.equal((await send({ op: 'charge_claim', txId: TX_ID })).status, 'new');
    assert.equal((await send({ op: 'charge_claim', txId: TX_ID })).status, 'in_progress');
    await send({ op: 'charge_finish', txId: TX_ID, outcome: 'succeeded', response: '{"a":1}' });
    assert.deepEqual(await send({ op: 'charge_claim', txId: TX_ID }), { ok: true, status: 'done', response: '{"a":1}' });

    const now = realNow();
    Date.now = () => now + 24 * 60 * 60 * 1000 + 1000;
    assert.equal((await send({ op: 'charge_status', txId: TX_ID })).status, 'not_started');

    Date.now = () => now;
    assert.equal((await send({ op: 'charge_claim', txId: 'spend_alice_stuck001' })).status, 'new');
    Date.now = () => now + 6 * 60 * 1000;
    assert.equal((await send({ op: 'charge_status', txId: 'spend_alice_stuck001' })).status, 'failed');
    assert.equal((await send({ op: 'charge_claim', txId: 'spend_alice_stuck001' })).status, 'failed');
  } finally {
    Date.now = realNow;
  }
});

test('health shows only ok for anonymous callers and budget numbers for a valid token', async () => {
  const env = aiEnv(aiKv(), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const anonymous = await worker.fetch(new Request('https://prismwalls.com/api/ai/health'), env, { waitUntil() {} });
  assert.equal(anonymous.status, 200);
  assert.deepEqual(await anonymous.json(), { ok: true });

  const token = await makeToken({ sub: 'alice' });
  const signedIn = await worker.fetch(
    new Request('https://prismwalls.com/api/ai/health', { headers: { authorization: `Bearer ${token}` } }),
    env,
    { waitUntil() {} },
  );
  const body = await signedIn.json();
  assert.equal(body.ok, true);
  assert.equal(typeof body.providers.fal.budget.dailyBudgetUsd, 'number');
});

test('prompt blocklist matches whole words only and keeps multi-word terms', async () => {
  const env = aiEnv(aiKv(10), new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const restore = mockFal();
  try {
    assert.equal((await postGeneration(env, { prompt: 'a bowl of grapes' })).status, 200);
    assert.equal((await postGeneration(env, { prompt: 'drape and scrape texture' })).status, 200);
    for (const prompt of ['rape', 'a scene of Rape.', 'child   porn', 'Deepfake nude of a star', 'gore kill']) {
      const response = await postGeneration(env, { prompt });
      assert.equal(response.status, 422, prompt);
      assert.equal((await response.json()).error, 'unsafe_prompt', prompt);
    }
  } finally {
    restore();
  }
});

test('unsafe style text is rejected for generation, free trials, and variations before provider work', async () => {
  const kv = aiKv(5);
  await kv.put('ai:gen:unsafe-style-parent', JSON.stringify({
    generationId: 'unsafe-style-parent',
    userId: 'alice',
    prompt: 'A quiet mountain lake',
    stylePreset: 'child porn',
    qualityTier: 'fast',
    width: 1080,
    height: 1920,
  }));
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage: new MemoryStorage() }));
  const stats = {};
  const restore = mockFal({ stats });
  try {
    const regular = await postGeneration(env, { stylePreset: 'child porn' });
    assert.equal(regular.status, 422);
    assert.equal((await regular.json()).error, 'unsafe_prompt');

    const trial = await postGeneration(
      env,
      { freeTrial: true, stylePreset: 'child porn' },
      await makeToken({ sub: 'alice' }),
    );
    assert.equal(trial.status, 422);
    assert.equal((await trial.json()).error, 'unsafe_prompt');

    const token = await makeToken({ sub: 'alice' });
    const variation = await worker.fetch(new Request(
      'https://prismwalls.com/api/ai/generations/unsafe-style-parent/variations', {
        method: 'POST',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify({ variationPrompt: 'warmer light' }),
      }), env, { waitUntil() {} });
    assert.equal(variation.status, 422);
    assert.equal((await variation.json()).error, 'unsafe_prompt');
  } finally {
    restore();
  }
  assert.equal(stats.fal ?? 0, 0);
});

test('the style description stays attached when generation falls back from Fal to Gemini', async () => {
  const kv = aiKv(5);
  await kv.put('ai:routing:active', JSON.stringify({
    hardUserDailyCap: 5,
    fallbackOrder: ['fal', 'gemini'],
    providers: { gemini: { enabled: true, weight: 0 } },
  }));
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage: new MemoryStorage() }), {
    GEMINI_API_KEY: 'test-gemini-key',
  });
  const originalFetch = globalThis.fetch;
  const calls = [];
  globalThis.fetch = async (input, init) => {
    const url = String(input);
    calls.push(url);
    if (url.startsWith('https://fal.run/')) return new Response('boom', { status: 500 });
    if (url.startsWith('https://generativelanguage.googleapis.com/')) {
      const request = JSON.parse(init.body);
      assert.equal(
        request.contents[0].parts[0].text,
        'A quiet mountain lake, stylized 3D render, smooth matte clay-like materials, soft global illumination, '
          + 'rendered CGI look',
      );
      return Response.json({ candidates: [{ content: { parts: [{
        inlineData: { data: Buffer.alloc(4096).toString('base64'), mimeType: 'image/png' },
      }] } }] });
    }
    throw new Error(`unexpected fetch ${url}`);
  };
  try {
    const response = await postGeneration(env, { stylePreset: '  3D RENDER  ' });
    assert.equal(response.status, 200);
  } finally {
    globalThis.fetch = originalFetch;
  }
  assert.deepEqual(calls.map((url) => url.startsWith('https://fal.run/') ? 'fal' : 'gemini'), ['fal', 'gemini']);
});

test('share page escapes titles once for text and attributes', async () => {
  const links = new MemoryKv([['AbCdEfGh', JSON.stringify({
    code: 'AbCdEfGh',
    type: 'share',
    canonical_url: `https://prismwalls.com${SHARE_PATH}`,
    created_at: new Date().toISOString(),
    preview: { title: "Don't & Co", description: 'A "quote" & more', username: "o'neil" },
    version: 1,
  })]]);
  const env = workerEnv({
    LINKS_KV: links,
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
  });
  for (const userAgent of [ANDROID_UA, 'WhatsApp/2.23']) {
    const body = await (await getShare(userAgent, '/l/AbCdEfGh', env)).text();
    assert.match(body, /og:title" content="Don&#39;t &amp; Co"/);
    assert.match(body, /og:description" content="A &quot;quote&quot; &amp; more"/);
    assert.match(body, /<title>Don&#39;t &amp; Co<\/title>/);
    assert.doesNotMatch(body, /&amp;#39;|&amp;amp;|&amp;quot;|&amp;lt;/);
  }
  const human = await (await getShare(ANDROID_UA, '/l/AbCdEfGh', env)).text();
  assert.match(human, /<h1>Don&#39;t &amp; Co<\/h1>/);
  assert.match(human, /by @o&#39;neil/);
});

test('human landing page adds the Smart App Banner meta with the canonical URL', async () => {
  const body = await (await getShare(IOS_UA)).text();
  assert.match(
    body,
    /<meta name="apple-itunes-app" content="app-id=6670200846, app-argument=https:\/\/prismwalls\.com\/share\?id=wall-1[^"]*" \/>/,
  );
  assert.match(body, />Open in Prism</);
});

test('a missing or malformed short link shows the unavailable page with a store link', async () => {
  const env = workerEnv({
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
  });
  const missing = await getShare(IOS_UA, '/l/ZzZzZzZz', env);
  assert.equal(missing.status, 404);
  assert.match(missing.headers.get('content-type'), /text\/html/);
  const missingBody = await missing.text();
  assert.match(missingBody, /PRISM/);
  assert.match(missingBody, /This link is no longer available/);
  assert.match(missingBody, /<a class="btn primary" href="\/wallpapers">Browse wallpapers<\/a>/);
  assert.match(missingBody, /href="https:\/\/apps\.apple\.com\/app\/id6670200846"[^>]*>Download on the App Store</);
  assert.doesNotMatch(missingBody, /Open Prism|Google Play/);

  const malformed = await getShare(ANDROID_UA, '/l/x', env);
  assert.equal(malformed.status, 400);
  const malformedBody = await malformed.text();
  assert.match(malformedBody, /<a class="btn primary" href="\/wallpapers">Browse wallpapers<\/a>/);
  assert.match(malformedBody, /href="https:\/\/play\.google\.com\/store\/apps\/details\?id=com\.hash\.prism"[^>]*>Get it on Google Play</);
});

function postLink(env, body, headers = {}, ctx = { waitUntil() {} }) {
  return worker.fetch(
    new Request('https://prismwalls.com/api/links', {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'CF-Connecting-IP': '203.0.113.9', ...headers },
      body: typeof body === 'string' ? body : JSON.stringify(body),
    }),
    env,
    ctx,
  );
}

test('createLink fails closed without CF-Connecting-IP', async () => {
  const response = await worker.fetch(new Request('https://prismwalls.com/api/links', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(LINK_BODY),
  }), workerEnv(), { waitUntil() {} });
  assert.equal(response.status, 503);
  assert.equal(response.headers.get('retry-after'), '60');
  assert.deepEqual(await response.json(), { error: 'unavailable' });
  assert.equal(response.headers.get('cache-control'), 'no-store');
});

const LINK_BODY = { type: 'share', canonical_url: 'https://prismwalls.com/share?id=wall-1' };
const NORMALIZED_LINK_URL = 'https://prismwalls.com/share?id=wall-1&thumb=';

test('new short codes map every input byte to a safe symbol and resolve their canonical URL', async (t) => {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
  const emitted = new Set();
  let nextByte = 0;
  const randomValues = t.mock.method(crypto, 'getRandomValues', (bytes) => {
    for (let i = 0; i < bytes.length; i += 1) {
      bytes[i] = nextByte & 0xff;
      nextByte += 1;
    }
    return bytes;
  });

  try {
    for (let block = 0; block < 32; block += 1) {
      const env = workerEnv();
      const response = await postLink(env, LINK_BODY);
      assert.equal(response.status, 201);
      const { code, canonical_url: canonicalUrl } = await response.json();
      assert.equal(canonicalUrl, NORMALIZED_LINK_URL);
      assert.equal(code.length, 8);
      assert.match(code, /^[A-Za-z2-9]{8}$/);
      assert.doesNotMatch(code, /[0Oo1Il]/, code);
      for (const symbol of code) emitted.add(symbol);

      const lookup = await worker.fetch(new Request(`https://prismwalls.com/api/links/${code}`), env);
      assert.equal(lookup.status, 200);
      assert.equal((await lookup.json()).canonical_url, NORMALIZED_LINK_URL);
    }
  } finally {
    randomValues.mock.restore();
  }

  assert.equal(nextByte, 256);
  assert.deepEqual([...emitted].sort(), [...alphabet].sort());
});

test('legacy short codes keep exact lookup, landing, query alias and OG behavior', async () => {
  const codes = ['0Oo1IlXY', 'lNJJdcM5', 'INJJdcM5'];
  const links = new MemoryKv(codes.map((code, index) => [code, JSON.stringify({
    code,
    type: 'share',
    canonical_url: `https://prismwalls.com/share?id=legacy-${index}`,
    created_at: new Date().toISOString(),
    preview: { title: `Legacy ${index}`, image_source_url: `https://images.example.test/${index}.jpg` },
    version: 1,
  })]));
  const env = workerEnv({
    LINKS_KV: links,
    OG_FALLBACK_IMAGE: 'https://images.example.test/fallback.jpg',
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
  });

  for (const [index, code] of codes.entries()) {
    const lookup = await worker.fetch(new Request(`https://prismwalls.com/api/links/${code}`), env);
    assert.equal(lookup.status, 200, code);
    assert.equal((await lookup.json()).canonical_url, `https://prismwalls.com/share?id=legacy-${index}&thumb=`);

    const landing = await getShare(ANDROID_UA, `/l/${code}`, env);
    assert.equal(landing.status, 200, code);
    assert.match(await landing.text(), new RegExp(`Legacy ${index}`));

    const queryAlias = await getShare(ANDROID_UA, `/l?code=${code}`, env);
    assert.equal(queryAlias.status, 200, code);
    assert.match(await queryAlias.text(), new RegExp(`Legacy ${index}`));

    const og = await getOg(env, `/og/${code}.jpg`);
    assert.equal(og.status, 302, code);
    assert.equal(og.headers.get('location'), 'https://images.example.test/fallback.jpg');
  }
});

test('short-code fallback generation emits only safe symbols', async (t) => {
  let randomCalls = 0;
  const randomValues = t.mock.method(crypto, 'getRandomValues', (bytes) => {
    bytes.fill(randomCalls++ < 10 ? 0 : 1);
    return bytes;
  });
  const links = new MemoryKv([['AAAAAAAA', JSON.stringify({ marker: 'existing short code' })]]);
  const env = workerEnv({ LINKS_KV: links });

  try {
    const response = await postLink(env, LINK_BODY);
    assert.equal(response.status, 201);
    const { code } = await response.json();
    assert.equal(code, 'BBBBBBBBBB');
    assert.equal(code.length, 10);
    assert.doesNotMatch(code, /[0Oo1Il]/, code);
    assert.equal(randomCalls, 11);
  } finally {
    randomValues.mock.restore();
  }
});

test('short-code allocation retries a collided safe fallback and preserves existing records', async (t) => {
  const fixedNow = 1_700_000_000_000;
  assert.equal(fixedNow.toString(36), 'loyw3v28');
  const dateNow = t.mock.method(Date, 'now', () => fixedNow);
  let randomCalls = 0;
  const randomValues = t.mock.method(crypto, 'getRandomValues', (bytes) => {
    const value = randomCalls++ < 11 ? 0 : 1;
    bytes.fill(value);
    return bytes;
  });
  const links = new MemoryKv([
    ['AAAAAAAA', JSON.stringify({ marker: 'eight-character record' })],
    ['AAAAAAAAAA', JSON.stringify({ marker: 'ten-character record' })],
  ]);
  const env = workerEnv({ LINKS_KV: links });

  try {
    const response = await postLink(env, LINK_BODY);
    assert.equal(response.status, 201);
    const { code } = await response.json();
    assert.equal(code, 'BBBBBBBBBB');
    assert.match(code, /^[A-HJ-NP-Za-hj-km-np-z2-9]{10}$/);
    assert.equal(randomCalls, 12);
    assert.deepEqual(JSON.parse(await links.get('AAAAAAAA')), { marker: 'eight-character record' });
    assert.deepEqual(JSON.parse(await links.get('AAAAAAAAAA')), { marker: 'ten-character record' });

    const lookup = await worker.fetch(new Request(`https://prismwalls.com/api/links/${code}`), env);
    assert.equal(lookup.status, 200);
    assert.equal((await lookup.json()).canonical_url, NORMALIZED_LINK_URL);
  } finally {
    randomValues.mock.restore();
    dateNow.mock.restore();
  }
});

test('short-code allocation fails closed after ten collisions at each length', async (t) => {
  const fixedNow = 1_700_000_000_000;
  assert.equal(fixedNow.toString(36), 'loyw3v28');
  const dateNow = t.mock.method(Date, 'now', () => fixedNow);
  const randomValues = t.mock.method(crypto, 'getRandomValues', (bytes) => bytes.fill(0));
  const fallbackCode = `${fixedNow.toString(36)}AA`;
  const initial = new Map([
    ['AAAAAAAA', JSON.stringify({ marker: 'eight-character record' })],
    ['AAAAAAAAAA', JSON.stringify({ marker: 'ten-character record' })],
    [fallbackCode, JSON.stringify({ marker: 'timestamp fallback record' })],
  ]);
  const writes = [];
  const links = {
    async get(key) { return initial.get(key) ?? null; },
    async put(key, value) { writes.push([key, value]); initial.set(key, value); },
  };
  const env = workerEnv({ LINKS_KV: links });
  const scheduled = [];

  try {
    const response = await postLink(env, LINK_BODY, {}, { waitUntil(promise) { scheduled.push(promise); } });
    assert.deepEqual(JSON.parse(initial.get('AAAAAAAA')), { marker: 'eight-character record' });
    assert.deepEqual(JSON.parse(initial.get('AAAAAAAAAA')), { marker: 'ten-character record' });
    assert.deepEqual(JSON.parse(initial.get(fallbackCode)), { marker: 'timestamp fallback record' });
    assert.equal(response.status, 503);
    assert.deepEqual(await response.json(), { error: 'code_generation_exhausted' });
    assert.equal(randomValues.mock.callCount(), 20);
    assert.deepEqual(writes.filter(([key]) => !key.startsWith('rl:')), []);
    assert.equal(scheduled.length, 0);
  } finally {
    randomValues.mock.restore();
    dateNow.mock.restore();
  }
});

test('Prism share links keep supplied opaque R2 preview URLs only from a valid configured base', async () => {
  const hash = 'b'.repeat(64);
  const env = workerEnv({ R2_PREVIEW_BASE_URL: 'https://cdn.example.test/media' });
  const response = await postLink(env, {
    type: 'share',
    canonical_url: `https://prismwalls.com/share?id=wall-${hash}&source=prism&thumb=${encodeURIComponent(`https://cdn.example.test/media/previews/${hash}.img`)}`,
    preview: { image_source_url: 'https://raw.githubusercontent.com/private/original.jpg' },
  });
  assert.equal(response.status, 201);
  const body = await response.json();
  const record = JSON.parse(await env.LINKS_KV.get(body.code));
  const expected = `https://cdn.example.test/media/previews/${hash}.img`;
  assert.equal(new URL(body.canonical_url).searchParams.get('thumb'), expected);
  assert.equal(record.preview.image_source_url, expected);

  const otherHash = 'c'.repeat(64);
  const logicalIdResponse = await postLink(env, {
    type: 'share',
    canonical_url: `https://prismwalls.com/share?id=${hash}&source=prism&thumb=${encodeURIComponent(`https://cdn.example.test/media/previews/${otherHash}.img`)}`,
  });
  const logicalIdRecord = JSON.parse(await env.LINKS_KV.get((await logicalIdResponse.json()).code));
  assert.equal(new URL(logicalIdRecord.canonical_url).searchParams.get('thumb'),
    `https://cdn.example.test/media/previews/${otherHash}.img`);

  for (const invalidBase of [
    'http://cdn.example.test/media',
    'https://user:pass@cdn.example.test/media',
    'https://cdn.example.test/media?token=secret',
    'https://cdn.example.test/media#preview',
    'https://cdn.example.test:8443/media',
  ]) {
    const invalidEnv = workerEnv({ R2_PREVIEW_BASE_URL: invalidBase });
    const invalidResponse = await postLink(invalidEnv, {
      type: 'share',
      canonical_url: `https://prismwalls.com/share?id=${hash}&source=prism`,
    });
    assert.equal(invalidResponse.status, 201);
    const invalidRecord = JSON.parse(await invalidEnv.LINKS_KV.get((await invalidResponse.json()).code));
    assert.equal(new URL(invalidRecord.canonical_url).searchParams.get('thumb'), '');
  }
});

test('wallpaper shares discard original URLs from canonical and payload input', async () => {
  const original = 'https://raw.githubusercontent.com/private/premium-original.jpg?token=secret';
  for (const body of [
    { type: 'share', canonical_url: `https://prismwalls.com/share?id=premium&url=${encodeURIComponent(original)}`,
      preview: { image_source_url: original } },
    { type: 'share', payload: { id: 'premium', source: 'prism', url: original },
      preview: { image_source_url: original } },
    { type: 'share', canonical_url: `https://prismwalls.com/share?id=premium&source=prism&thumb=${encodeURIComponent(original)}`,
      preview: { image_source_url: original } },
  ]) {
    const env = workerEnv();
    const response = await postLink(env, body);
    assert.equal(response.status, 201);
    const record = JSON.parse(await env.LINKS_KV.get((await response.json()).code));
    assert.equal(new URL(record.canonical_url).searchParams.has('url'), false);
    assert.equal(record.preview.image_source_url, '');
    assert.ok(!JSON.stringify(record).includes('premium-original'));
  }
  const landing = await (await getShare(ANDROID_UA,
    `/share?id=premium&url=${encodeURIComponent(original)}`)).text();
  assert.ok(!landing.includes('premium-original'));
  const env = workerEnv({
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
    LINKS_KV: new MemoryKv([['AbCdEfGh', JSON.stringify({
    code: 'AbCdEfGh',
    type: 'share',
    canonical_url: `https://prismwalls.com/share?id=premium&url=${encodeURIComponent(original)}&thumb=${encodeURIComponent(original)}`,
    preview: { image_source_url: original },
  })]]) });
  const storedLanding = await (await getShare(ANDROID_UA, '/l/AbCdEfGh', env)).text();
  assert.ok(!storedLanding.includes('premium-original'));
  assert.doesNotMatch(storedLanding, /ownedThumbnail/);
  const invalid = await (await getShare(ANDROID_UA,
    `/share?id=..%2Fpremium&source=prism&thumb=${encodeURIComponent(original)}`)).text();
  assert.ok(!invalid.includes('premium-original'));
  assert.doesNotMatch(invalid, /src="[^"]*ownedThumbnail/);
});

test('createLink refuses oversized bodies by header and by streamed size', async () => {
  const env = workerEnv();
  const big = JSON.stringify({ ...LINK_BODY, campaign: { note: 'x'.repeat(20 * 1024) } });

  const declared = await postLink(env, big, { 'content-length': String(big.length) });
  assert.equal(declared.status, 413);

  const streamed = await postLink(env, big);
  assert.equal(streamed.status, 413);
  assert.equal((await postLink(env, LINK_BODY)).status, 201);
});

test('createLink keeps a flat campaign of short strings and drops anything else', async () => {
  const env = workerEnv();
  const stored = async (campaign) => {
    const response = await postLink(env, { ...LINK_BODY, campaign });
    assert.equal(response.status, 201);
    const record = JSON.parse(await env.LINKS_KV.get((await response.json()).code));
    return record.campaign;
  };
  assert.deepEqual(await stored({ source: 'spring', medium: 'push' }), { source: 'spring', medium: 'push' });
  assert.equal(await stored({ nested: { a: 'b' } }), undefined);
  assert.equal(await stored({ count: 3 }), undefined);
  assert.equal(await stored(['a']), undefined);
  assert.equal(await stored({ long: 'x'.repeat(101) }), undefined);
  assert.equal(await stored({ ['k'.repeat(101)]: 'v' }), undefined);
  assert.equal(
    await stored(Object.fromEntries(Array.from({ length: 11 }, (_, i) => [`k${i}`, 'v']))),
    undefined,
  );
});

const RENDER_ENV = { BROWSER_RENDERING_ACCOUNT_ID: 'acct', BROWSER_RENDERING_API_TOKEN: 'token' };

function ogWorkerEnv(overrides = {}) {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  let ogBumps = 0;
  const env = aiEnv(overrides.AI_STATE_KV ?? new MemoryKv(), coordinator, {
    ...RENDER_ENV,
    R2_PREVIEW_BASE_URL: 'https://img.prismwalls.com',
    ...overrides,
    AI_QUOTA_DO: {
      idFromName: () => 'quota-object',
      get: () => ({
        fetch: async (url, init) => {
          const request = new Request(url, init);
          const peek = await request.clone().json().catch(() => ({}));
          if (peek.op === 'rate_limit_bump' && String(peek.key ?? '').includes('rl:og:')) ogBumps += 1;
          return coordinator.fetch(request);
        },
      }),
    },
  });
  return { env, coordinator, ogBumps: () => ogBumps };
}

function mockOgRender({ stats = null, renderStatus = 200 } = {}) {
  const originalFetch = globalThis.fetch;
  const calls = { renders: [], firestore: [] };
  globalThis.fetch = async (input, init) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.includes('/browser-rendering/screenshot')) {
      calls.renders.push(JSON.parse(init.body));
      return renderStatus === 200
        ? new Response(new Uint8Array([0xff, 0xd8, 0xff, 0xd9]))
        : new Response('down', { status: renderStatus });
    }
    if (url.startsWith('https://firestore.googleapis.com/')) {
      calls.firestore.push(url);
      return stats == null ? new Response('{}', { status: 404 }) : Response.json({ fields: stats });
    }
    throw new Error(`unexpected fetch ${url}`);
  };
  return { calls, restore: () => { globalThis.fetch = originalFetch; } };
}

function storedLink(code, type, canonicalPath, preview, extra = {}) {
  return [code, JSON.stringify({
    code,
    type,
    canonical_url: `https://prismwalls.com${canonicalPath}`,
    created_at: new Date().toISOString(),
    preview,
    version: 1,
    ...extra,
  })];
}

function getOg(env, path, { ip = '203.0.113.9' } = {}) {
  const headers = ip == null ? {} : { 'CF-Connecting-IP': ip };
  return worker.fetch(new Request(`https://prismwalls.com${path}`, { headers }), env, { waitUntil() {} });
}

test('createLink stores creator, counts and safe gallery images, drops bad values and returns a versioned JPEG URL', async () => {
  const env = workerEnv({ GH_USERNAME: 'Hash-Studios', GH_REPO_WALLS: 'Prism' });
  const response = await postLink(env, {
    type: 'user',
    canonical_url: 'https://prismwalls.com/user/maya',
    preview: {
      title: 'Maya Rao (@maya)',
      username: 'maya',
      creator_name: '<b>Maya</b> Rao',
      image_source_url: 'https://lh3.googleusercontent.com/a/photo=s96-c',
      follower_count: 2400,
      wallpaper_count: -3,
      gallery: [
        'https://raw.githubusercontent.com/Hash-Studios/Prism/main/walls/thumb_1.jpg',
        'https://raw.githubusercontent.com/Hash-Studios/Prism/main/walls/original_4.jpg',
        'https://prismwalls.com/api/ai/assets/ai/studio/original_5.jpg',
        'https://prismwalls.com/api/ai/assets/ai/studio/thumb_5.jpg',
        'https://evil.example.com/2.jpg',
        42,
        'https://raw.githubusercontent.com/Hash-Studios/Prism/main/walls/thumb_3.jpg',
        'https://firebasestorage.googleapis.com/v0/b/prism/o/ownedThumbnail',
      ],
    },
  });
  assert.equal(response.status, 201);
  const { code, og_image_url: ogImageUrl } = await response.json();
  assert.equal(ogImageUrl, `https://prismwalls.com/og/${code}.jpg?v=2`);

  const { preview, version } = JSON.parse(await env.LINKS_KV.get(code));
  assert.equal(version, 2);
  assert.equal(preview.creator_name, 'Maya Rao');
  assert.equal(preview.image_source_url, 'https://lh3.googleusercontent.com/a/photo=s96-c');
  assert.equal(preview.follower_count, 2400);
  assert.equal(preview.wallpaper_count, null);
  assert.deepEqual(preview.gallery, [
    'https://raw.githubusercontent.com/Hash-Studios/Prism/main/walls/thumb_1.jpg',
    'https://prismwalls.com/api/ai/assets/ai/studio/thumb_5.jpg',
  ]);
});

test('an old share link renders the new card once, as a JPEG with its public wallpaper counts', async () => {
  const { env } = ogWorkerEnv({
    LINKS_KV: new MemoryKv([
      storedLink('OldWall1', 'share', SHARE_PATH, {
        title: 'wall-1 - Prism',
        wall_id: 'wall-1',
        provider: 'Prism',
        image_source_url: 'https://raw.githubusercontent.com/Hash-Studios/x.jpg',
      }, { og_storage: 'kv' }),
      ['og:OldWall1-v1.png', Buffer.from([0x89, 0x50]).toString('base64')],
    ]),
  });
  const { calls, restore } = mockOgRender({ stats: { views: { integerValue: '3048' }, favs: { integerValue: '1' } } });
  try {
    const first = await getOg(env, '/og/OldWall1.png');
    assert.equal(first.status, 200);
    assert.equal(first.headers.get('content-type'), 'image/jpeg');
    assert.equal(calls.renders.length, 1);
    assert.deepEqual(calls.renders[0].screenshotOptions, { type: 'jpeg', quality: 85 });
    assert.match(calls.firestore[0], /\/documents\/wallpaper_stats\/WALL-1$/);

    const html = calls.renders[0].html;
    assert.match(html, />Wallpaper on Prism</);
    assert.doesNotMatch(html, /wall-1 - Prism/);
    assert.match(html, />3k<\/div><div class="lbl">Views</);
    assert.match(html, />1<\/div><div class="lbl">Favourite</);
    assert.doesNotMatch(html, /cloudfunctions\.net\/ownedThumbnail/);

    const record = JSON.parse(await env.LINKS_KV.get('OldWall1'));
    assert.equal(record.version, 2);
    assert.equal(record.og_storage, 'kv');

    const second = await getOg(env, '/og/OldWall1.jpg');
    assert.equal(second.headers.get('content-type'), 'image/jpeg');
    assert.equal(calls.renders.length, 1);
  } finally {
    restore();
  }
});

test('when the new card fails to render, an old link keeps its old image with a short cache', async () => {
  const env = workerEnv({
    ...RENDER_ENV,
    LINKS_KV: new MemoryKv([
      storedLink('OldWall2', 'share', SHARE_PATH, { title: 'Sunset', wall_id: 'wall-1' }, { og_storage: 'kv' }),
      ['og:OldWall2-v1.png', Buffer.from([0x89, 0x50]).toString('base64')],
    ]),
  });
  const { restore } = mockOgRender({ renderStatus: 500 });
  try {
    const response = await getOg(env, '/og/OldWall2.jpg');
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('content-type'), 'image/png');
    assert.equal(response.headers.get('cache-control'), 'public, max-age=300');
    assert.deepEqual([...new Uint8Array(await response.arrayBuffer())], [0x89, 0x50]);
    assert.equal(JSON.parse(await env.LINKS_KV.get('OldWall2')).version, 1);
  } finally {
    restore();
  }
});

const FOLDER_IMAGE = `https://img.prismwalls.com/push-gallery/v1/${'d'.repeat(64)}.jpg`;
const FOLDER_ENV = { ...RENDER_ENV, R2_PREVIEW_BASE_URL: 'https://img.prismwalls.com' };

test('folder page links use a public cover when the gallery strip is unavailable', async () => {
  const env = workerEnv(FOLDER_ENV);
  const image = `https://img.prismwalls.com/previews/${'a'.repeat(64)}.img`;
  const response = await postLink(env, {
    type: 'page', canonical_url: 'https://prismwalls.com/folder/AbC123',
    preview: { title: 'Purple Landscapes', image_source_url: image },
  });
  assert.equal(response.status, 201);
  const { code, og_image_url: ogImageUrl } = await response.json();
  assert.equal(ogImageUrl, image);
  const crawler = await (await getShare('WhatsApp/2.23', `/l/${code}`, env)).text();
  assert.ok(crawler.includes(`<meta property="og:image" content="${image}" />`));
  assert.doesNotMatch(crawler, /og:image:(?:width|height)/);
  assert.ok(crawler.includes(`<meta name="twitter:image" content="${image}" />`));
});

test('folder page links keep their push-gallery share image as og:image and skip the browser card', async () => {
  const env = workerEnv(FOLDER_ENV);
  const response = await postLink(env, {
    type: 'page',
    canonical_url: 'https://prismwalls.com/folder/AbC123',
    preview: { title: 'Sunset Set', description: '12 wallpapers by Maya', image_source_url: FOLDER_IMAGE },
  });
  assert.equal(response.status, 201);
  const { code, og_image_url: ogImageUrl } = await response.json();
  assert.equal(ogImageUrl, FOLDER_IMAGE);
  assert.equal(JSON.parse(await env.LINKS_KV.get(code)).preview.image_source_url, FOLDER_IMAGE);

  const crawler = await (await getShare('WhatsApp/2.23', `/l/${code}`, env)).text();
  assert.match(crawler, /og:title" content="Sunset Set"/);
  assert.ok(crawler.includes(`<meta property="og:image" content="${FOLDER_IMAGE}" />`));
  assert.match(crawler, /og:image:width" content="1200"/);
  assert.match(crawler, /og:image:height" content="545"/);
});

test('folder page links without an allowed preview image use the Prism icon, not a missing browser card', async () => {
  const env = workerEnv(FOLDER_ENV);
  const response = await postLink(env, {
    type: 'page',
    canonical_url: 'https://prismwalls.com/folder/AbC123',
    preview: { title: 'Night', description: '12 wallpapers', image_source_url: 'https://example.com/private.jpg' },
  });
  assert.equal(response.status, 201);
  const { code } = await response.json();
  const crawler = await (await getShare('WhatsApp/2.23', `/l/${code}`, env)).text();
  assert.ok(crawler.includes('og:image" content="https://raw.githubusercontent.com/Hash-Studios/Prism/master/assets/icon/ios.png"'));
  assert.doesNotMatch(crawler, new RegExp(`/og/${code}\\.jpg`));
});

test('folder page links reject images outside the allowed strip and public cover paths', async () => {
  const env = workerEnv(FOLDER_ENV);
  const hash = 'd'.repeat(64);
  for (const image of [
    `https://evil.example.com/push-gallery/v1/${hash}.jpg`,
    'https://img.prismwalls.com/push-gallery/v1/../x.jpg',
    `${FOLDER_IMAGE}?token=secret`,
    `${FOLDER_IMAGE}#fragment`,
    `https://user:pass@img.prismwalls.com/push-gallery/v1/${hash}.jpg`,
    `https://img.prismwalls.com:8443/push-gallery/v1/${hash}.jpg`,
    `http://img.prismwalls.com/push-gallery/v1/${hash}.jpg`,
    `https://img.prismwalls.com/previews/${hash}.img?token=secret`,
    `https://evil.example.com/previews/${hash}.img`,
    'https://img.prismwalls.com/previews/original.img',
    `https://img.prismwalls.com/push-gallery/v1/${hash}.png`,
    `https://img.prismwalls.com/push-gallery/v1/${'D'.repeat(64)}.jpg`,
  ]) {
    const response = await postLink(env, {
      type: 'page',
      canonical_url: 'https://prismwalls.com/folder/AbC123',
      preview: { title: 'Sunset Set', image_source_url: image },
    });
    assert.equal(response.status, 201, image);
    const record = JSON.parse(await env.LINKS_KV.get((await response.json()).code));
    assert.equal(record.preview.image_source_url, '', image);
  }
});

test('folder page links schedule no browser card while other page links still do', async () => {
  const { calls, restore } = mockOgRender();
  try {
    const { env } = ogWorkerEnv(FOLDER_ENV);
    const folderTasks = [];
    const folder = await postLink(env, {
      type: 'page',
      canonical_url: 'https://prismwalls.com/folder/AbC123',
      preview: { title: 'Sunset Set', image_source_url: FOLDER_IMAGE },
    }, {}, { waitUntil: (task) => folderTasks.push(task) });
    assert.equal(folder.status, 201);
    assert.equal(folderTasks.length, 0);
    assert.equal(calls.renders.length, 0);

    const dropTasks = [];
    const drops = await postLink(env, { type: 'page', payload: { path: '/drops/week-42' } },
      {}, { waitUntil: (task) => dropTasks.push(task) });
    assert.equal(drops.status, 201);
    assert.equal(dropTasks.length, 1);
    await Promise.all(dropTasks);
    assert.equal(calls.renders.length, 1);
  } finally {
    restore();
  }
});

test('a folder landing without a short code shows a generic title and hides the folder id', async () => {
  const body = await (await getShare(ANDROID_UA, '/folder/AbC123')).text();
  assert.match(body, /<title>A folder on Prism<\/title>/);
  assert.match(body, /og:title" content="A folder on Prism"/);
  assert.match(body, /Open this folder in Prism\./);
  assert.doesNotMatch(body, /<title>[^<]*AbC123/);
  assert.doesNotMatch(body, /og:title" content="[^"]*AbC123/);
});

test('folder invite links keep a valid invite code and refuse any other query', async () => {
  const env = workerEnv(FOLDER_ENV);
  const invite = 'https://prismwalls.com/folder/f1?invite=ABCDEFGHJK';
  const created = await postLink(env, { type: 'page', canonical_url: invite });
  assert.equal(created.status, 201);
  const { code } = await created.json();
  const lookup = await worker.fetch(new Request(`https://prismwalls.com/api/links/${code}`), env);
  assert.equal(lookup.status, 200);
  assert.equal((await lookup.json()).canonical_url, invite);

  for (const canonical of [
    'https://prismwalls.com/folder/f1?invite=bad',
    'https://prismwalls.com/folder/f1?invite=ABCDEFGHJK&x=1',
    'https://prismwalls.com/library?invite=ABCDEFGHJK',
  ]) {
    const response = await postLink(env, { type: 'page', canonical_url: canonical });
    assert.equal(response.status, 400, canonical);
    assert.equal((await response.json()).error, 'invalid_canonical_url', canonical);
  }
});

test('folder invite landing shows the invite title and description', async () => {
  const body = await (await getShare(ANDROID_UA, '/folder/f1?invite=ABCDEFGHJK')).text();
  assert.match(body, /<title>An invite to a folder on Prism<\/title>/);
  assert.match(body, /og:title" content="An invite to a folder on Prism"/);
  assert.match(body, /Open this invite in Prism to join the folder\./);
});

test('profile and invite cards read names from old titles and never query wallpaper counts', async () => {
  const { env } = ogWorkerEnv({
    LINKS_KV: new MemoryKv([
      storedLink('OldUser1', 'user', '/user/maya', { title: 'Maya Rao (@maya)', username: 'maya' }),
      storedLink('OldRefr1', 'refer', '/refer/uid-1', {
        title: 'Maya Rao invited you to Prism',
        image_source_url: 'https://lh3.googleusercontent.com/a/photo',
      }),
      storedLink('OldRefr2', 'refer', '/refer/uid-2', { title: 'Join Prism' }),
    ]),
  });
  const { calls, restore } = mockOgRender();
  try {
    for (const code of ['OldUser1', 'OldRefr1', 'OldRefr2']) {
      assert.equal((await getOg(env, `/og/${code}.jpg`)).status, 200);
    }
    const [profile, invite, anonymous] = calls.renders.map((render) => render.html);
    assert.match(profile, /<div class="title"[^>]*>Maya Rao<span class="handle">@maya<\/span>/);
    assert.match(profile, /class="big-avatar" src="[^"]*prism\.webp"/);
    assert.doesNotMatch(profile, /class="stats"/);
    assert.match(invite, /<img class="avatar" src="https:\/\/lh3\.googleusercontent\.com\/a\/photo"/);
    assert.match(invite, /<b>Maya Rao<\/b><\/span><span class="sub">invited you to Prism/);
    assert.match(invite, /web\/public\/assets\/og\/invite-1\.jpg/);
    assert.match(anonymous, /<b>Join Prism<\/b>/);
    assert.equal(calls.firestore.length, 0);
  } finally {
    restore();
  }
});

test('OG cards stay public when CF-Connecting-IP is missing and skip paid rendering', async () => {
  const { env } = ogWorkerEnv({
    LINKS_KV: new MemoryKv([
      storedLink('OldWall3', 'share', SHARE_PATH, {
        title: 'Sunset', wall_id: 'wall-1', image_source_url: 'https://raw.githubusercontent.com/Hash-Studios/x.jpg',
      }),
    ]),
  });
  const { calls, restore } = mockOgRender();
  try {
    const response = await getOg(env, '/og/OldWall3.jpg', { ip: null });
    assert.equal(response.status, 302);
    assert.equal(response.headers.get('location'), PUBLIC_OG_THUMB);
    assert.equal(calls.renders.length, 0);
  } finally {
    restore();
  }
});

test('concurrent OG renders for the same code screenshot once and charge quota once', async () => {
  const { env, ogBumps } = ogWorkerEnv({
    LINKS_KV: new MemoryKv([
      storedLink('SameOg01', 'share', SHARE_PATH, {
        title: 'Sunset', wall_id: 'wall-1', image_source_url: 'https://raw.githubusercontent.com/Hash-Studios/x.jpg',
      }),
    ]),
  });
  const { calls, restore } = mockOgRender();
  try {
    const [first, second] = await Promise.all([
      getOg(env, '/og/SameOg01.jpg'),
      getOg(env, '/og/SameOg01.jpg'),
    ]);
    assert.equal(first.status, 200);
    assert.equal(second.status, 200);
    assert.equal(calls.renders.length, 1);
    assert.equal(ogBumps(), 1);
    await first.arrayBuffer();
    await second.arrayBuffer();
  } finally {
    restore();
  }
});

test('distinct OG codes each consume quota and screenshot once', async () => {
  const { env, ogBumps } = ogWorkerEnv({
    LINKS_KV: new MemoryKv([
      storedLink('DiffOg01', 'share', SHARE_PATH, {
        title: 'Sunset', wall_id: 'wall-1', image_source_url: 'https://raw.githubusercontent.com/Hash-Studios/x.jpg',
      }),
      storedLink('DiffOg02', 'share', SHARE_PATH, {
        title: 'Dawn', wall_id: 'wall-2', image_source_url: 'https://raw.githubusercontent.com/Hash-Studios/y.jpg',
      }),
    ]),
  });
  const { calls, restore } = mockOgRender();
  try {
    assert.equal((await getOg(env, '/og/DiffOg01.jpg')).status, 200);
    assert.equal((await getOg(env, '/og/DiffOg02.jpg')).status, 200);
    assert.equal(calls.renders.length, 2);
    assert.equal(ogBumps(), 2);
  } finally {
    restore();
  }
});

test('an IP is limited to twenty paid OG renders in ten minutes and then falls back', async () => {
  const codes = Array.from({ length: 21 }, (_, index) => `OgLimit${String(index + 1).padStart(2, '0')}`);
  const { env, ogBumps } = ogWorkerEnv({
    LINKS_KV: new MemoryKv(codes.map((code) => storedLink(code, 'share', SHARE_PATH, {
      title: 'Sunset', wall_id: 'wall-1', image_source_url: 'https://raw.githubusercontent.com/Hash-Studios/x.jpg',
    }))),
  });
  const { calls, restore } = mockOgRender();
  try {
    for (const [index, code] of codes.entries()) {
      const response = await getOg(env, `/og/${code}.jpg`);
      if (index < 20) {
        assert.equal(response.status, 200, code);
      } else {
        assert.equal(response.status, 302, code);
        assert.equal(response.headers.get('location'), PUBLIC_OG_THUMB);
      }
    }
    assert.equal(calls.renders.length, 20);
    assert.equal(ogBumps(), 21);
  } finally {
    restore();
  }
});

test('OG rendering fails closed when the Durable Object limiter is down', async () => {
  const env = workerEnv({
    ...RENDER_ENV,
    R2_PREVIEW_BASE_URL: 'https://img.prismwalls.com',
    LINKS_KV: new MemoryKv([
      storedLink('OgDoFail', 'share', SHARE_PATH, {
        title: 'Sunset', wall_id: 'wall-1', image_source_url: PUBLIC_OG_THUMB,
      }),
    ]),
  });
  const { calls, restore } = mockOgRender();
  try {
    const response = await getOg(env, '/og/OgDoFail.jpg');
    assert.equal(response.status, 302);
    assert.equal(response.headers.get('location'), PUBLIC_OG_THUMB);
    assert.equal(calls.renders.length, 0);
  } finally {
    restore();
  }
});

test('OG rendering retries after a failed screenshot', async () => {
  const { env } = ogWorkerEnv({
    LINKS_KV: new MemoryKv([
      storedLink('OgRetry1', 'share', SHARE_PATH, {
        title: 'Sunset', wall_id: 'wall-1', image_source_url: 'https://raw.githubusercontent.com/Hash-Studios/x.jpg',
      }),
    ]),
  });
  const failing = mockOgRender({ renderStatus: 500 });
  try {
    const first = await getOg(env, '/og/OgRetry1.jpg');
    assert.equal(first.status, 302);
    assert.equal(first.headers.get('location'), PUBLIC_OG_THUMB);
    assert.equal(failing.calls.renders.length, 1);
  } finally {
    failing.restore();
  }
  const ok = mockOgRender();
  try {
    const second = await getOg(env, '/og/OgRetry1.jpg');
    assert.equal(second.status, 200);
    assert.equal(ok.calls.renders.length, 1);
    await second.arrayBuffer();
  } finally {
    ok.restore();
  }
});

test('card HTML escapes text, shows the logo without an image, and counts read short', () => {
  const html = renderOgCardHtml({ kind: 'wallpaper', label: 'Wallpaper', title: 'Tom & "Jerry" <3', image: '', stats: [], chip: null });
  assert.match(html, /Tom &amp; &quot;Jerry&quot; &lt;3/);
  assert.match(html, /<img class="logo" src="[^"]*prism\.webp"/);
  assert.deepEqual(
    [0, 999, 1000, 1234, 51_000, 2_500_000].map(formatCount),
    ['0', '999', '1k', '1.2k', '51k', '2.5M'],
  );
});

test('createLink rate limit uses the Durable Object counter and falls back to KV when it fails', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  const doEnv = aiEnv(aiKv(), coordinator, { LINKS_KV: new MemoryKv() });
  for (let i = 0; i < 20; i += 1) {
    assert.equal((await postLink(doEnv, LINK_BODY)).status, 201, `call ${i}`);
  }
  assert.equal((await postLink(doEnv, LINK_BODY)).status, 429);
  assert.equal(await doEnv.LINKS_KV.get('rl:10m:203.0.113.9'), null);

  const kvEnv = workerEnv();
  for (let i = 0; i < 20; i += 1) {
    assert.equal((await postLink(kvEnv, LINK_BODY)).status, 201, `call ${i}`);
  }
  assert.equal((await postLink(kvEnv, LINK_BODY)).status, 429);
});

test('rate limit counter resets after its window', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  const bump = async () => responseJson(await coordinator.fetch(
    quotaRequest({ op: 'rate_limit_bump', key: 'rl:test', limit: 1, ttlSeconds: 60 }),
  ));
  const realNow = Date.now;
  try {
    const now = realNow();
    Date.now = () => now;
    assert.equal((await bump()).allowed, true);
    assert.equal((await bump()).allowed, false);
    Date.now = () => now + 61_000;
    assert.equal((await bump()).allowed, true);
  } finally {
    Date.now = realNow;
  }
});

test('rate limit refuses a corrupt counter instead of treating NaN as available quota', async () => {
  const storage = new MemoryStorage();
  await storage.put('ratelimit:rl:test', { count: Number.NaN, expiresAt: Date.now() + 60_000 });
  const coordinator = new AiQuotaCoordinator({ storage });
  const response = await coordinator.fetch(quotaRequest({ op: 'rate_limit_bump', key: 'rl:test', limit: 1, ttlSeconds: 60 }));
  assert.equal((await response.json()).allowed, false);
});

const STUDIO_SECRET = 'studio-test-secret';
const STUDIO_MODEL = 'fal-ai/bytedance/seedream/v4.5/text-to-image';
const STUDIO_ID = 'daily-2026-10-12';
const STUDIO_RAW_KEY = `ai/studio/raw/${STUDIO_ID}.png`;
const today = () => new Date().toISOString().slice(0, 10);

function studioEnv(storage = new MemoryStorage(), overrides = {}) {
  return aiEnv(new MemoryKv(), new AiQuotaCoordinator({ storage }), {
    STUDIO_SECRET,
    AI_IMAGES: new MemoryR2(),
    ...overrides,
  });
}

function studioFetch(env, method, path, { body, headers = {}, secret = STUDIO_SECRET } = {}) {
  return worker.fetch(
    new Request(`https://prismwalls.com${path}`, {
      method,
      headers: { ...(secret == null ? {} : { 'x-studio-secret': secret }), ...headers },
      body,
      ...(body instanceof ReadableStream ? { duplex: 'half' } : {}),
    }),
    env,
    { waitUntil() {} },
  );
}

function postStudioGeneration(env, extra = {}, options = {}) {
  return studioFetch(env, 'POST', '/api/ai/studio/generations', {
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      id: STUDIO_ID, prompt: 'A quiet mountain lake at dawn', model: STUDIO_MODEL, width: 1080, height: 1920, seed: 42,
      ...extra,
    }),
    ...options,
  });
}

test('studio routes are off without STUDIO_SECRET and need the exact secret header', async () => {
  const stats = {};
  const restore = mockFal({ stats });
  try {
    const disabled = await postStudioGeneration(studioEnv(new MemoryStorage(), { STUDIO_SECRET: undefined }));
    assert.equal(disabled.status, 503);
    assert.equal((await disabled.json()).error, 'service_disabled');

    const env = studioEnv();
    for (const secret of [null, '', 'wrong', `${STUDIO_SECRET}x`, STUDIO_SECRET.slice(0, -1)]) {
      const denied = await postStudioGeneration(env, {}, { secret });
      assert.equal(denied.status, 401, String(secret));
      assert.equal((await denied.json()).error, 'unauthorized');
    }
    assert.equal((await studioFetch(env, 'DELETE', `/api/ai/studio/assets/${STUDIO_RAW_KEY}`, { secret: 'x' })).status, 401);
    assert.equal(stats.fal ?? 0, 0);

    assert.equal((await postStudioGeneration(env)).status, 200);
  } finally {
    restore();
  }
});

test('studio generation-record route returns the owner fields only behind the studio secret', async () => {
  const generationId = 'gen_mlt7o22q_7a9688a037a47de6';
  const record = {
    generationId, userId: 'user-1', createdAt: '2026-02-19T08:40:39.977Z', prompt: 'private prompt',
    width: 1179, height: 2048, imageUrl: `https://prismwalls.com/api/ai/assets/ai/original/${generationId}.png`,
    watermarkedImageUrl: `https://prismwalls.com/api/ai/assets/ai/public/${generationId}.png`,
  };
  const env = aiEnv(new MemoryKv([[`ai:gen:${generationId}`, JSON.stringify(record)]]),
    new AiQuotaCoordinator({ storage: new MemoryStorage() }), { STUDIO_SECRET });
  const path = `/api/ai/studio/generation-records/${generationId}`;

  assert.equal((await studioFetch(env, 'GET', path, { secret: 'wrong' })).status, 401);
  assert.equal((await studioFetch(env, 'GET', path, { secret: null })).status, 401);
  const found = await studioFetch(env, 'GET', path);
  assert.equal(found.status, 200);
  const { prompt, ...owner } = record;
  assert.equal(prompt, 'private prompt');
  assert.deepEqual(await found.json(), owner);

  const missing = await studioFetch(env, 'GET', '/api/ai/studio/generation-records/gen_mqc4rojc_ebbaa0bef876eff2');
  assert.equal(missing.status, 404);
  assert.equal((await missing.json()).error, 'generation_not_found');
  assert.notEqual((await studioFetch(env, 'GET', '/api/ai/studio/generation-records/ai:gen:x')).status, 200);
});

test('studio generation-record route distinguishes corrupt records from expired records', async () => {
  const generationId = 'gen_mlt7o22q_7a9688a037a47de6';
  const path = `/api/ai/studio/generation-records/${generationId}`;
  const validRecord = {
    generationId,
    userId: 'user-1',
    createdAt: '2026-02-19T08:40:39.977Z',
    width: 1179,
    height: 2048,
    imageUrl: `https://prismwalls.com/api/ai/assets/ai/original/${generationId}.png`,
    watermarkedImageUrl: `https://prismwalls.com/api/ai/assets/ai/public/${generationId}.png`,
  };
  const records = [
    ['malformed JSON', '{'],
    ['empty stored value', ''],
    ['null JSON', 'null'],
    ['mismatched generation id', JSON.stringify({ generationId: 'gen_other_7a9688a037a47de6' })],
    ['incomplete record', JSON.stringify({ generationId, userId: 'user-1' })],
    ['empty owner id', JSON.stringify({ ...validRecord, userId: '' })],
    ['non-positive width', JSON.stringify({ ...validRecord, width: 0 })],
    ['wrong original role URL', JSON.stringify({ ...validRecord,
      imageUrl: validRecord.watermarkedImageUrl })],
  ];

  for (const [label, raw] of records) {
    const env = aiEnv(new MemoryKv([[`ai:gen:${generationId}`, raw]]),
      new AiQuotaCoordinator({ storage: new MemoryStorage() }), { STUDIO_SECRET });
    const invalid = await studioFetch(env, 'GET', path);
    assert.equal(invalid.status, 422, label);
    assert.equal((await invalid.json()).error, 'generation_record_invalid', label);
  }

  const missing = await studioFetch(aiEnv(new MemoryKv(),
    new AiQuotaCoordinator({ storage: new MemoryStorage() }), { STUDIO_SECRET }), 'GET', path);
  assert.equal(missing.status, 404);
  assert.equal((await missing.json()).error, 'generation_not_found');

  const unavailable = await studioFetch(aiEnv({ get: async () => { throw new Error('KV unavailable'); } },
    new AiQuotaCoordinator({ storage: new MemoryStorage() }), { STUDIO_SECRET }), 'GET', path);
  assert.equal(unavailable.status, 503);
  assert.equal((await unavailable.json()).error, 'generation_record_unavailable');
});

test('studio generation refuses bad bodies and unknown models before any provider call', async () => {
  const stats = {};
  const env = studioEnv();
  const restore = mockFal({ stats });
  try {
    const invalidJson = await studioFetch(env, 'POST', '/api/ai/studio/generations', { body: '{nope' });
    assert.equal(invalidJson.status, 400);
    assert.equal((await invalidJson.json()).error, 'invalid_json');

    const cases = {
      'short id': { id: 'abc' },
      'id with a slash': { id: 'daily/2026-10-12' },
      'missing prompt': { prompt: undefined },
      'blank prompt': { prompt: '   ' },
      'long prompt': { prompt: 'x'.repeat(2001) },
      'narrow width': { width: 511 },
      'tall height': { height: 4097 },
      'fraction width': { width: 1080.5 },
      'string height': { height: '1920' },
      'negative seed': { seed: -1 },
      'string seed': { seed: '42' },
      'consumer model': { model: 'fal-ai/flux/schnell' },
      'consumer-only Z-Image model': { model: 'fal-ai/z-image/turbo' },
      'prototype key model': { model: 'constructor' },
      'missing model': { model: undefined },
    };
    for (const [label, extra] of Object.entries(cases)) {
      const response = await postStudioGeneration(env, extra);
      assert.equal(response.status, 400, label);
      assert.equal((await response.json()).error, 'invalid_request', label);
    }
  } finally {
    restore();
  }
  assert.equal(stats.fal ?? 0, 0);
});

test('Studio rejects out-of-range dimensions and accepts requests at the literal bounds', async () => {
  const storage = new MemoryStorage();
  const env = studioEnv(storage);
  const stats = {};
  const restore = mockFal({ stats });
  try {
    const below = await postStudioGeneration(env, { id: 'edge-below-512', width: 511 });
    assert.equal(below.status, 400);
    const above = await postStudioGeneration(env, { id: 'edge-above-4096', height: 4097 });
    assert.equal(above.status, 400);
    const accepted = await postStudioGeneration(env, {
      id: 'edge-valid-512-4096', model: 'openai/gpt-image-2.5/sunburst/text-to-image', width: 512, height: 4096,
    });
    assert.equal(accepted.status, 200);
    const body = await accepted.json();
    assert.deepEqual({ width: body.width, height: body.height }, stats.falRequest.body.image_size);
  } finally {
    restore();
  }
  assert.equal(stats.fal, 1);
  assert.equal(await storage.get(`provider:studio:daily:${today()}`), 0.07);
});

test('Studio GPT rounding stays inside fal pixel, edge, aspect and alignment limits', async () => {
  for (const [width, height] of [[512, 512], [512, 1536], [512, 1552], [512, 4096], [4096, 512], [4096, 4096]]) {
    const stats = {};
    const restore = mockFal({ stats });
    try {
      const response = await postStudioGeneration(studioEnv(), {
        id: `gpt-edge-${width}-${height}`,
        model: 'openai/gpt-image-2.5/sunburst/text-to-image',
        width,
        height,
      });
      assert.equal(response.status, 200, `${width}x${height}`);
      const size = stats.falRequest.body.image_size;
      const pixels = size.width * size.height;
      assert.equal(size.width % 16, 0, `${width}x${height}: width alignment`);
      assert.equal(size.height % 16, 0, `${width}x${height}: height alignment`);
      assert.ok(Math.max(size.width, size.height) <= 3840, `${width}x${height}: max edge`);
      assert.ok(Math.max(size.width, size.height) / Math.min(size.width, size.height) <= 3,
        `${width}x${height}: max aspect`);
      assert.ok(pixels >= 655360 && pixels <= 8294400, `${width}x${height}: pixel range (${pixels})`);
    } finally {
      restore();
    }
  }
});

test('studio generation sends the prompt as given, stores the raw image and returns the contract', async () => {
  const storage = new MemoryStorage();
  const env = studioEnv(storage);
  const stats = {};
  const restore = mockFal({
    stats,
    contentType: 'image/jpeg',
    falPayload: { images: [{ url: 'https://fal.media/image.png', width: 1440, height: 2560 }], seed: 42 },
  });
  let body;
  try {
    const response = await postStudioGeneration(env);
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }

  assert.deepEqual(body, {
    id: STUDIO_ID,
    imageUrl: `https://prismwalls.com/api/ai/studio/assets/${STUDIO_RAW_KEY.replace('.png', '.jpg')}`,
    key: `ai/studio/raw/${STUDIO_ID}.jpg`,
    width: 1440,
    height: 2560,
    contentType: 'image/jpeg',
    bytes: 4096,
    model: STUDIO_MODEL,
    provider: 'fal',
    seed: 42,
    costUsd: 0.04,
  });
  assert.equal(stats.falRequest.url, `https://fal.run/${STUDIO_MODEL}`);
  const rawKey = `ai/studio/raw/${STUDIO_ID}.jpg`;
  const candidateRaw = await worker.fetch(new Request(`https://prismwalls.com/api/ai/assets/${rawKey}`), env, { waitUntil() {} });
  assert.equal(candidateRaw.status, 404, 'studio raw is not a public asset');
  assert.equal(stats.falRequest.authorization, 'Key test-key');
  assert.deepEqual(stats.falRequest.body, {
    prompt: 'A quiet mountain lake at dawn',
    image_size: { width: 1440, height: 2560 },
    seed: 42,
    num_images: 1,
    enable_safety_checker: true,
  });

  const stored = env.AI_IMAGES.objects.get(body.key);
  assert.equal(stored.bytes.length, 4096);
  assert.deepEqual(stored.httpMetadata, { contentType: 'image/jpeg', cacheControl: 'public, max-age=31536000, immutable' });
  const served = await studioFetch(env, 'GET', `/api/ai/studio/assets/${rawKey}`);
  assert.equal(served.status, 200);
  assert.equal(served.headers.get('content-type'), 'image/jpeg');

  assert.equal(await storage.get(`provider:studio:daily:${today()}`), 0.04);
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), undefined);
});

test('desktop studio originals require the studio secret for GET and HEAD', async () => {
  const id = 'desk_a1b2c3';
  const key = `ai/studio/raw/${id}.jpg`;
  const env = studioEnv();
  const restore = mockFal({ contentType: 'image/jpeg' });
  try {
    const response = await postStudioGeneration(env, { id });
    assert.equal(response.status, 200);
    const body = await response.json();
    assert.equal(body.imageUrl, `https://prismwalls.com/api/ai/studio/assets/${key}`);
    for (const method of ['GET', 'HEAD']) {
      const publicRead = await worker.fetch(new Request(`https://prismwalls.com/api/ai/assets/${key}`, { method }), env, { waitUntil() {} });
      assert.equal(publicRead.status, 404, `${method} must not expose a desktop original`);
      assert.equal(publicRead.headers.get('cache-control'), 'no-store');
    }
    assert.equal((await studioFetch(env, 'GET', `/api/ai/studio/assets/${key}`, { secret: null })).status, 401);
    const secureRead = await studioFetch(env, 'GET', `/api/ai/studio/assets/${key}`);
    assert.equal(secureRead.status, 200);
    assert.equal(secureRead.headers.get('cache-control'), 'no-store');
    assert.equal((await studioFetch(env, 'HEAD', `/api/ai/studio/assets/${key}`)).status, 200);
  } finally {
    restore();
  }
});

test('studio-secret original reads support KV storage without enabling studio raw storage', async () => {
  const key = 'ai/original/gen_owner1_aaaaaaaaaaaaaaa1.png';
  const bytes = new Uint8Array(2048).fill(9);
  const kv = new MemoryKv([[`ai:asset:${key}`, Buffer.from(bytes).toString('base64')]]);
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage: new MemoryStorage() }), { STUDIO_SECRET });
  for (const method of ['GET', 'HEAD']) {
    const path = `/api/ai/studio/assets/${key}`;
    assert.equal((await studioFetch(env, method, path, { secret: null })).status, 401);
    const response = await studioFetch(env, method, path);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.deepEqual(new Uint8Array(await response.arrayBuffer()), method === 'HEAD' ? new Uint8Array() : bytes);
  }
  assert.equal((await studioFetch(env, 'GET', '/api/ai/studio/assets/ai/studio/raw/missing.png')).status, 503);
});

test('original AI assets stay anonymous for shipped Pro clients; studio raw stays private', async () => {
  const generationId = 'gen_owner1_aaaaaaaaaaaaaaa1';
  const originalKey = `ai/original/${generationId}.png`;
  const publicKey = `ai/public/${generationId}.png`;
  const thumbKey = 'ai/studio/thumb_job-1.jpg';
  const styleKey = 'ai/studio/style-samples-1.png';
  const kv = new MemoryKv([['ai:firebase:jwks:v1', jwksCache], [`ai:gen:${generationId}`, JSON.stringify({
    generationId, userId: 'alice', createdAt: '2026-02-19T08:40:39.977Z',
  })]]);
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage: new MemoryStorage() }), {
    AI_IMAGES: new MemoryR2(),
    STUDIO_SECRET,
  });
  const bytes = new Uint8Array(2048).fill(9);
  await env.AI_IMAGES.put(originalKey, bytes, { httpMetadata: { contentType: 'image/png' } });
  await env.AI_IMAGES.put(publicKey, bytes, { httpMetadata: { contentType: 'image/png' } });
  await env.AI_IMAGES.put(thumbKey, bytes, { httpMetadata: { contentType: 'image/jpeg' } });
  await env.AI_IMAGES.put(styleKey, bytes, { httpMetadata: { contentType: 'image/png' } });
  await env.AI_IMAGES.put(STUDIO_RAW_KEY, bytes);

  const get = (key) => worker.fetch(new Request(`https://prismwalls.com/api/ai/assets/${key}`), env, { waitUntil() {} });

  // Shipped Pro clients load the original with a plain image request and no bearer token.
  const anonymous = await get(originalKey);
  assert.equal(anonymous.status, 200);
  assert.deepEqual(new Uint8Array(await anonymous.arrayBuffer()), bytes);
  assert.equal((await worker.fetch(new Request(`https://prismwalls.com/api/ai/assets/${originalKey}`, { method: 'HEAD' }),
    env, { waitUntil() {} })).status, 200);
  assert.equal((await get('ai/other/x.png')).status, 404);

  const studioOriginal = `/api/ai/studio/assets/${originalKey}`;
  assert.equal((await studioFetch(env, 'GET', studioOriginal, { secret: null })).status, 401);
  assert.equal((await studioFetch(env, 'GET', studioOriginal, { secret: 'wrong' })).status, 401);
  const trusted = await studioFetch(env, 'GET', studioOriginal);
  assert.equal(trusted.status, 200);
  assert.equal(trusted.headers.get('cache-control'), 'no-store');
  assert.deepEqual(new Uint8Array(await trusted.arrayBuffer()), bytes);
  assert.equal((await studioFetch(env, 'HEAD', studioOriginal)).status, 200);
  assert.equal((await studioFetch(env, 'GET', '/api/ai/studio/assets/ai/original/not-a-generation.png')).status, 404);
  assert.equal((await studioFetch(env, 'GET', '/api/ai/studio/assets/ai/public/gen.png')).status, 404);

  const published = await get(publicKey);
  assert.equal(published.status, 200);
  assert.match(published.headers.get('cache-control'), /public/);
  assert.equal((await get(thumbKey)).status, 200);
  assert.equal((await get(styleKey)).status, 200);
  const raw = await get(STUDIO_RAW_KEY);
  assert.equal(raw.status, 404);
  assert.equal(raw.headers.get('cache-control'), 'no-store');
});

test('studio generation with v5 lite sends no seed and falls back to the requested size', async () => {
  const env = studioEnv();
  const stats = {};
  const restore = mockFal({ stats });
  let body;
  try {
    const response = await postStudioGeneration(env, {
      model: 'fal-ai/bytedance/seedream/v5/lite/text-to-image', width: 944, height: 2048,
    });
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }
  assert.equal('seed' in stats.falRequest.body, false);
  assert.deepEqual(stats.falRequest.body.image_size, seedreamImageSize(944, 2048));
  assert.deepEqual({ width: body.width, height: body.height }, seedreamImageSize(944, 2048));
  assert.equal(body.seed, null);
});

test('GPT Image sizes are multiples of 16 inside the fal limits and keep the phone aspect', () => {
  assert.deepEqual(gptImageSize(1440, 3200), { width: 1440, height: 3200 });
  assert.deepEqual(gptImageSize(944, 2048), { width: 944, height: 2048 });
  assert.deepEqual(gptImageSize(3200, 1440), { width: 3200, height: 1440 });
  const inputs = [[1440, 3200], [1179, 2556], [512, 512], [4096, 4096], [512, 4096], [3000, 3000], [1081, 2401]];
  for (const [width, height] of inputs) {
    const size = gptImageSize(width, height);
    const label = `${width}x${height} -> ${size.width}x${size.height}`;
    assert.equal(size.width % 16, 0, label);
    assert.equal(size.height % 16, 0, label);
    assert.ok(Math.max(size.width, size.height) <= 3840, label);
    assert.ok(Math.max(size.width, size.height) / Math.min(size.width, size.height) <= 3.0001, label);
    const pixels = size.width * size.height;
    assert.ok(pixels >= 655360 && pixels <= 8294400, label);
  }
});

test('studio generation with GPT Image 2.5 sends high quality, no seed and the exact phone size', async () => {
  const env = studioEnv();
  const stats = {};
  const restore = mockFal({ stats });
  let body;
  try {
    const response = await postStudioGeneration(env, {
      model: 'openai/gpt-image-2.5/sunburst/text-to-image', width: 1440, height: 3200,
    });
    assert.equal(response.status, 200);
    body = await response.json();
  } finally {
    restore();
  }
  assert.equal(stats.falRequest.url, 'https://fal.run/openai/gpt-image-2.5/sunburst/text-to-image');
  assert.equal('seed' in stats.falRequest.body, false);
  assert.equal(stats.falRequest.body.quality, 'high');
  assert.deepEqual(stats.falRequest.body.image_size, { width: 1440, height: 3200 });
  assert.equal(body.costUsd, 0.07);
});

test('studio generation bills STUDIO_FAL_API_KEY when it is set and FAL_API_KEY when it is not', async () => {
  for (const [overrides, expected] of [[{ STUDIO_FAL_API_KEY: 'studio-key' }, 'Key studio-key'], [{}, 'Key test-key']]) {
    const stats = {};
    const restore = mockFal({ stats });
    try {
      const response = await postStudioGeneration(studioEnv(new MemoryStorage(), overrides));
      assert.equal(response.status, 200);
    } finally {
      restore();
    }
    assert.equal(stats.falRequest.authorization, expected);
  }
});

test('a repeated studio id replays success and a stale in-flight id never regenerates', async () => {
  const storage = new MemoryStorage();
  const env = studioEnv(storage);
  const stats = {};
  const restore = mockFal({ stats });
  const realNow = Date.now;
  try {
    const first = await postStudioGeneration(env);
    assert.equal(first.status, 200);
    const firstBody = await first.json();
    const replay = await postStudioGeneration(env, { prompt: 'a different prompt' });
    assert.equal(replay.status, 200);
    assert.deepEqual(await replay.json(), firstBody);
    assert.equal(stats.fal, 1);

    const coordinator = new AiQuotaCoordinator({ storage });
    await coordinator.fetch(quotaRequest({ op: 'studio_claim', id: 'daily-running' }));
    const busy = await postStudioGeneration(env, { id: 'daily-running' });
    assert.equal(busy.status, 409);
    assert.equal((await busy.json()).error, 'in_progress');
    assert.equal(stats.fal, 1);

    const now = realNow();
    Date.now = () => now + 6 * 60 * 1000;
    assert.equal((await postStudioGeneration(env, { id: 'daily-running' })).status, 409);
    assert.equal(stats.fal, 1);

    Date.now = () => now + 8 * 24 * 60 * 60 * 1000;
    assert.equal((await postStudioGeneration(env)).status, 200);
    assert.equal(stats.fal, 1);
  } finally {
    Date.now = realNow;
    restore();
  }
});

test('the studio budget is separate from consumer budgets and fails closed with no fal call', async () => {
  const storage = new MemoryStorage();
  await storage.put(`provider:fal:daily:${today()}`, 30);
  const env = studioEnv(storage, { STUDIO_DAILY_BUDGET_USD: '0.05' });
  const stats = {};
  const restore = mockFal({ stats });
  try {
    assert.equal((await postStudioGeneration(env)).status, 200);
    const exhausted = await postStudioGeneration(env, { id: 'daily-2026-10-13' });
    assert.equal(exhausted.status, 429);
    assert.equal((await exhausted.json()).error, 'budget_exhausted');

    const monthly = await postStudioGeneration(studioEnv(new MemoryStorage(), { STUDIO_MONTHLY_BUDGET_USD: '0.01' }));
    assert.equal(monthly.status, 429);
  } finally {
    restore();
  }
  assert.equal(stats.fal, 1);
  assert.equal(await storage.get(`provider:fal:daily:${today()}`), 30);
});

test('a dispatched fal failure consumes the reservation and replays without a second generation', async () => {
  const storage = new MemoryStorage();
  const env = studioEnv(storage, { STUDIO_DAILY_BUDGET_USD: '0.04' });
  const stats = {};
  const restoreFailing = mockFal({ providerStatus: 500, stats });
  try {
    const failed = await postStudioGeneration(env);
    assert.equal(failed.status, 502);
    const failedBody = await failed.json();
    assert.equal(failedBody.error, 'provider_error');
    const replay = await postStudioGeneration(env, { prompt: 'a different prompt' });
    assert.equal(replay.status, 502);
    assert.deepEqual(await replay.json(), failedBody);
  } finally {
    restoreFailing();
  }
  assert.equal(await storage.get(`provider:studio:daily:${today()}`), 0.04);
  assert.equal(env.AI_IMAGES.objects.size, 0);
  assert.equal(stats.fal, 1);
});

test('an ambiguous fal timeout is terminal and cannot be retried for the same id', async () => {
  const storage = new MemoryStorage();
  const env = studioEnv(storage, { STUDIO_DAILY_BUDGET_USD: '0.04' });
  const originalFetch = globalThis.fetch;
  let falCalls = 0;
  globalThis.fetch = async (input) => {
    if (String(input).startsWith('https://fal.run/')) {
      falCalls += 1;
      throw new Error('timeout');
    }
    throw new Error(`unexpected fetch ${String(input)}`);
  };
  try {
    const first = await postStudioGeneration(env);
    assert.equal(first.status, 502);
    const failure = await first.json();
    assert.equal(failure.error, 'provider_timeout');

    const replay = await postStudioGeneration(env, { prompt: 'a different prompt' });
    assert.equal(replay.status, 502);
    assert.deepEqual(await replay.json(), failure);
  } finally {
    globalThis.fetch = originalFetch;
  }

  assert.equal(falCalls, 1);
  assert.equal(await storage.get(`provider:studio:daily:${today()}`), 0.04);
});

test('a fal image-download failure is terminal after the provider has answered', async () => {
  const storage = new MemoryStorage();
  const env = studioEnv(storage, { STUDIO_DAILY_BUDGET_USD: '0.04' });
  const stats = {};
  const restore = mockFal({ imageStatus: 500, stats });
  try {
    const first = await postStudioGeneration(env);
    assert.equal(first.status, 502);
    const failure = await first.json();
    const replay = await postStudioGeneration(env);
    assert.equal(replay.status, 502);
    assert.deepEqual(await replay.json(), failure);
  } finally {
    restore();
  }

  assert.equal(stats.fal, 1);
  assert.equal(await storage.get(`provider:studio:daily:${today()}`), 0.04);
  assert.equal(env.AI_IMAGES.objects.size, 0);
});

test('an oversized fal image is rejected without storage or a second generation', async () => {
  const storage = new MemoryStorage();
  const env = studioEnv(storage, { STUDIO_DAILY_BUDGET_USD: '0.04' });
  const stats = {};
  const restore = mockFal({ imageSize: 15 * 1024 * 1024 + 1, stats });
  try {
    const first = await postStudioGeneration(env);
    assert.equal(first.status, 502);
    const failure = await first.json();
    const replay = await postStudioGeneration(env);
    assert.equal(replay.status, 502);
    assert.deepEqual(await replay.json(), failure);
  } finally {
    restore();
  }

  assert.equal(stats.fal, 1);
  assert.equal(await storage.get(`provider:studio:daily:${today()}`), 0.04);
  assert.equal(env.AI_IMAGES.objects.size, 0);
});

test('studio asset upload checks key, content type and size, then stores an image the asset route serves', async () => {
  const env = studioEnv();
  const put = (key, bytes, contentType) => studioFetch(env, 'PUT', `/api/ai/studio/assets/${key}`, {
    body: bytes,
    headers: contentType == null ? {} : { 'content-type': contentType },
  });
  const image = new Uint8Array(2048).fill(7);

  for (const key of [STUDIO_RAW_KEY, 'ai/public/x.png', 'ai/studio/x.gif', 'ai/studio/x', 'ai/studio/a.b.png']) {
    assert.equal((await put(key, image, 'image/png')).status, 400, key);
  }
  for (const contentType of ['image/png', 'text/plain', null]) {
    const response = await put('ai/studio/wall.jpg', image, contentType);
    assert.equal(response.status, 415, String(contentType));
    assert.equal((await response.json()).error, 'invalid_request');
  }
  assert.equal((await put('ai/studio/wall.png', new Uint8Array(1023), 'image/png')).status, 400);
  assert.equal((await put('ai/studio/wall.png', new Uint8Array(15 * 1024 * 1024 + 1), 'image/png')).status, 413);
  assert.equal(env.AI_IMAGES.objects.size, 0);

  const stored = await put('ai/studio/wall-2026-10-12.webp', image, 'image/webp');
  assert.equal(stored.status, 200);
  const body = await stored.json();
  assert.deepEqual(body, {
    key: 'ai/studio/wall-2026-10-12.webp',
    url: 'https://prismwalls.com/api/ai/assets/ai/studio/wall-2026-10-12.webp',
  });
  const served = await worker.fetch(new Request(body.url), env, { waitUntil() {} });
  assert.equal(served.status, 200);
  assert.equal(served.headers.get('content-type'), 'image/webp');
  assert.equal(served.headers.get('cache-control'), 'public, max-age=31536000, immutable');
  assert.deepEqual(new Uint8Array(await served.arrayBuffer()), image);
});

test('studio asset upload cancels a streamed body as soon as it exceeds the byte limit', async () => {
  const env = studioEnv();
  let cancelled = false;
  let chunksRead = 0;
  const body = new ReadableStream({
    pull(controller) {
      chunksRead += 1;
      if (chunksRead <= 3) {
        controller.enqueue(new Uint8Array(8 * 1024 * 1024));
      } else {
        controller.close();
      }
    },
    cancel() {
      cancelled = true;
    },
  }, { highWaterMark: 0 });
  const response = await studioFetch(env, 'PUT', '/api/ai/studio/assets/ai/studio/large.png', {
    body,
    headers: { 'content-type': 'image/png' },
  });

  assert.equal(response.status, 413, await response.clone().text());
  assert.equal(cancelled, true);
  assert.equal(chunksRead, 2);
  assert.equal(env.AI_IMAGES.objects.size, 0);
});

test('studio asset delete removes raw and uploaded keys and also succeeds for a missing key', async () => {
  const env = studioEnv();
  await env.AI_IMAGES.put(STUDIO_RAW_KEY, new Uint8Array(2048));
  await env.AI_IMAGES.put('ai/studio/wall.jpg', new Uint8Array(2048));
  const remove = (key) => studioFetch(env, 'DELETE', `/api/ai/studio/assets/${key}`);

  for (const key of [STUDIO_RAW_KEY, 'ai/studio/wall.jpg', 'ai/studio/missing.png']) {
    const response = await remove(key);
    assert.equal(response.status, 200, key);
    assert.deepEqual(await response.json(), { deleted: true });
  }
  assert.equal(env.AI_IMAGES.objects.size, 0);
  for (const key of ['ai/public/x.png', 'ai/original/x.png', 'ai/studio/raw/nested/x.png']) {
    assert.equal((await remove(key)).status, 400, key);
  }
});

const DUO_FIELDS = {format: 'duo-reveal', foldedPrompt: 'a tiny fox', revealedPrompt: 'a luminous forest village'};

function sizedPng(width, height) {
  const bytes = new Uint8Array(4096);
  const view = new DataView(bytes.buffer);
  view.setUint32(0, 0x89504e47);
  view.setUint32(4, 0x0d0a1a0a);
  view.setUint32(16, width);
  view.setUint32(20, height);
  return bytes;
}

test('Duo fields trim and validate whole normalized phrases without clipping composition', () => {
  assert.deepEqual(parseDuoPrompt({...DUO_FIELDS, foldedPrompt: '  fox  '}), {...DUO_FIELDS, foldedPrompt: 'fox'});
  for (const patch of [{foldedPrompt: ''}, {revealedPrompt: 'x'.repeat(161)}, {foldedPrompt: 5},
    {foldedPrompt: 'ＳＴＡＲ ＷＡＲＳ'}, {revealedPrompt: 'Mickey-Mouse'}, {revealedPrompt: 'Taylor\u200b Swift'}]) {
    assert.equal(parseDuoPrompt({...DUO_FIELDS, ...patch}), null);
  }
  const prompt = composeDuoPrompt({...DUO_FIELDS, revealedPrompt: 'r'.repeat(160)});
  assert.ok(prompt.length > 320);
  assert.ok(prompt.includes('r'.repeat(160)));
  assert.match(prompt, /2670x1878/);
  assert.match(prompt, /top quarter/);
  assert.equal(hasBannedDuoPhrase('a sonic wave'), false);
  assert.deepEqual(imageDimensions(sizedPng(2688, 1888)), {width: 2688, height: 1888});
});

test('Duo rejects invalid and unavailable renderer requests before provider calls', async () => {
  const kv = aiKv(20);
  const env = aiEnv(kv, new AiQuotaCoordinator({storage: new MemoryStorage()}));
  const stats = {};
  const restore = mockFal({stats});
  try {
    assert.equal((await postGeneration(env, DUO_FIELDS)).status, 503);
    for (const patch of [{format: 'wide'}, {foldedPrompt: ''}, {revealedPrompt: 'Pikachu'}]) {
      assert.equal((await postGeneration(env, {...DUO_FIELDS, ...patch})).status, 400);
    }
    assert.equal(stats.fal ?? 0, 0);
    assert.equal((await postStudioGeneration(studioEnv(), {prompt: 'ＭＩＣＫＥＹ MOUSE'})).status, 422);
    assert.equal(stats.fal ?? 0, 0);
  } finally { restore(); }
});

test('Duo exact normalization preserves structured metadata in response, record and variation', async () => {
  const kv = aiKv(10);
  const env = aiEnv(kv, new AiQuotaCoordinator({storage: new MemoryStorage()}), RENDER_ENV);
  const originalFetch = globalThis.fetch;
  const requests = [];
  const renders = [];
  globalThis.fetch = async (input, init) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.startsWith('https://fal.run/')) {
      requests.push(JSON.parse(init.body));
      return Response.json({images: [{url: 'https://fal.media/duo.png', width: 2688, height: 1888}]});
    }
    if (url === 'https://fal.media/duo.png') return new Response(sizedPng(2688, 1888), {headers: {'content-type': 'image/png'}});
    if (url.includes('/browser-rendering/screenshot')) {
      renders.push(JSON.parse(init.body));
      return new Response(sizedPng(2670, 1878), {headers: {'content-type': 'image/png'}});
    }
    throw new Error(`Unexpected mock URL ${url}`);
  };
  try {
    const response = await postGeneration(env, {...DUO_FIELDS, qualityTier: 'quality', targetSize: '2000x1408'});
    assert.equal(response.status, 200, await response.clone().text());
    const result = await response.json();
    assert.deepEqual([result.width, result.height], [2670, 1878]);
    for (const [key, value] of Object.entries(DUO_FIELDS)) assert.equal(result[key], value);
    assert.deepEqual(requests[0].image_size, {width: 2688, height: 1888});
    assert.ok(requests[0].prompt.includes(DUO_FIELDS.revealedPrompt));
    assert.ok(requests[0].prompt.length > 160);
    const record = JSON.parse(await kv.get(`ai:gen:${result.generationId}`));
    for (const [key, value] of Object.entries(DUO_FIELDS)) assert.equal(record[key], value);
    assert.match(renders[0].html, /display: none/);
    assert.equal(renders[0].viewport.width, 2670);
    const variation = await worker.fetch(new Request(`https://prismwalls.com/api/ai/generations/${result.generationId}/variations`, {
      method: 'POST', headers: {authorization: `Bearer ${await makeToken({sub: 'alice'})}`, 'content-type': 'application/json'},
      body: JSON.stringify({variationPrompt: 'more moonlight'}),
    }), env, {waitUntil() {}});
    assert.equal(variation.status, 200, await variation.clone().text());
    const changed = await variation.json();
    for (const [key, value] of Object.entries(DUO_FIELDS)) assert.equal(changed[key], value);
  } finally { globalThis.fetch = originalFetch; }
});

test('Duo paid staging and trial keep metadata, while small output fails without publishing', async () => {
  const originalFetch = globalThis.fetch;
  let small = false;
  let providers = 0;
  globalThis.fetch = async (input, init) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.startsWith('https://firestore.googleapis.com/')) return chargeDoc();
    if (url.startsWith('https://fal.run/')) {
      providers++;
      return Response.json({images: [{url: 'https://fal.media/duo-paid.png', width: 2670, height: 1878}]});
    }
    if (url === 'https://fal.media/duo-paid.png') return new Response(sizedPng(small ? 2000 : 2670, small ? 1408 : 1878),
      {headers: {'content-type': 'image/png'}});
    if (url.includes('/browser-rendering/screenshot')) return new Response(sizedPng(2670, 1878));
    throw new Error(`Unexpected mock URL ${url}`);
  };
  try {
    const paidKv = aiKv(10);
    const paid = aiEnv(paidKv, new AiQuotaCoordinator({storage: new MemoryStorage()}), {...RENDER_ENV, AI_REQUIRE_CHARGE: 'true'});
    assert.equal((await postGeneration(paid, DUO_FIELDS)).status, 402);
    const response = await postGeneration(paid, {...DUO_FIELDS, chargeTxId: TX_ID});
    assert.equal(response.status, 200, await response.clone().text());
    const result = await response.json();
    const pending = JSON.parse(await paidKv.get(`ai:charge-pending:${result.generationId}`));
    const saved = JSON.parse(await paidKv.get(`ai:gen:${result.generationId}`));
    for (const [key, value] of Object.entries(DUO_FIELDS)) {
      assert.equal(pending.record[key], value);
      assert.equal(saved[key], value);
      assert.equal(result[key], value);
    }
    const count = providers;
    assert.deepEqual(await (await postGeneration(paid, {...DUO_FIELDS, chargeTxId: TX_ID})).json(), result);
    assert.equal(providers, count);
    const trialKv = aiKv(10);
    const trial = aiEnv(trialKv, new AiQuotaCoordinator({storage: new MemoryStorage()}), RENDER_ENV);
    assert.equal((await postGeneration(trial, {...DUO_FIELDS, freeTrial: true, qualityTier: 'balanced'})).status, 400);
    const granted = await postGeneration(trial, {...DUO_FIELDS, freeTrial: true});
    assert.equal(granted.status, 200);
    assert.equal((await granted.json()).format, 'duo-reveal');
    small = true;
    const failedKv = aiKv(10);
    const failed = aiEnv(failedKv, new AiQuotaCoordinator({storage: new MemoryStorage()}), {...RENDER_ENV, AI_REQUIRE_CHARGE: 'true'});
    const failure = await postGeneration(failed, {...DUO_FIELDS, chargeTxId: TX_ID});
    assert.equal(failure.status, 502);
    assert.equal((await getChargeEvidence(failed, TX_ID)).body.status, 'failed');
  } finally { globalThis.fetch = originalFetch; }
});

const LEGACY_THUMB_ENV = { GH_USERNAME: 'codenameakshay2', GH_REPO_WALLS: 'prism-walls' };
const LEGACY_THUMB_UPSTREAM = 'https://raw.githubusercontent.com/codenameakshay2/prism-walls';
const LEGACY_JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01]);
const LEGACY_JPEG_ETAG = await computeWeakEtag(LEGACY_JPEG);
const LEGACY_IMAGE_HEADERS = {
  'accept-ranges': 'bytes',
  'cache-control': 'public, max-age=86400, stale-while-revalidate=604800',
  'content-length': String(LEGACY_JPEG.length),
  'content-type': 'image/jpeg',
  etag: LEGACY_JPEG_ETAG,
  'x-content-type-options': 'nosniff',
};

test('legacy thumbnails proxy walls repo thumbs and send none of the request or GitHub headers', async () => {
  await withLegacyUpstream(() => new Response(LEGACY_JPEG, { headers: {
    'content-type': 'image/jpeg',
    'set-cookie': 'gh=1',
    etag: '"abc"',
    'access-control-allow-origin': '*',
    'content-security-policy': "default-src 'none'",
    'x-github-request-id': 'request-1',
    'cache-control': 'max-age=300',
  } }), async (calls) => {
    const response = await legacyThumb('main/walls/thumb_wall%201.jpg', { headers: {
      authorization: 'Bearer secret',
      cookie: 'session=1',
      'cf-connecting-ip': '203.0.113.1',
      'x-forwarded-for': '203.0.113.1',
      referer: 'https://evil.example/',
      'user-agent': 'Prism/1.0',
    } });
    assert.equal(response.status, 200);
    assert.deepEqual(new Uint8Array(await response.arrayBuffer()), LEGACY_JPEG);
    assert.deepEqual(Object.fromEntries(response.headers), LEGACY_IMAGE_HEADERS);
    assert.equal(calls.length, 1);
    const [{ input, init }] = calls;
    assert.equal(input, `${LEGACY_THUMB_UPSTREAM}/main/walls/thumb_wall%201.jpg`);
    assert.equal(init.method, 'GET');
    assert.equal(init.redirect, 'manual');
    assert.equal(init.body, undefined);
    assert.ok(init.signal instanceof AbortSignal);
    assert.deepEqual([...new Headers(init.headers).keys()], ['accept']);
  });
});

test('legacy thumbnail HEAD answers with the GET status and headers and no body', async () => {
  await withLegacyUpstream(() => new Response(LEGACY_JPEG, { headers: { 'content-type': 'image/jpeg' } }), async (calls) => {
    const head = await legacyThumb('main/thumb_a.jpg', { method: 'HEAD' });
    assert.equal(head.status, 200);
    assert.equal(head.body, null);
    assert.deepEqual(Object.fromEntries(head.headers), LEGACY_IMAGE_HEADERS);
    assert.equal(calls[0].init.method, 'GET');

    const original = await legacyThumb('main/a.jpg', { method: 'HEAD' });
    assert.equal(original.status, 404);
    assert.equal(original.body, null);
    assert.equal(original.headers.get('cache-control'), 'no-store');
    assert.equal(calls.length, 1);
  });
});

test('legacy thumbnail paths reject traversal, separators, control characters, empty segments, queries and originals', async () => {
  await withLegacyUpstream(() => { throw new Error('must not fetch'); }, async (calls) => {
    for (const path of [
      '',
      'thumb_a.jpg',
      'main/',
      'main//thumb_a.jpg',
      'main/thumb_a.jpg/',
      'main/walls/',
      'main/a.jpg',
      'main/walls/wall-1.jpg',
      'main/thumb_',
      'main/Thumb_a.jpg',
      'main/thumb_dir/original.jpg',
      'main/walls/%2e%2e/%2e%2e/thumb_a.jpg',
      'main/..%2Fthumb_a.jpg',
      'main/walls%2Fthumb_a.jpg',
      'main/walls%5Cthumb_a.jpg',
      'main/thumb_a%00.jpg',
      'main/thumb_a%0A.jpg',
      'main/thumb_a%7F.jpg',
      'main/%252e%252e/thumb_a.jpg',
      'main/thumb_a%3F.jpg',
      'main/thumb_a%23.jpg',
      'main/thumb_a%E0%A4%A.jpg',
      'ma:in/thumb_a.jpg',
      'https:%2F%2Fevil.example/thumb_a.jpg',
      `main/thumb_${'a'.repeat(1100)}.jpg`,
      'main/thumb_a.jpg?raw=1',
      'main/thumb_a.jpg?url=https%3A%2F%2Fevil.example%2Fx.jpg',
    ]) {
      const response = await legacyThumb(path);
      assert.equal(response.status, 404, path);
      assert.equal(response.headers.get('cache-control'), 'no-store', path);
      assert.equal(response.headers.get('x-content-type-options'), 'nosniff', path);
    }
    for (const method of ['POST', 'PUT', 'DELETE']) {
      const response = await legacyThumb('main/thumb_a.jpg', { method });
      assert.equal(response.status, 405, method);
      assert.equal(response.headers.get('allow'), 'GET, HEAD', method);
      assert.equal(response.headers.get('cache-control'), 'no-store', method);
    }
    assert.equal(calls.length, 0);
  });
});

test('legacy thumbnails need a valid walls repo owner and name', async () => {
  await withLegacyUpstream(() => { throw new Error('must not fetch'); }, async (calls) => {
    for (const overrides of [
      { GH_USERNAME: undefined },
      { GH_REPO_WALLS: undefined },
      { GH_USERNAME: '  ' },
      { GH_REPO_WALLS: '' },
      { GH_USERNAME: 'evil.example/x' },
      { GH_REPO_WALLS: '..' },
      { GH_REPO_WALLS: 'walls/../x' },
    ]) {
      const response = await legacyThumb('main/thumb_a.jpg', {}, workerEnv({ ...LEGACY_THUMB_ENV, ...overrides }));
      assert.equal(response.status, 503, JSON.stringify(overrides));
      assert.equal(response.headers.get('cache-control'), 'no-store');
    }
    assert.equal(calls.length, 0);
  });
});

test('legacy thumbnails refuse upstream redirects, errors, non-images and oversized bodies', async () => {
  const redirectBody = trackedBody([LEGACY_JPEG], false);
  const declaredTooLarge = trackedBody([LEGACY_JPEG], false);
  const endless = { cancelled: false, pulls: 0 };
  endless.body = new ReadableStream({
    pull(controller) {
      endless.pulls += 1;
      controller.enqueue(new Uint8Array(1024 * 1024));
    },
    cancel() { endless.cancelled = true; },
  });
  const jpeg = { 'content-type': 'image/jpeg' };
  for (const [name, upstream, status] of [
    ['redirect', () => new Response(redirectBody.body, { status: 302, headers: { ...jpeg, location: 'https://evil.example/x.jpg' } }), 502],
    ['permanent redirect', () => new Response(null, { status: 301, headers: { location: 'https://evil.example/x.jpg' } }), 502],
    ['network error', () => Response.error(), 502],
    ['missing', () => new Response('Not Found', { status: 404, headers: { 'content-type': 'text/plain' } }), 404],
    ['server error', () => new Response('busy', { status: 503 }), 502],
    ['partial', () => new Response(LEGACY_JPEG, { status: 206, headers: jpeg }), 502],
    ['html', () => new Response('<html><script>alert(1)</script></html>', { headers: { 'content-type': 'text/html' } }), 502],
    ['svg', () => new Response('<svg xmlns="http://www.w3.org/2000/svg"/>', { headers: { 'content-type': 'image/svg+xml' } }), 502],
    ['html bytes typed as jpeg', () => new Response('<html></html>', { headers: jpeg }), 502],
    ['empty', () => new Response(new Uint8Array(), { headers: jpeg }), 502],
    ['declared too large', () => new Response(declaredTooLarge.body, {
      headers: { ...jpeg, 'content-length': String(4 * 1024 * 1024 + 1) },
    }), 502],
    ['streamed too large', () => new Response(endless.body, { headers: jpeg }), 502],
  ]) {
    await withLegacyUpstream(upstream, async (calls) => {
      const response = await legacyThumb('main/thumb_a.jpg');
      assert.equal(response.status, status, name);
      assert.equal(response.headers.get('cache-control'), 'no-store', name);
      assert.equal(response.headers.get('x-content-type-options'), 'nosniff', name);
      assert.equal(response.headers.get('location'), null, name);
      assert.doesNotMatch(await response.text(), /<html|<svg/, name);
      assert.equal(calls.length, 1, name);
    });
  }
  assert.equal(redirectBody.cancelled, true);
  assert.equal(declaredTooLarge.cancelled, true);
  assert.equal(endless.cancelled, true);
  assert.ok(endless.pulls <= 6, `read ${endless.pulls} MiB`);
});

test('legacy thumbnails serve the image type their bytes show', async () => {
  const png = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00]);
  const webp = new TextEncoder().encode('RIFF\u0000\u0000\u0000\u0000WEBPVP8 ');
  for (const [declared, bytes, type] of [
    ['application/octet-stream', png, 'image/png'],
    ['image/jpeg; charset=binary', webp, 'image/webp'],
    ['image/gif', new TextEncoder().encode('GIF89a....'), 'image/gif'],
  ]) {
    await withLegacyUpstream(() => new Response(bytes, { headers: { 'content-type': declared } }), async () => {
      const response = await legacyThumb('main/thumb_a.jpg');
      assert.equal(response.status, 200, declared);
      assert.equal(response.headers.get('content-type'), type, declared);
      assert.deepEqual(new Uint8Array(await response.arrayBuffer()), bytes);
    });
  }
});

test('legacy thumbnail fetches time out, abort GitHub and release the upstream body', async () => {
  const originalTimeout = AbortSignal.timeout;
  const timers = [];
  AbortSignal.timeout = (ms) => {
    const controller = new AbortController();
    timers.push({ ms, controller });
    return controller.signal;
  };
  const timeout = () => new DOMException('The operation was aborted due to timeout', 'TimeoutError');
  try {
    // GitHub sends headers, then the body stalls.
    const stalled = trackedBody([LEGACY_JPEG], false);
    let started;
    const fetched = new Promise((resolve) => { started = resolve; });
    await withLegacyUpstream(() => {
      started();
      return new Response(stalled.body, { headers: { 'content-type': 'image/jpeg' } });
    }, async (calls) => {
      const pending = legacyThumb('main/thumb_a.jpg');
      await Promise.race([fetched, pending]);
      await new Promise((resolve) => setImmediate(resolve));
      assert.equal(timers.length, 1);
      assert.equal(calls[0].init.signal, timers[0].controller.signal);
      timers[0].controller.abort(timeout());
      const response = await pending;
      assert.equal(response.status, 504);
      assert.equal(response.headers.get('cache-control'), 'no-store');
      assert.equal(stalled.cancelled, true);
    });

    // GitHub never answers.
    await withLegacyUpstream((_input, init) => new Promise((_resolve, reject) => {
      init.signal.addEventListener('abort', () => reject(init.signal.reason));
      setImmediate(() => timers.at(-1).controller.abort(timeout()));
    }), async () => {
      const response = await legacyThumb('main/thumb_a.jpg');
      assert.equal(response.status, 504);
      assert.equal(response.headers.get('cache-control'), 'no-store');
    });
    assert.equal(timers.length, 2);
    assert.ok(timers.every(({ ms }) => ms > 0 && ms <= 10_000), JSON.stringify(timers.map(({ ms }) => ms)));
  } finally {
    AbortSignal.timeout = originalTimeout;
  }
});

test('legacy thumbnails are edge cached for one day per repo path and served with fresh headers', async () => {
  const cache = new MemoryCache();
  const hadCaches = 'caches' in globalThis;
  const originalCaches = globalThis.caches;
  globalThis.caches = { default: cache };
  const waits = [];
  const ctx = { waitUntil(promise) { waits.push(promise); } };
  try {
    await withLegacyUpstream((input) => input.endsWith('/thumb_missing.jpg')
      ? new Response('Not Found', { status: 404 })
      : new Response(LEGACY_JPEG, { headers: { 'content-type': 'image/jpeg', 'set-cookie': 'gh=1' } }), async (calls) => {
      const first = await legacyThumb('main/thumb_a.jpg', {}, workerEnv(LEGACY_THUMB_ENV), ctx);
      assert.equal(first.status, 200);
      await Promise.all(waits);
      assert.equal(cache.entries.size, 1);
      const [stored] = cache.entries.values();
      assert.deepEqual(Object.fromEntries(new Headers(stored.headers)), LEGACY_IMAGE_HEADERS);

      for (const init of [{}, { method: 'HEAD' }, { headers: { cookie: 'session=2', authorization: 'Bearer secret' } }]) {
        const hit = await worker.fetch(
          new Request('https://www.prismwalls.com/api/legacy-thumbs/main/thumb_a.jpg', init),
          workerEnv(LEGACY_THUMB_ENV),
          ctx,
        );
        assert.equal(hit.status, 200);
        assert.deepEqual(Object.fromEntries(hit.headers), LEGACY_IMAGE_HEADERS);
        if (init.method === 'HEAD') {
          assert.equal(hit.body, null);
        } else {
          assert.deepEqual(new Uint8Array(await hit.arrayBuffer()), LEGACY_JPEG);
        }
      }
      assert.equal(calls.length, 1);

      // Another repo is another entry, and misses are never stored.
      await legacyThumb('main/thumb_a.jpg', {}, workerEnv({ ...LEGACY_THUMB_ENV, GH_REPO_WALLS: 'other-walls' }), ctx);
      const missing = await legacyThumb('main/thumb_missing.jpg', {}, workerEnv(LEGACY_THUMB_ENV), ctx);
      await Promise.all(waits);
      assert.equal(missing.status, 404);
      assert.equal(calls.length, 3);
      assert.equal(cache.entries.size, 2);
    });
  } finally {
    if (hadCaches) globalThis.caches = originalCaches;
    else delete globalThis.caches;
  }
});

function legacyThumb(path, init = {}, env = workerEnv(LEGACY_THUMB_ENV), ctx = { waitUntil() {} }) {
  return worker.fetch(new Request(`https://prismwalls.com/api/legacy-thumbs/${path}`, init), env, ctx);
}

async function withLegacyUpstream(respond, run) {
  const originalFetch = globalThis.fetch;
  const calls = [];
  globalThis.fetch = async (input, init = {}) => {
    calls.push({ input, init });
    return respond(input, init);
  };
  try {
    return await run(calls);
  } finally {
    globalThis.fetch = originalFetch;
  }
}

function trackedBody(chunks, close = true) {
  const tracked = { cancelled: false };
  tracked.body = new ReadableStream({
    start(controller) {
      for (const chunk of chunks) controller.enqueue(chunk);
      if (close) controller.close();
    },
    cancel() { tracked.cancelled = true; },
  });
  return tracked;
}

async function makeToken(overrides = {}) {
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: 'RS256', kid: publicJwk.kid };
  const claims = {
    aud: projectId,
    iss: `https://securetoken.google.com/${projectId}`,
    sub: 'user-1',
    iat: now,
    exp: now + 3600,
    auth_time: now,
    firebase: { sign_in_provider: 'google.com' },
    ...overrides,
  };
  const unsigned = `${base64Url(JSON.stringify(header))}.${base64Url(JSON.stringify(claims))}`;
  const signature = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    privateKey,
    new TextEncoder().encode(unsigned),
  );
  return `${unsigned}.${Buffer.from(signature).toString('base64url')}`;
}

function base64Url(value) {
  return Buffer.from(value).toString('base64url');
}

function authEnv() {
  return {
    FIREBASE_PROJECT_ID: projectId,
    AI_STATE_KV: new MemoryKv([['ai:firebase:jwks:v1', jwksCache]]),
  };
}

function workerEnv(overrides = {}) {
  const kv = overrides.AI_STATE_KV ?? new MemoryKv();
  return {
    LINKS_KV: new MemoryKv(),
    AI_STATE_KV: kv,
    AI_QUOTA_DO: {
      idFromName: () => 'quota-object',
      get: () => ({ fetch: async () => { throw new Error('unexpected quota/provider call'); } }),
    },
    FIREBASE_PROJECT_ID: projectId,
    ...overrides,
  };
}

function quotaRequest(body) {
  return new Request('https://quota.internal/rpc', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(body),
  });
}

async function responseJson(response) {
  assert.equal(response.status, 200);
  return response.json();
}

class MemoryKv {
  #values;

  constructor(entries = []) {
    this.#values = new Map(entries);
  }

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

class MemoryR2 {
  objects = new Map();

  async put(key, value, options = {}) {
    this.objects.set(key, { bytes: new Uint8Array(value), httpMetadata: options.httpMetadata });
  }

  async get(key) {
    const object = this.objects.get(key);
    return object == null ? null : {
      body: object.bytes,
      httpMetadata: object.httpMetadata,
      arrayBuffer: async () => object.bytes.slice().buffer,
    };
  }

  async delete(key) {
    this.objects.delete(key);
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

test('a Prism wall short link with d=1 redirects desktop browsers to the desktop wall page without a read', async () => {
  const links = new MemoryKv([storedLink('AbCdEfGh', 'share', '/share?id=W1&source=prism&provider=Prism', {
    title: 'W1 - Prism', description: 'Desktop test', image_source_url: '', provider: 'Prism', wall_id: 'W1',
  })]);
  const env = workerEnv({ LINKS_KV: links, PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism', APP_STORE_URL: 'https://apps.apple.com/app/id6670200846' });
  const realFetch = globalThis.fetch;
  let fetches = 0;
  globalThis.fetch = async () => {
    fetches += 1;
    throw new Error('the desktop redirect must not read Firestore');
  };
  let response;
  try {
    response = await getShare(DESKTOP_UA, '/l/AbCdEfGh?d=1', env);
  } finally {
    globalThis.fetch = realFetch;
  }
  assert.equal(response.status, 302);
  assert.equal(response.headers.get('location'), '/wallpaper/W1?view=desktop');
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.equal(fetches, 0);
});

test('desktop short-link redirects require a safe Prism wall id and do not write KV', async () => {
  const cases = [
    { code: 'AbCdEfGm', type: 'share', path: '/share?id=wall-1_x&source=prism', expected: '/wallpaper/wall-1_x?view=desktop' },
    { code: 'AbCdEfGn', type: 'share', path: '/share?id=wall%2Fone&source=prism', expected: null },
    { code: 'AbCdEfGo', type: 'share', path: '/share?id=abc123&source=wallhaven', expected: null },
    { code: 'AbCdEfGp', type: 'setup', path: '/setup/desk', expected: null },
  ];
  const links = new MemoryKv(cases.map(({ code, type, path }) => storedLink(code, type, path, {
    title: `${code} - Prism`, description: 'Desktop test', image_source_url: '', provider: 'Prism', wall_id: 'W1',
  })));
  let writes = 0;
  const put = links.put.bind(links);
  links.put = async (...args) => { writes += 1; return put(...args); };
  const env = workerEnv({
    LINKS_KV: links,
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
  });
  const realFetch = globalThis.fetch;
  let fetches = 0;
  globalThis.fetch = async () => {
    fetches += 1;
    throw new Error('short-link desktop routing must not fetch');
  };
  try {
    for (const { code, expected } of cases) {
      const response = await getShare(DESKTOP_UA, `/l/${code}?d=1`, env);
      if (expected != null) {
        assert.equal(response.status, 302, code);
        assert.equal(response.headers.get('location'), expected, code);
        assert.equal(response.headers.get('cache-control'), 'no-store', code);
      } else {
        assert.equal(response.status, 200, code);
        assert.equal(response.headers.get('location'), null, code);
        assert.match(response.headers.get('content-type'), /text\/html/, code);
      }
    }
  } finally {
    globalThis.fetch = realFetch;
  }
  assert.equal(fetches, 0);
  assert.equal(writes, 0);
});

test('the legacy /l?code alias keeps rejecting non-UTM query keys such as d=1', async () => {
  const links = new MemoryKv([storedLink('AbCdEfGl', 'share', '/share?id=W1&source=prism', {
    title: 'W1 - Prism', description: 'Desktop test', image_source_url: '', provider: 'Prism', wall_id: 'W1',
  })]);
  const env = workerEnv({ LINKS_KV: links, PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism', APP_STORE_URL: 'https://apps.apple.com/app/id6670200846' });
  const response = await getShare(DESKTOP_UA, '/l?code=AbCdEfGl&d=1', env);
  assert.equal(response.status, 400);
  assert.equal(response.headers.get('location'), null);
  assert.match(response.headers.get('content-type'), /text\/html/);
});

test('a Prism wall short link without d=1 keeps the landing page', async () => {
  const links = new MemoryKv([storedLink('AbCdEfGi', 'share', '/share?id=W1&source=prism&provider=Prism', {
    title: 'W1 - Prism', description: 'Desktop test', image_source_url: '', provider: 'Prism', wall_id: 'W1',
  })]);
  const env = workerEnv({ LINKS_KV: links, PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism', APP_STORE_URL: 'https://apps.apple.com/app/id6670200846' });
  for (const path of ['/l/AbCdEfGi', '/l/AbCdEfGi?d=0']) {
    const response = await getShare(DESKTOP_UA, path, env);
    assert.equal(response.status, 200, path);
    assert.equal(response.headers.get('location'), null, path);
    assert.match(response.headers.get('content-type'), /text\/html/);
  }
});

test('a Wallhaven short link with d=1 keeps the landing page', async () => {
  const links = new MemoryKv([storedLink('AbCdEfGj', 'share', '/share?id=abc123&source=wallhaven&provider=Wallhaven', {
    title: 'abc123 - Wallhaven', description: 'Test', image_source_url: '', provider: 'Wallhaven', wall_id: 'abc123',
  })]);
  const env = workerEnv({ LINKS_KV: links, PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism', APP_STORE_URL: 'https://apps.apple.com/app/id6670200846' });
  const response = await getShare(DESKTOP_UA, '/l/AbCdEfGj?d=1', env);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('location'), null);
});

test('a crawler with d=1 still gets the preview HTML, not a redirect', async () => {
  const links = new MemoryKv([storedLink('AbCdEfGk', 'share', '/share?id=W1&source=prism&provider=Prism', {
    title: 'W1 - Prism', description: 'Desktop test', image_source_url: '', provider: 'Prism', wall_id: 'W1',
  })]);
  const env = workerEnv({ LINKS_KV: links, PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism', APP_STORE_URL: 'https://apps.apple.com/app/id6670200846' });
  const response = await getShare('facebookexternalhit/1.1', '/l/AbCdEfGk?d=1', env);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('location'), null);
  assert.match(await response.text(), /og:title/);
});

test('an unknown short code with d=1 is still a 404 unavailable page', async () => {
  const env = workerEnv({
    PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
    APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
  });
  const response = await getShare(DESKTOP_UA, '/l/ZzZzZzZz?d=1', env);
  assert.equal(response.status, 404);
  assert.equal(response.headers.get('location'), null);
  assert.match(await response.text(), /This link is no longer available/);
});

class MemoryCache {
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

test('association files emit static ETag, Cache-Control with SWR, Content-Length, and 304 Not Modified', async () => {
  for (const path of ['/.well-known/assetlinks.json', '/.well-known/apple-app-site-association', '/apple-app-site-association']) {
    const response = await worker.fetch(new Request(`https://prismwalls.com${path}`), workerEnv(), { waitUntil() {} });
    assert.equal(response.status, 200, path);
    assert.equal(response.headers.get('cache-control'), 'public, max-age=3600, stale-while-revalidate=86400', path);
    const etag = response.headers.get('etag');
    assert.match(etag ?? '', /^W\/"[a-f0-9]{16}"$/, path);
    const body = await response.text();
    assert.equal(Number(response.headers.get('content-length')), Buffer.byteLength(body), path);

    const notModified = await worker.fetch(
      new Request(`https://prismwalls.com${path}`, { headers: { 'if-none-match': etag } }),
      workerEnv(),
      { waitUntil() {} },
    );
    assert.equal(notModified.status, 304, path);
    assert.equal(await notModified.text(), '', path);
    assert.equal(notModified.headers.get('etag'), etag, path);
    assert.equal(notModified.headers.get('cache-control'), 'public, max-age=3600, stale-while-revalidate=86400', path);
  }
});

test('legacy thumbnails honor If-None-Match with 304 on cold miss and edge-cache hit', async () => {
  const cache = new MemoryCache();
  const hadCaches = 'caches' in globalThis;
  const originalCaches = globalThis.caches;
  globalThis.caches = { default: cache };
  const waits = [];
  const ctx = { waitUntil(promise) { waits.push(promise); } };
  try {
    await withLegacyUpstream(() => new Response(LEGACY_JPEG, { headers: { 'content-type': 'image/jpeg', etag: '"upstream-ignored"' } }), async (calls) => {
      const cold304 = await legacyThumb('main/thumb_a.jpg', { headers: { 'if-none-match': LEGACY_JPEG_ETAG } }, workerEnv(LEGACY_THUMB_ENV), ctx);
      assert.equal(cold304.status, 304);
      assert.equal(cold304.headers.get('etag'), LEGACY_JPEG_ETAG);
      assert.equal(cold304.headers.get('cache-control'), 'public, max-age=86400, stale-while-revalidate=604800');
      assert.equal(await cold304.text(), '');
      await Promise.all(waits);

      const cached304 = await legacyThumb('main/thumb_a.jpg', { headers: { 'if-none-match': LEGACY_JPEG_ETAG } }, workerEnv(LEGACY_THUMB_ENV), ctx);
      assert.equal(cached304.status, 304);
      assert.equal(cached304.headers.get('etag'), LEGACY_JPEG_ETAG);
      assert.equal(calls.length, 1, 'cached 304 must not re-fetch upstream');
    });
  } finally {
    if (hadCaches) globalThis.caches = originalCaches;
    else delete globalThis.caches;
  }
});

test('AI assets use caches.default, R2 httpEtag/size for Content-Length and 304, and KV fallback ETag/304', async () => {
  const cache = new MemoryCache();
  const hadCaches = 'caches' in globalThis;
  const originalCaches = globalThis.caches;
  globalThis.caches = { default: cache };
  const waits = [];
  const ctx = { waitUntil(promise) { waits.push(promise); } };
  try {
    const bytes = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4]);
    let r2Gets = 0;
    const r2 = {
      async get(key) {
        r2Gets += 1;
        if (key !== 'ai/public/gen_cache_1.png') return null;
        return {
          body: bytes,
          size: bytes.byteLength,
          httpEtag: '"r2-etag-1"',
          httpMetadata: { contentType: 'image/png', cacheControl: 'public, max-age=31536000, immutable' },
        };
      },
      async delete() {},
    };
    const r2Env = workerEnv({ AI_IMAGES: r2 });
    const url = 'https://prismwalls.com/api/ai/assets/ai/public/gen_cache_1.png';

    const first = await worker.fetch(new Request(url), r2Env, ctx);
    assert.equal(first.status, 200);
    assert.equal(first.headers.get('etag'), '"r2-etag-1"');
    assert.equal(first.headers.get('content-length'), String(bytes.byteLength));
    assert.deepEqual(new Uint8Array(await first.arrayBuffer()), bytes);
    await Promise.all(waits.splice(0));
    assert.equal(r2Gets, 1);

    const cachedHit = await worker.fetch(new Request(url), r2Env, ctx);
    assert.equal(cachedHit.status, 200);
    assert.equal(cachedHit.headers.get('etag'), '"r2-etag-1"');
    assert.equal(cachedHit.headers.get('content-length'), String(bytes.byteLength));
    assert.deepEqual(new Uint8Array(await cachedHit.arrayBuffer()), bytes);
    assert.equal(r2Gets, 1, 'second read should hit caches.default');

    const revalidated = await worker.fetch(new Request(url, { headers: { 'if-none-match': '"r2-etag-1"' } }), r2Env, ctx);
    assert.equal(revalidated.status, 304);
    assert.equal(revalidated.headers.get('etag'), '"r2-etag-1"');
    assert.equal(await revalidated.text(), '');
    assert.equal(r2Gets, 1);

    // KV fallback also emits ETag, Content-Length, edge-caches, and returns 304.
    const kvKey = 'ai/public/gen_kv_1.png';
    const kv = new MemoryKv([[`ai:asset:${kvKey}`, Buffer.from(bytes).toString('base64')]]);
    const kvEnv = workerEnv({ AI_STATE_KV: kv, AI_IMAGES: undefined });
    const kvUrl = `https://prismwalls.com/api/ai/assets/${kvKey}`;
    const kvFirst = await worker.fetch(new Request(kvUrl), kvEnv, ctx);
    assert.equal(kvFirst.status, 200);
    const kvEtag = kvFirst.headers.get('etag');
    assert.match(kvEtag ?? '', /^W\/"[a-f0-9]{24}"$/);
    assert.equal(kvFirst.headers.get('content-length'), String(bytes.byteLength));
    await kvFirst.arrayBuffer();
    await Promise.all(waits.splice(0));

    const kv304 = await worker.fetch(new Request(kvUrl, { headers: { 'if-none-match': kvEtag } }), kvEnv, ctx);
    assert.equal(kv304.status, 304);
    assert.equal(kv304.headers.get('etag'), kvEtag);
  } finally {
    if (hadCaches) globalThis.caches = originalCaches;
    else delete globalThis.caches;
  }
});

test('short link details, crawler previews and OG images support Cache-Control, ETag/304, Content-Length and edge cache', async () => {
  const cache = new MemoryCache();
  const hadCaches = 'caches' in globalThis;
  const originalCaches = globalThis.caches;
  globalThis.caches = { default: cache };
  const waits = [];
  const ctx = { waitUntil(promise) { waits.push(promise); } };
  try {
    const code = 'AbCdEfGm';
    const jpegBytes = new Uint8Array([0xff, 0xd8, 0xff, 0xd9]);
    let ogR2Gets = 0;
    const ogR2 = {
      async get(key) {
        ogR2Gets += 1;
        if (key !== `${code}-v2.jpg`) return null;
        return {
          body: jpegBytes,
          size: jpegBytes.byteLength,
          httpEtag: '"og-v2-etag"',
          httpMetadata: { contentType: 'image/jpeg', cacheControl: 'public, max-age=31536000, immutable' },
        };
      },
    };
    const links = new MemoryKv([storedLink(code, 'share', '/share?id=W1&source=prism&provider=Prism', {
      title: 'Sunset - Prism', description: 'Nice wall', image_source_url: '', provider: 'Prism', wall_id: 'W1',
    }, { version: 2, og_storage: 'r2', og_image_path: `/og/${code}.jpg` })]);
    const env = workerEnv({
      LINKS_KV: links,
      OG_IMAGES: ogR2,
      PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
      APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
    });

    // Settled GET /api/links/:code
    const details = await worker.fetch(new Request(`https://prismwalls.com/api/links/${code}`), env, ctx);
    assert.equal(details.status, 200);
    assert.equal(details.headers.get('cache-control'), 'public, max-age=300');
    const detailsEtag = details.headers.get('etag');
    assert.match(detailsEtag ?? '', /^W\/"[a-f0-9]{24}"$/);
    const detailsText = await details.text();
    assert.equal(Number(details.headers.get('content-length')), Buffer.byteLength(detailsText));
    const details304 = await worker.fetch(
      new Request(`https://prismwalls.com/api/links/${code}`, { headers: { 'if-none-match': detailsEtag } }),
      env,
      ctx,
    );
    assert.equal(details304.status, 304);
    assert.equal(await details304.text(), '');

    // Crawler preview HTML
    const crawler = await worker.fetch(
      new Request(`https://prismwalls.com/l/${code}`, { headers: { 'user-agent': 'Twitterbot/1.0' } }),
      env,
      ctx,
    );
    assert.equal(crawler.status, 200);
    assert.equal(crawler.headers.get('cache-control'), 'public, max-age=300');
    assert.equal(crawler.headers.get('vary'), 'User-Agent');
    const crawlerEtag = crawler.headers.get('etag');
    assert.match(crawlerEtag ?? '', /^W\/"[a-f0-9]{24}"$/);
    const crawlerHtml = await crawler.text();
    assert.equal(Number(crawler.headers.get('content-length')), Buffer.byteLength(crawlerHtml));
    const crawler304 = await worker.fetch(
      new Request(`https://prismwalls.com/l/${code}`, { headers: { 'user-agent': 'Twitterbot/1.0', 'if-none-match': crawlerEtag } }),
      env,
      ctx,
    );
    assert.equal(crawler304.status, 304);
    assert.equal(crawler304.headers.get('vary'), 'User-Agent');
    assert.equal(await crawler304.text(), '');

    // Human landing keeps private, no-store
    const human = await worker.fetch(
      new Request(`https://prismwalls.com/l/${code}`, { headers: { 'user-agent': ANDROID_UA } }),
      env,
      ctx,
    );
    assert.equal(human.status, 200);
    assert.equal(human.headers.get('cache-control'), 'private, no-store, max-age=0');

    // /og/:code.jpg uses caches.default + ETag + Content-Length + 304
    const ogFirst = await worker.fetch(new Request(`https://prismwalls.com/og/${code}.jpg`), env, ctx);
    assert.equal(ogFirst.status, 200);
    assert.equal(ogFirst.headers.get('etag'), '"og-v2-etag"');
    assert.equal(ogFirst.headers.get('content-length'), String(jpegBytes.byteLength));
    assert.deepEqual(new Uint8Array(await ogFirst.arrayBuffer()), jpegBytes);
    await Promise.all(waits.splice(0));
    assert.equal(ogR2Gets, 1);

    const ogCached = await worker.fetch(new Request(`https://prismwalls.com/og/${code}.jpg`), env, ctx);
    assert.equal(ogCached.status, 200);
    assert.equal(ogR2Gets, 1, 'second /og request should hit caches.default');
    await ogCached.arrayBuffer();

    const og304 = await worker.fetch(
      new Request(`https://prismwalls.com/og/${code}.jpg`, { headers: { 'if-none-match': '"og-v2-etag"' } }),
      env,
      ctx,
    );
    assert.equal(og304.status, 304);
    assert.equal(og304.headers.get('etag'), '"og-v2-etag"');
    assert.equal(await og304.text(), '');
    assert.equal(ogR2Gets, 1);
  } finally {
    if (hadCaches) globalThis.caches = originalCaches;
    else delete globalThis.caches;
  }
});

test('Firestore fetch guard blocks both the global and US REST hosts', async () => {
  for (const origin of ['https://firestore.googleapis.com', FIRESTORE_ORIGIN]) {
    const response = await fetch(`${origin}/v1/projects/${projectId}/databases/(default)/documents/webWalls/W1`);
    assert.equal(response.status, 503);
  }
});

test('GPT Image 2.5 and Seedream v5 lite request JPEG output and keep existing R2 asset key paths', async () => {
  for (const [tier, expectedModel] of [
    ['quality', 'openai/gpt-image-2.5/sunburst/text-to-image'],
    ['balanced', 'fal-ai/bytedance/seedream/v5/lite/text-to-image'],
  ]) {
    const stats = {};
    const env = aiEnv(aiKv(5), new AiQuotaCoordinator({ storage: new MemoryStorage() }), {
      AI_IMAGES: new MemoryR2(),
    });
    const restore = mockFal({ stats, contentType: 'image/jpeg' });
    try {
      const response = await postGeneration(env, { qualityTier: tier, targetSize: '1080x1920' });
      assert.equal(response.status, 200, tier);
      const body = await response.json();
      assert.equal(stats.falRequest.url, `https://fal.run/${expectedModel}`);
      assert.equal(stats.falRequest.body.output_format, 'jpeg', `${expectedModel} must request jpeg`);
      assert.equal(body.imageUrls.imageUrl, `https://prismwalls.com/api/ai/assets/ai/original/${body.generationId}.png`);
      assert.equal(body.imageUrls.watermarkedImageUrl, `https://prismwalls.com/api/ai/assets/ai/public/${body.generationId}.png`);
      assert.equal(body.imageUrls.thumbnailUrl, `https://prismwalls.com/api/ai/assets/ai/thumb/${body.generationId}.jpg`);
      const storedOriginal = env.AI_IMAGES.objects.get(`ai/original/${body.generationId}.png`);
      assert.equal(storedOriginal?.httpMetadata?.contentType, 'image/jpeg');
    } finally {
      restore();
    }
  }
});

test('Browser Rendering watermark uses JPEG Q90, thumbnail uses JPEG Q82 and serves immutable ai/thumb/*', async () => {
  assert.deepEqual(thumbnailDimensions(1080, 1920), { width: 288, height: 512 });
  assert.deepEqual(thumbnailDimensions(1440, 3200), { width: 230, height: 512 });
  assert.deepEqual(thumbnailDimensions(2670, 1878), { width: 409, height: 288 });

  const jpegHeader = new Uint8Array(2048);
  jpegHeader.set([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46]);
  const thumbJpeg = new Uint8Array(600);
  thumbJpeg.set([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46]);

  const kv = aiKv(5);
  const r2 = new MemoryR2();
  const env = aiEnv(kv, new AiQuotaCoordinator({ storage: new MemoryStorage() }), {
    AI_IMAGES: r2,
    BROWSER_RENDERING_ACCOUNT_ID: 'acc-1',
    BROWSER_RENDERING_API_TOKEN: 'tok-1',
  });
  const screenshotBodies = [];
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (input, init) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.startsWith('https://fal.run/')) {
      return Response.json({ images: [{ url: 'https://fal.media/out.jpg', width: 1080, height: 1920 }] });
    }
    if (url === 'https://fal.media/out.jpg') {
      return new Response(jpegHeader, { headers: { 'content-type': 'image/jpeg' } });
    }
    if (url.includes('/browser-rendering/screenshot')) {
      const parsed = JSON.parse(init.body);
      screenshotBodies.push(parsed);
      const isThumb = parsed.viewport.width === 288 && parsed.viewport.height === 512;
      return new Response(isThumb ? thumbJpeg : jpegHeader, { headers: { 'content-type': 'image/jpeg' } });
    }
    throw new Error(`unexpected fetch ${url}`);
  };
  try {
    const response = await postGeneration(env, { qualityTier: 'fast', targetSize: '1080x1920' });
    assert.equal(response.status, 200);
    const body = await response.json();
    assert.equal(screenshotBodies.length, 2, 'watermark + thumbnail screenshots');
    assert.deepEqual(screenshotBodies[0].screenshotOptions, { type: 'jpeg', quality: 90 });
    assert.deepEqual(screenshotBodies[0].viewport, { width: 1080, height: 1920, deviceScaleFactor: 1 });
    assert.deepEqual(screenshotBodies[1].screenshotOptions, { type: 'jpeg', quality: 82 });
    assert.deepEqual(screenshotBodies[1].viewport, { width: 288, height: 512, deviceScaleFactor: 1 });
    assert.match(screenshotBodies[1].html, /display: none/, 'thumbnail has no watermark overlay');

    const thumbResponse = await worker.fetch(new Request(body.imageUrls.thumbnailUrl), env, { waitUntil() {} });
    assert.equal(thumbResponse.status, 200);
    assert.equal(thumbResponse.headers.get('content-type'), 'image/jpeg');
    assert.equal(thumbResponse.headers.get('cache-control'), 'public, max-age=31536000, immutable');
    assert.equal(thumbResponse.headers.get('accept-ranges'), 'bytes');
    assert.deepEqual(new Uint8Array(await thumbResponse.arrayBuffer()), thumbJpeg);

    const watermarkResponse = await worker.fetch(new Request(body.imageUrls.watermarkedImageUrl), env, { waitUntil() {} });
    assert.equal(watermarkResponse.status, 200);
    assert.equal(watermarkResponse.headers.get('content-type'), 'image/jpeg');

    // Variation also returns additive thumbnailUrl.
    const variation = await worker.fetch(new Request(`https://prismwalls.com/api/ai/generations/${body.generationId}/variations`, {
      method: 'POST',
      headers: { authorization: `Bearer ${await makeToken({ sub: 'alice' })}`, 'content-type': 'application/json' },
      body: JSON.stringify({ variationPrompt: 'warmer sunset' }),
    }), env, { waitUntil() {} });
    assert.equal(variation.status, 200);
    const varBody = await variation.json();
    assert.equal(varBody.imageUrls.thumbnailUrl, `https://prismwalls.com/api/ai/assets/ai/thumb/${varBody.generationId}.jpg`);

    // Deferred thumbnail generation on GET /api/ai/assets/ai/thumb/{id}.jpg when missing inline.
    await r2.delete(`ai/thumb/${body.generationId}.jpg`);
    const deferredThumb = await worker.fetch(new Request(body.imageUrls.thumbnailUrl), env, { waitUntil() {} });
    assert.equal(deferredThumb.status, 200);
    assert.equal(deferredThumb.headers.get('content-type'), 'image/jpeg');
    assert.deepEqual(new Uint8Array(await deferredThumb.arrayBuffer()), thumbJpeg);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test('handleStudioAssetRead and handleAssetRead emit real httpMetadata content-type or sniff magic bytes', async () => {
  const jpegBytes = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 5, 6, 7, 8]);
  const webpBytes = new Uint8Array([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]);
  const origKey = 'ai/original/gen_ct01_aaaaaaaaaaaaaaa1.png';
  const pubKey = 'ai/public/gen_ct01_aaaaaaaaaaaaaaa1.png';
  const r2 = new MemoryR2();
  await r2.put(origKey, jpegBytes, { httpMetadata: { contentType: 'image/jpeg' } });
  await r2.put(pubKey, webpBytes, {}); // Missing httpMetadata.contentType -> must sniff WebP!

  const env = aiEnv(aiKv(), new AiQuotaCoordinator({ storage: new MemoryStorage() }), {
    AI_IMAGES: r2,
    STUDIO_SECRET,
  });

  const studioOrig = await studioFetch(env, 'GET', `/api/ai/studio/assets/${origKey}`);
  assert.equal(studioOrig.status, 200);
  assert.equal(studioOrig.headers.get('content-type'), 'image/jpeg');

  const publicSniffed = await worker.fetch(new Request(`https://prismwalls.com/api/ai/assets/${pubKey}`), env, { waitUntil() {} });
  assert.equal(publicSniffed.status, 200);
  assert.equal(publicSniffed.headers.get('content-type'), 'image/webp');

  // R2 original with missing httpMetadata sniffs JPEG via handleStudioAssetRead.
  await r2.put(origKey, jpegBytes, {});
  const studioSniffed = await studioFetch(env, 'GET', `/api/ai/studio/assets/${origKey}`);
  assert.equal(studioSniffed.status, 200);
  assert.equal(studioSniffed.headers.get('content-type'), 'image/jpeg');

  // KV fallback also sniffs magic bytes instead of hardcoding image/png.
  const kv = new MemoryKv([[`ai:asset:${origKey}`, Buffer.from(jpegBytes).toString('base64')]]);
  const kvEnv = aiEnv(kv, new AiQuotaCoordinator({ storage: new MemoryStorage() }), { STUDIO_SECRET });
  const kvAsset = await worker.fetch(new Request(`https://prismwalls.com/api/ai/assets/${origKey}`), kvEnv, { waitUntil() {} });
  assert.equal(kvAsset.status, 200);
  assert.equal(kvAsset.headers.get('content-type'), 'image/jpeg');
  const kvStudio = await studioFetch(kvEnv, 'GET', `/api/ai/studio/assets/${origKey}`);
  assert.equal(kvStudio.status, 200);
  assert.equal(kvStudio.headers.get('content-type'), 'image/jpeg');
});

test('GET /api/ai/charges/{txId} recovers a succeeded generation for its owner by publishing staged assets', async () => {
  const coordinator = new AiQuotaCoordinator({ storage: new MemoryStorage() });
  let stagedResponse;
  let dropAck = true;
  const env = chargedEnv(aiKv(5), { fetch: async (request) => {
    const body = await request.clone().json();
    const response = await coordinator.fetch(request);
    if (body.op === 'charge_finish' && dropAck) {
      dropAck = false;
      stagedResponse = JSON.parse(body.response);
      return new Response('simulated 3G disconnect before publish', { status: 503 });
    }
    return response;
  } });
  const aliceToken = await makeToken({ sub: 'alice' });
  const bobToken = await makeToken({ sub: 'bob' });
  const restore = mockFal({ firestore: () => chargeDoc() });
  try {
    // Generation committed in DO, then client dropped before publishChargedGeneration ran.
    assert.equal((await postGeneration(env, { chargeTxId: TX_ID }, aliceToken)).status, 502);
    await assertUnpublished(env, stagedResponse);

    // Unauthenticated & foreign callers are strictly refused.
    assert.equal((await getChargeEvidence(env, TX_ID, null)).status, 401);
    assert.equal((await getChargeEvidence(env, TX_ID, bobToken)).status, 404);
    await assertUnpublished(env, stagedResponse);

    // Owner calls GET /api/ai/charges/{txId} -> publishes staged assets & returns { status: 'succeeded', result }!
    const recovered = await getChargeEvidence(env, TX_ID, aliceToken);
    assert.equal(recovered.status, 200);
    assert.equal(recovered.cache, 'private, no-store');
    assert.equal(recovered.body.status, 'succeeded');
    assert.deepEqual(recovered.body.result, stagedResponse);
    assert.ok(await env.AI_STATE_KV.get(`ai:gen:${stagedResponse.generationId}`), 'generation record is now published');
    const origAsset = await worker.fetch(new Request(stagedResponse.imageUrls.imageUrl), env, { waitUntil() {} });
    assert.equal(origAsset.status, 200, 'original asset is now live');

    // In-progress charge returns { status: 'in_progress' } without result.
    const pendingTx = 'spend_alice_inprog01';
    await coordinator.fetch(quotaRequest({ op: 'charge_claim', txId: pendingTx, userId: 'alice', createdAtMs: Date.now() }));
    const inProgress = await getChargeEvidence(env, pendingTx, aliceToken);
    assert.equal(inProgress.status, 200);
    assert.deepEqual(inProgress.body, { status: 'in_progress' });
  } finally {
    restore();
  }
});

test('conditional headers are checked before a range is refused, and If-Range needs a strong ETag', async () => {
  const payload = new Uint8Array([0xff, 0xd8, 0xff, 0xe0]);
  const etag = '"new"';
  const code = 'CnAbCdEf';
  const meta = { size: 4, httpEtag: etag, httpMetadata: { contentType: 'image/jpeg' } };
  for (const refuses of [true, false]) {
    const bucket = {
      async head() { return meta; },
      async get(_key, options) {
        const range = options?.range;
        if (range == null) return { ...meta, body: payload };
        if (range.offset >= 4) {
          if (refuses) throw new Error('get: The requested range is not satisfiable (10039)');
          return { ...meta, range, body: new Uint8Array(0) };
        }
        return { ...meta, range, body: payload.subarray(range.offset, range.offset + (range.length ?? 4)) };
      },
    };
    const env = workerEnv({
      AI_IMAGES: bucket,
      OG_IMAGES: bucket,
      LINKS_KV: new MemoryKv([storedLink(code, 'share', '/share?id=W1&source=prism&provider=Prism', {
        title: 'Sunset', description: 'Nice', image_source_url: '', provider: 'Prism', wall_id: 'W1',
      }, { version: 2, og_storage: 'r2', og_image_path: `/og/${code}.jpg` })]),
    });
    for (const path of ['api/ai/assets/ai/thumb/gen_cond.jpg', `og/${code}.jpg`]) {
      const get = (headers) => worker.fetch(new Request(`https://prismwalls.com/${path}`, { headers }), env,
        { waitUntil() {} });
      for (const range of ['bytes=9-', 'bytes=3-1']) {
        const label = `${path} ${range} refuses=${refuses}`;
        assert.equal((await get({ range })).status, 416, label);
        assert.equal((await get({ range, 'if-range': etag })).status, 416, label);
        const matched = await get({ range, 'if-none-match': etag });
        assert.equal(matched.status, 304, label);
        assert.equal(matched.headers.get('etag'), etag, label);
        const replaced = await get({ range, 'if-range': '"old"' });
        assert.equal(replaced.status, 200, label);
        assert.deepEqual(new Uint8Array(await replaced.arrayBuffer()), payload, label);
      }
      assert.equal((await get({ range: 'bytes=1-2', 'if-range': etag })).status, 206, path);
      for (const ifRange of ['W/"new"', 'Wed, 21 Oct 2015 07:28:00 GMT', '"old"']) {
        const full = await get({ range: 'bytes=1-2', 'if-range': ifRange });
        assert.equal(full.status, 200, `${path} ${ifRange}`);
        assert.equal((await full.arrayBuffer()).byteLength, 4, `${path} ${ifRange}`);
      }
    }
  }
});

test('an R2 error that is not about the range gives the image, not 416', async () => {
  const payload = new Uint8Array([0xff, 0xd8, 0xff, 0xe0]);
  const code = 'TrAbCdEf';
  const meta = { size: 4, httpEtag: '"img"', httpMetadata: { contentType: 'image/jpeg' } };
  const bucket = {
    async head() { return meta; },
    async get(_key, options) {
      if (options?.range != null) throw new Error('get: We encountered an internal error. Please try again. (10001)');
      return { ...meta, body: payload };
    },
  };
  const env = workerEnv({
    AI_IMAGES: bucket,
    OG_IMAGES: bucket,
    LINKS_KV: new MemoryKv([storedLink(code, 'share', '/share?id=W1&source=prism&provider=Prism', {
      title: 'Sunset', description: 'Nice', image_source_url: '', provider: 'Prism', wall_id: 'W1',
    }, { version: 2, og_storage: 'r2', og_image_path: `/og/${code}.jpg` })]),
  });
  const get = (path, range) => worker.fetch(new Request(`https://prismwalls.com/${path}`, { headers: { range } }), env,
    { waitUntil() {} });
  const asset = await get('api/ai/assets/ai/thumb/gen_transient.jpg', 'bytes=1-2');
  assert.equal(asset.status, 200);
  assert.deepEqual(new Uint8Array(await asset.arrayBuffer()), payload);
  const card = await get(`og/${code}.jpg`, 'bytes=1-2');
  assert.equal(card.status, 206);
  assert.deepEqual(new Uint8Array(await card.arrayBuffer()), payload.subarray(1, 3));
  assert.equal((await get('api/ai/assets/ai/thumb/gen_transient.jpg', 'bytes=9-')).status, 416);
});

test('RFC 9110 Range 206 and 416 work on /api/ai/assets/* (R2 native range, edge cache, KV), /api/legacy-thumbs/*, and /og/*', async () => {
  const cache = new MemoryCache();
  const hadCaches = 'caches' in globalThis;
  const originalCaches = globalThis.caches;
  globalThis.caches = { default: cache };
  const waits = [];
  const ctx = { waitUntil(promise) { waits.push(promise); } };
  try {
    const payload = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21]);
    const r2RangeCalls = [];
    const makeRangeR2 = (expectedKey, etag) => ({
      async head(key) {
        if (key !== expectedKey) return null;
        return { size: payload.byteLength, httpEtag: etag, httpMetadata: { contentType: 'image/jpeg', cacheControl: 'public, max-age=31536000, immutable' } };
      },
      async get(key, options) {
        if (key !== expectedKey) return null;
        if (options?.range) {
          r2RangeCalls.push({ key, range: options.range });
          const r = options.range;
          let start = 0;
          let end = payload.byteLength - 1;
          if ('suffix' in r) {
            start = Math.max(0, payload.byteLength - r.suffix);
          } else {
            start = r.offset ?? 0;
            if (r.length != null) end = Math.min(payload.byteLength - 1, start + r.length - 1);
          }
          const slice = start >= payload.byteLength ? new Uint8Array(0) : payload.subarray(start, end + 1);
          return {
            body: slice,
            size: payload.byteLength,
            range: r,
            httpEtag: etag,
            httpMetadata: { contentType: 'image/jpeg', cacheControl: 'public, max-age=31536000, immutable' },
          };
        }
        return {
          body: payload,
          size: payload.byteLength,
          httpEtag: etag,
          httpMetadata: { contentType: 'image/jpeg', cacheControl: 'public, max-age=31536000, immutable' },
        };
      },
    });

    // 1. /api/ai/assets/* with R2 native range support
    const aiKey = 'ai/thumb/gen_range1.jpg';
    const aiUrl = `https://prismwalls.com/api/ai/assets/${aiKey}`;
    const aiRangeEnv = workerEnv({ AI_IMAGES: makeRangeR2(aiKey, '"ai-range-etag"') });

    const partial = await worker.fetch(new Request(aiUrl, { headers: { range: 'bytes=0-3' } }), aiRangeEnv, ctx);
    assert.equal(partial.status, 206);
    assert.equal(partial.headers.get('accept-ranges'), 'bytes');
    assert.equal(partial.headers.get('content-range'), `bytes 0-3/${payload.byteLength}`);
    assert.equal(partial.headers.get('content-length'), '4');
    assert.deepEqual(new Uint8Array(await partial.arrayBuffer()), payload.subarray(0, 4));
    assert.deepEqual(r2RangeCalls.at(-1), { key: aiKey, range: { offset: 0, length: 4 } });
    assert.equal(cache.entries.size, 0, '206 partial response must not overwrite full-object edge cache');

    const suffix = await worker.fetch(new Request(aiUrl, { headers: { range: 'bytes=-4' } }), aiRangeEnv, ctx);
    assert.equal(suffix.status, 206);
    assert.equal(suffix.headers.get('content-range'), `bytes 12-15/${payload.byteLength}`);
    assert.deepEqual(new Uint8Array(await suffix.arrayBuffer()), payload.subarray(12, 16));
    assert.deepEqual(r2RangeCalls.at(-1), { key: aiKey, range: { suffix: 4 } });

    const oob = await worker.fetch(new Request(aiUrl, { headers: { range: 'bytes=999-1000' } }), aiRangeEnv, ctx);
    assert.equal(oob.status, 416);
    assert.equal(oob.headers.get('content-range'), `bytes */${payload.byteLength}`);

    const malformed = await worker.fetch(new Request(aiUrl, { headers: { range: 'bytes=10-5' } }), aiRangeEnv, ctx);
    assert.equal(malformed.status, 416);
    assert.equal(malformed.headers.get('content-range'), `bytes */${payload.byteLength}`);

    // Full GET populates edge cache, then Range hits edge cache without calling R2 again.
    const full = await worker.fetch(new Request(aiUrl), aiRangeEnv, ctx);
    assert.equal(full.status, 200);
    assert.equal(full.headers.get('accept-ranges'), 'bytes');
    await full.arrayBuffer();
    await Promise.all(waits.splice(0));
    const r2CallsBefore = r2RangeCalls.length;
    const cachedPartial = await worker.fetch(new Request(aiUrl, { headers: { range: 'bytes=4-7' } }), aiRangeEnv, ctx);
    assert.equal(cachedPartial.status, 206);
    assert.equal(cachedPartial.headers.get('content-range'), `bytes 4-7/${payload.byteLength}`);
    assert.deepEqual(new Uint8Array(await cachedPartial.arrayBuffer()), payload.subarray(4, 8));
    assert.equal(r2RangeCalls.length, r2CallsBefore, 'cached Range hit skips R2');

    // KV fallback Range 206 & 416
    const kvKey = 'ai/thumb/gen_kvrange.jpg';
    const kvEnv = workerEnv({ AI_IMAGES: undefined, AI_STATE_KV: new MemoryKv([[`ai:asset:${kvKey}`, Buffer.from(payload).toString('base64')]]) });
    const kv206 = await worker.fetch(new Request(`https://prismwalls.com/api/ai/assets/${kvKey}`, { headers: { range: 'bytes=2-5' } }), kvEnv, ctx);
    assert.equal(kv206.status, 206);
    assert.equal(kv206.headers.get('content-range'), `bytes 2-5/${payload.byteLength}`);
    assert.deepEqual(new Uint8Array(await kv206.arrayBuffer()), payload.subarray(2, 6));
    const kv416 = await worker.fetch(new Request(`https://prismwalls.com/api/ai/assets/${kvKey}`, { headers: { range: 'bytes=500-' } }), kvEnv, ctx);
    assert.equal(kv416.status, 416);

    // 2. /api/legacy-thumbs/* Range 206 & 416
    await withLegacyUpstream(() => new Response(LEGACY_JPEG, { headers: { 'content-type': 'image/jpeg' } }), async () => {
      const thumb206 = await legacyThumb('main/thumb_range.jpg', { headers: { range: 'bytes=0-3' } }, workerEnv(LEGACY_THUMB_ENV), ctx);
      assert.equal(thumb206.status, 206);
      assert.equal(thumb206.headers.get('content-range'), `bytes 0-3/${LEGACY_JPEG.length}`);
      assert.deepEqual(new Uint8Array(await thumb206.arrayBuffer()), LEGACY_JPEG.subarray(0, 4));
      await Promise.all(waits.splice(0));

      const thumbCached206 = await legacyThumb('main/thumb_range.jpg', { headers: { range: 'bytes=4-7' } }, workerEnv(LEGACY_THUMB_ENV), ctx);
      assert.equal(thumbCached206.status, 206);
      assert.deepEqual(new Uint8Array(await thumbCached206.arrayBuffer()), LEGACY_JPEG.subarray(4, 8));

      const thumb416 = await legacyThumb('main/thumb_range.jpg', { headers: { range: 'bytes=999-' } }, workerEnv(LEGACY_THUMB_ENV), ctx);
      assert.equal(thumb416.status, 416);
      assert.equal(thumb416.headers.get('content-range'), `bytes */${LEGACY_JPEG.length}`);
    });

    // 3. /og/:code.jpg R2 native range 206 & 416 + /api/links/:code edgeCache()
    const code = 'RgAbCdEf';
    let kvGets = 0;
    const baseLinks = new MemoryKv([storedLink(code, 'share', '/share?id=W1&source=prism&provider=Prism', {
      title: 'Sunset - Prism', description: 'Nice wall', image_source_url: '', provider: 'Prism', wall_id: 'W1',
    }, { version: 2, og_storage: 'r2', og_image_path: `/og/${code}.jpg` })]);
    const countedLinks = {
      async get(k) { kvGets += 1; return baseLinks.get(k); },
      async put(k, v) { return baseLinks.put(k, v); },
    };
    const ogEnv = workerEnv({
      LINKS_KV: countedLinks,
      OG_IMAGES: makeRangeR2(`${code}-v2.jpg`, '"og-range-etag"'),
      PLAY_STORE_URL: 'https://play.google.com/store/apps/details?id=com.hash.prism',
      APP_STORE_URL: 'https://apps.apple.com/app/id6670200846',
    });

    const og206 = await worker.fetch(new Request(`https://prismwalls.com/og/${code}.jpg`, { headers: { range: 'bytes=0-5' } }), ogEnv, ctx);
    assert.equal(og206.status, 206);
    assert.equal(og206.headers.get('content-range'), `bytes 0-5/${payload.byteLength}`);
    assert.deepEqual(new Uint8Array(await og206.arrayBuffer()), payload.subarray(0, 6));
    assert.deepEqual(r2RangeCalls.at(-1), { key: `${code}-v2.jpg`, range: { offset: 0, length: 6 } });

    const og416 = await worker.fetch(new Request(`https://prismwalls.com/og/${code}.jpg`, { headers: { range: 'bytes=200-' } }), ogEnv, ctx);
    assert.equal(og416.status, 416);
    assert.equal(og416.headers.get('content-range'), `bytes */${payload.byteLength}`);

    // /api/links/:code edgeCache skips KV on warm hit and serves 304 on ETag match
    kvGets = 0;
    const linkFirst = await worker.fetch(new Request(`https://prismwalls.com/api/links/${code}`), ogEnv, ctx);
    assert.equal(linkFirst.status, 200);
    const linkEtag = linkFirst.headers.get('etag');
    await linkFirst.text();
    await Promise.all(waits.splice(0));
    assert.equal(kvGets, 1);

    const linkWarm = await worker.fetch(new Request(`https://prismwalls.com/api/links/${code}`), ogEnv, ctx);
    assert.equal(linkWarm.status, 200);
    await linkWarm.text();
    assert.equal(kvGets, 1, 'second /api/links/:code read should hit caches.default without reading LINKS_KV');

    const link304 = await worker.fetch(
      new Request(`https://prismwalls.com/api/links/${code}`, { headers: { 'if-none-match': linkEtag } }),
      ogEnv,
      ctx,
    );
    assert.equal(link304.status, 304);
    assert.equal(kvGets, 1);
  } finally {
    if (hadCaches) globalThis.caches = originalCaches;
    else delete globalThis.caches;
  }
});
