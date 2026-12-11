import * as admin from "firebase-admin";

import {usernameLowerOf} from "../usernameLower";

/** Sets usersv2.usernameLower on every user. Dry run unless apply is true. */
export async function backfillUsernameLower(
  db: admin.firestore.Firestore,
  apply: boolean,
  log: (line: string) => void = console.log,
): Promise<{scanned: number; changed: number}> {
  const snapshot = await db.collection("usersv2").select("username", "usernameLower", "deleted").get();
  const writer = db.bulkWriter();
  let changed = 0;

  for (const doc of snapshot.docs) {
    const data = doc.data();
    const usernameLower = usernameLowerOf(data.username);
    // deleteAccount overwrites the doc without a username, so a tombstone has nothing to search for.
    if (data.deleted === true || data.usernameLower === usernameLower) {
      continue;
    }
    changed += 1;
    if (apply) {
      writer.update(doc.ref, {usernameLower});
    }
  }

  await writer.close();
  log(`scanned=${snapshot.size} changed=${changed} applied=${apply}`);
  return {scanned: snapshot.size, changed};
}

if (require.main === module) {
  if (!admin.apps.length) admin.initializeApp();
  backfillUsernameLower(admin.firestore(), process.argv.includes("--apply")).catch((err) => {
    console.error(err);
    process.exitCode = 1;
  });
}
