import assert from "node:assert/strict";
import {PassThrough} from "node:stream";
import test, {type TestContext} from "node:test";
import {readHidden} from "../scripts/setPlayReviewerPassword";

function captureStdout(t: TestContext): string[] {
  const written: string[] = [];
  t.mock.method(process.stdout, "write", (chunk: unknown) => {
    written.push(String(chunk));
    return true;
  });
  return written;
}

test("readHidden returns the typed line and never prints it", async (t) => {
  const written = captureStdout(t);
  const stdin = new PassThrough();
  const answer = readHidden("New password: ", stdin);
  stdin.end("typed-in-the-test\n");

  assert.equal(await answer, "typed-in-the-test");
  assert.deepEqual(written, ["New password: ", "\n"]);
});

test("readHidden fails when the input ends with no line", async (t) => {
  captureStdout(t);
  const stdin = new PassThrough();
  const answer = readHidden("New password: ", stdin);
  stdin.end();

  await assert.rejects(answer, /Nothing was written/);
});
