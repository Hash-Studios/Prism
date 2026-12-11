import * as admin from "firebase-admin";

import {usernameLowerOf} from "../usernameLower";

function missingLower(data: admin.firestore.DocumentData | undefined): string | undefined {
  if (!data || data.deleted === true) return undefined;
  const lower = usernameLowerOf(data.username);
  return data.usernameLower === lower ? undefined : lower;
}

/** Sets usersv2.usernameLower on every user. Dry run unless apply is true. */
export async function backfillUsernameLower(
  db: admin.firestore.Firestore,
  apply: boolean,
  log: (line: string) => void = console.log,
): Promise<{scanned: number; changed: number}> {
  const users = db.collection("usersv2").orderBy(admin.firestore.FieldPath.documentId())
    .select("username", "usernameLower", "deleted").limit(500);
  let last: admin.firestore.QueryDocumentSnapshot | undefined;
  let scanned = 0;
  let changed = 0;
  for (;;) {
    const page = await (last ? users.startAfter(last) : users).get();
    scanned += page.size;
    for (const doc of page.docs) {
      if (missingLower(doc.data()) === undefined) continue;
      if (!apply || await db.runTransaction(async (tx) => {
        const lower = missingLower((await tx.get(doc.ref)).data());
        if (lower === undefined) return false;
        tx.update(doc.ref, {usernameLower: lower});
        return true;
      })) changed += 1;
    }
    if (page.size < 500) break;
    last = page.docs[page.docs.length - 1];
  }
  log(`scanned=${scanned} changed=${changed} applied=${apply}`);
  return {scanned, changed};
}

if (require.main === module) {
  if (!admin.apps.length) admin.initializeApp();
  backfillUsernameLower(admin.firestore(), process.argv.includes("--apply")).catch((err) => {
    console.error(err);
    process.exitCode = 1;
  });
}
