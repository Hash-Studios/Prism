import assert from "node:assert/strict";
import {createServer} from "node:http";
import type {AddressInfo} from "node:net";
import {afterEach, mock, test} from "node:test";
import {onCall} from "firebase-functions/v2/https";
import * as functions from "../index";
import {AWAKE_CALLABLES, wakeCallables} from "../keepAwake";

afterEach(() => mock.restoreAll());

test("every name is a deployed callable in the region the app calls", () => {
  for (const name of AWAKE_CALLABLES) {
    const endpoint = (functions as unknown as Record<string, {__endpoint?: {callableTrigger?: object; region?: string[]}}>)[name]
      ?.__endpoint;
    assert.ok(endpoint?.callableTrigger, `${name} is not a callable`);
    assert.ok(endpoint.region?.includes("us-central1"), `${name} is not in us-central1`);
  }
});

test("one failed function does not stop the others and is reported", async () => {
  const calls: string[] = [];
  mock.method(globalThis, "fetch", async (url: string, init: RequestInit) => {
    calls.push(`${init.method} ${url}`);
    if (url.endsWith("/down")) throw new Error("offline");
    return new Response(null, {status: url.endsWith("/missing") ? 404 : 204});
  });
  assert.deepEqual(await wakeCallables("demo", ["down", "missing", "ok"]), ["down", "missing"]);
  assert.deepEqual(calls, ["down", "missing", "ok"].map((name) => `OPTIONS https://us-central1-demo.cloudfunctions.net/${name}`));
});

test("the request never runs the function behind it", async () => {
  let runs = 0;
  const callable = onCall({cors: true}, () => ++runs);
  const server = createServer((req, res) => void callable(req as never, res as never)).listen(0);
  try {
    const real = globalThis.fetch;
    const {port} = server.address() as AddressInfo;
    mock.method(globalThis, "fetch", (_: string, init: RequestInit) => real(`http://127.0.0.1:${port}/`, init));
    assert.deepEqual(await wakeCallables("demo", ["any"]), []);
    assert.equal(runs, 0);
  } finally {
    server.close();
  }
});
