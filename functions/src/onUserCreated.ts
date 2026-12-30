import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {US_REGION} from "./common";
import {reserveInitialUsername} from "./claimUsername";
import {usernameLowerOf} from "./usernameLower";

/**
 * Publish a provisional candidate only after the shared reservation transaction succeeds.
 * Legacy clients supplied `username` instead; accept it as a candidate during the server-first rollout.
 */
export const onUserCreated = onDocumentCreated(
  {
    document: "usersv2/{uid}",
    region: US_REGION,
  },
  async (event) => {
    const data = event.data?.data();
    // A nameless account has no public identity. It gets a username when the person signs in.
    if (!data || data.nameless === true) return;
    const candidate = data.usernameCandidate ?? data.username;
    if (typeof candidate !== "string" || !candidate.trim()) {
      if (typeof data.name === "string") await event.data?.ref.update({nameLower: usernameLowerOf(data.name)});
      return;
    }
    await reserveInitialUsername(event.params.uid, candidate);
  },
);
