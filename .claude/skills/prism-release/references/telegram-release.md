# Telegram release announcement

Public app releases only. The Studio automation in `functions/src/studio/telegram.ts` posts a daily approved wall
with its own Firestore day claim. Do not call that trigger, reuse its claim record, or call it a release tool.
This repo has no release announcement command: do not invent one.

## Draft and review

- Draft from the release diff and confirmed store listings. State only features in the shipped build, platforms
  where that version is public, and verified links. Get links from `lib/core/constants/app_constants.dart`, open
  each one, and confirm the listing and version. Do not copy the outdated iOS link from `web/lib/site-config.ts`.
- Reuse screenshots from the `verify-prism` smoke test. Check originals at full size for account details,
  notifications, device identifiers or other private data. Prefer the original. If Telegram needs a JPG or a
  crop, make a separate publish copy and keep the evidence. Keep a manifest: version/build, commit SHA, platform,
  feature, original path, publish-copy path. No relevant reviewed screenshot means no post (the store workflow is
  not blocked).
- Show the human the exact text, channel, ordered images, store links and manifest. Ask for feedback first. Before
  sending, get explicit approval of that exact copy, image set and order, and channel. Approval of a draft or of
  a release step does not authorize posting. If the human already approved the exact same package, do not ask
  again. Any change to copy, images or destination needs new approval.
- Copy style (approved by the user): lead with the version and a concrete benefit, then short user-facing bullets,
  verified availability and links, and an invitation for feedback. Rewrite the facts for each release.

```text
Prism 3.9.0

This update fixes a few things that got in the way of finding and saving your next wallpaper.

• Unlocked Weekly Drops open and save again.
• Explore creators' wallpapers and see your full Following and Followers lists.
• On Android, the Wall of the Day widget updates daily again.

Plus fixes for profiles, notifications and account security.

[Confirmed availability and store links]

Have feedback? Tell us what needs attention next.
```

## Send after approval

- Wait until the release is public in at least one store. TestFlight and an uploaded build are not public.
  Confirm version and availability in each listed store, and omit a platform that is not public yet. If the
  rollout is staged, say "rolling out", not that everyone can update now.
- Use `TELEGRAM_BOT_TOKEN` and `TELEGRAM_CHAT_ID` from Doppler `prd`, in process memory or a protected secret
  input. Never print them, put them in argv, or log them, nor the request URL, multipart body or private images.
- Keep `caption.txt`, `images.json` and `receipt.json` (plus publish copies) in
  `.claude/skills/verify-prism/artifacts/releases/<VERSION>+<N>/telegram/` (gitignored). Preserve it across
  sessions and pass its path to the next agent. If it is missing on this machine, inspect the channel and
  reconcile prior delivery before sending.
- Check the receipt first. `posted`: do not send again. `pending` or `uncertain`: inspect the channel and
  reconcile with the human before any new send. Before the request, save a `pending` receipt with the approved
  text, destination, ordered image paths and approval. After, set it to `posted` with every `message_id` (and the
  image-to-message mapping, version, destination, response time), or `uncertain`.
- Send one direct HTTPS multipart request to the Bot API, plain text, no `parse_mode`, caption at most 1024
  characters:
  - One image: `sendPhoto` with `chat_id`, `photo`, `caption`.
  - 2 to 10 images: one `sendMediaGroup` (never split into several albums). `media` is JSON of the ordered
    photos with `attach://<name>` matching each multipart part. Caption on the first photo only.
  - Every photo: at most 10 MB, width plus height at most 10,000, aspect ratio at most 20. Resize into a publish
    copy if needed.
- Do not send `sendMessage` then photos: it can leave a partial announcement. Validate image files, order,
  caption length, approval record and receipt state first, then make one request.
- Success needs an HTTP success and Telegram JSON with `ok: true`. On a timeout, a malformed response or no
  response, delivery is ambiguous: do not retry. Check the channel and report to the human before any further send.
