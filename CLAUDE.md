# Prism

Flutter wallpaper app for Android and iOS in `lib/`, Firebase Cloud Functions in `functions/`, Next.js site in `web/`.

The checks hold the rules. `make ci` is the full local gate, and the Makefile lists every command. Run Flutter through `fvm`. For tests, `fvm exec sh tool/dartgo.sh test <files>` is a faster `flutter test`. Other sessions share this machine: put `python3 tool/heavy.py --` before a full test run or a native build that you start without `make`. For functions: `cd functions && npm ci && npm test`.

What no check can catch:

- Coins, premium, refunds, uploads and account deletion are server-owned. Validate every callable input. Never trust an amount the client sends.
- A client change that calls a new or changed callable needs a functions deploy before the release that ships it.
- Never print a secret value.
- Ask the owner before: a new dependency, a major version bump, a deploy, a store upload, a data migration with `--apply`, a Firestore rule that refuses writes that shipped clients make, or the removal of a Firestore field that code reads.
- A UI change needs proof on a real app run, before and after (`verify-prism` skill).

With the owner: answer a question, do not implement it. Reply short, in plain words, with no em dashes.
