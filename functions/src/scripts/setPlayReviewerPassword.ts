import {once} from "node:events";
import {createInterface} from "node:readline/promises";
import {Writable} from "node:stream";
import * as admin from "firebase-admin";

// Adds an email password to the Google Play reviewer's account, or changes it. The account keeps its uid, so it keeps
// its profile and its RevenueCat Pro. Shows the account, and writes only with --apply. The password is typed, hidden,
// and never printed. Usage: npm run play:reviewer-password -- [--apply]
const EMAIL = "prism.playreview@gmail.com";

export async function readHidden(prompt: string, stdin: NodeJS.ReadableStream = process.stdin): Promise<string> {
  process.stdout.write(prompt);
  const output = new Writable({write: (_chunk, _encoding, done) => done()});
  const input = createInterface({input: stdin, output, terminal: (stdin as NodeJS.ReadStream).isTTY === true});
  // Input that ends before a line leaves the question open, and the script would then stop with no error.
  const ended = once(input, "close").then((): string => {
    throw new Error("No password was typed. Nothing was written.");
  });
  try {
    return await Promise.race([input.question(""), ended]);
  } finally {
    input.close();
    process.stdout.write("\n");
  }
}

async function show(auth: admin.auth.Auth): Promise<string> {
  const user = await auth.getUserByEmail(EMAIL);
  const providers = user.providerData.map((provider) => provider.providerId).join(", ");
  console.log(`${EMAIL}: uid ${user.uid}, sign-in: ${providers}, email verified: ${user.emailVerified}`);
  return user.uid;
}

async function main(): Promise<void> {
  const auth = admin.initializeApp({projectId: process.env.GOOGLE_CLOUD_PROJECT ?? "prism-wallpapers"}).auth();
  const uid = await show(auth);
  if (!process.argv.includes("--apply")) {
    console.log("Dry run: nothing was written. Add -- --apply to set the password.");
    return;
  }
  const password = await readHidden("New password (12 characters or more, hidden): ");
  if (password.length < 12 || password !== password.trim()) {
    throw new Error("Use 12 characters or more, with no space at the start or end. Nothing was written.");
  }
  // A verified email matters: Firebase drops the password of an unverified one at the next Google sign-in.
  await auth.updateUser(uid, {password, emailVerified: true});
  await show(auth);
  console.log("Done.");
}

if (require.main === module) {
  main().catch((err) => {
    console.error(err);
    process.exitCode = 1;
  });
}
