/** The part of a callable's `auth` that tells a real account from a nameless one. */
export interface AccountCaller {
  uid?: string;
  token?: {firebase?: {sign_in_provider?: unknown; identities?: unknown}};
}

/**
 * True for a Firebase anonymous session: the account the app makes by itself, before the person signs in.
 * After Google or Apple is linked, the token lists that identity, so the account counts as real even while the token
 * still names "anonymous" as the way this session started.
 */
export function isNameless(auth: AccountCaller | undefined): boolean {
  const firebase = auth?.token?.firebase;
  if (firebase?.sign_in_provider !== "anonymous") return false;
  const identities = firebase.identities;
  return !(typeof identities === "object" && identities !== null && Object.keys(identities).length > 0);
}

/**
 * The caller's uid when the person signed in with Google, Apple or email, else undefined. Use it for anything other
 * people see, that moves coins between people, or that costs money without coins. A nameless account is free to make
 * again and again, so it may use only what is private to it. `callerAccess.test.ts` lists the choice for each callable.
 */
export function accountUid(auth: AccountCaller | undefined): string | undefined {
  return isNameless(auth) ? undefined : auth?.uid;
}
