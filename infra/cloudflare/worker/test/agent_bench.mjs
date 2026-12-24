// Times the agent list routes against a stub Firestore with a fixed delay per request and Cloudflare's limit of
// 6 connections waiting for response headers. The 4 s read timeout runs while a request is queued, as in the Worker.
// node --experimental-strip-types --experimental-loader=./infra/cloudflare/worker/test/resolve-ts-imports.mjs \
//   infra/cloudflare/worker/test/agent_bench.mjs [delayMs=500] [runs=5]
import worker from '../src/index.ts';

const DELAY_MS = Number(process.argv[2] ?? 500);
const RUNS = Number(process.argv[3] ?? 5);
const MAX_CONNECTIONS = 6;
const DOCUMENTS = '/documents';

const text = (stringValue) => ({ stringValue });
const wallFields = (id) => ({ state: text('live'), title: text(`Wall ${id}`), category: text('Nature'), categorySlug: text('nature') });
const ids = Array.from({ length: 24 }, (_, i) => `W${i + 1}`);
const pageFields = { items: { arrayValue: { values: ids.map((id) => ({ mapValue: { fields: { id: text(id) } } })) } } };

function firestoreReply(url, init) {
  if (url.pathname.endsWith(':batchGet')) {
    return JSON.parse(init.body).documents.map((name) => ({ found: { name, fields: wallFields(name.split('/').pop()) } }));
  }
  const path = url.pathname.split(`${DOCUMENTS}/`)[1];
  return { fields: path.startsWith('webPages/') ? pageFields : wallFields(path.split('/').pop()) };
}

function installStub() {
  let open = 0;
  let requests = 0;
  const queue = [];
  const release = () => { open--; queue.shift()?.(); };
  globalThis.fetch = (input, init) => new Promise((resolve, reject) => {
    const { signal } = init;
    const start = () => {
      if (signal.aborted) return queue.shift()?.();
      open++;
      requests++;
      const timer = setTimeout(() => { signal.removeEventListener('abort', cancel); release(); resolve(Response.json(firestoreReply(new URL(input), init))); }, DELAY_MS);
      const cancel = () => { clearTimeout(timer); release(); };
      signal.addEventListener('abort', cancel, { once: true });
    };
    signal.addEventListener('abort', () => reject(signal.reason), { once: true });
    if (open < MAX_CONNECTIONS) start(); else queue.push(start);
  });
  return () => requests;
}

const env = { LINKS_KV: { get: async () => null }, AI_STATE_KV: { get: async () => null }, FIREBASE_PROJECT_ID: 'prism-test' };
const post = (path, body) => new Request(`https://prismwalls.com${path}`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
const search = (id) => ({ jsonrpc: '2.0', id, method: 'tools/call', params: { name: 'search_wallpapers', arguments: {} } });
const cases = {
  list: [() => new Request('https://prismwalls.com/api/v1/wallpapers'), (body) => body.data?.length === ids.length],
  ask: [() => post('/ask', { query: 'wall' }), (body) => body.results?.length === 5],
  mcp: [() => post('/mcp', search(1)), (body) => Boolean(body.result)],
  mcpBatch10: [() => post('/mcp', Array.from({ length: 10 }, (_, id) => search(id))), (body) => body.every((reply) => reply.result)],
};

for (const [name, [request, succeeded]] of Object.entries(cases)) {
  const times = [];
  let failed = 0;
  let requests = 0;
  for (let run = 0; run < RUNS; run++) {
    const count = installStub();
    const started = performance.now();
    const response = await worker.fetch(request(), env, { waitUntil() {} });
    const ok = succeeded(await response.json());
    times.push(performance.now() - started);
    if (!ok) failed++;
    requests = count();
  }
  times.sort((a, b) => a - b);
  console.log(JSON.stringify({ case: name, delayMs: DELAY_MS, runs: RUNS, failed, requests,
    medianMs: Math.round(times[RUNS >> 1]), minMs: Math.round(times[0]), maxMs: Math.round(times.at(-1)) }));
}
