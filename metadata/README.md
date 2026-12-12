# Store listings

The App Store and Google Play listing text for Prism, one file per locale. Nothing here reaches a store until a person runs the push commands below.

| Folder | Store | Format |
|---|---|---|
| `app-store/app-info/<locale>.json` | App Store | `name`, `subtitle` (app level) |
| `app-store/version/<version>/<locale>.json` | App Store | `description`, `keywords`, `promotionalText`, `whatsNew` (one version) |
| `play/<locale>/*.txt` | Google Play | `title`, `short_description`, `full_description` |
| `screenshot-captions/<locale>.json` | Both | One object per shot id (`hero`, `ai`, `feed`, `preview`, `color`, `collections`, `daily`, `creators`) with `headline` and `subline`, plus `feature` with `headline` only. A shot in the `play-phone` set (not `preview` or `feature`) may add `play` with `headline`, `subline` or both to override that text on Google Play. |

App Store files use the `asc metadata` layout. Play files use the `gplay metadata` layout.

## Check

```sh
make store-listings-check          # python3 tool/check_store_listings.py
```

The check fails on a field over the store limit, an App Store keyword word that repeats the name, the subtitle or another keyword, spaces around keyword commas, a competitor name, or a leftover placeholder. CI runs it in the `repo_assets` job.

| Field | Limit |
|---|---|
| App Store name, subtitle | 30 |
| App Store keywords | 100 |
| App Store promotional text | 170 |
| App Store description, What's New | 4000 |
| Play title | 30 |
| Play short description | 80 |
| Play full description | 4000 |
| Caption headline, subline (Prism rule) | 30, 60 |
| Caption feature headline (Prism rule) | 40 |

## Locales

| Market | App Store | Play | Captions |
|---|---|---|---|
| UK and English fallback | `en-GB` (primary) | `en-GB` (default) | `en-GB` |
| United States | `en-US` | `en-US` | `en-US` |
| Germany | `de-DE` | `de-DE` | `de-DE` |
| Spain | `es-ES` | `es-ES` | `es-ES` |
| Mexico and Latin America | `es-MX` | `es-419` | `es-MX` |
| India | `hi` | `hi-IN` | `hi-IN` |
| Indonesia | `id` | `id` | `id` |
| Brazil | `pt-BR` | `pt-BR` | `pt-BR` |
| Portugal | `pt-PT` | `pt-PT` | `pt-PT` |

Play also has an older `fr-FR` listing. It is not rewritten for this set; only its false claims (Setups, giveaways, category counts, faster reviews) are removed, so it is safe to push with the rest.

## Copy rules

- Platform. App Store copy may name iOS features (widgets, Spatial Scenes, Depth Effect, Duo, Shortcuts, guest browsing). Play copy may name Android features (set home, lock or both, live wallpapers, auto-rotate, Material You, the home screen widget). Never cross them.
- Timing. App Store description and What's New ship with the version folder they sit in. A Play listing goes live the moment it is pushed, so Play copy claims only features that are already in Play production.
- Register. Each locale uses the same form of address as the app: `du` (de), `tú` (es), `você` (pt-BR), `tu` (pt-PT), `Anda` (id), `आप` (hi). Feature names match the app strings in `lib/l10n/`.
- Keywords. Single words joined by commas with no spaces. Apple combines words from the name, subtitle and keywords, so a phrase such as "lock screen" needs each word only once. No competitor names.

## Keyword sets

Revised on 2026-12-12 from Apple search autocomplete in each storefront (`python3 tool/aso_probe.py hints <country> <term>...`). Autocomplete lists what people type, most popular first. It gives no numbers, so check the result with `tool/aso_probe.py rank` and App Store Connect search data 2 to 4 weeks after the listing ships.

What the hints showed, and what changed in every locale:

- "live wallpaper" is the top completion for "live" in every market, and Prism had no "live" anywhere. The name now leads with it. Prism has the feature on both stores: Live Photo walls on iOS, live wallpapers on Android.
- Native phrases beat translations: "fondos animados" (es), "papel de parede animado" (pt), "wallpaper bergerak" (id), "Live Wallpaper" (de, as a loanword).
- "aesthetic wallpaper", "4k wallpapers", "ai wallpaper generator", "cute wallpapers", "dark wallpaper" and "3d wallpaper" are top completions in en-US, en-GB and India, so those words sit in the name, subtitle or keywords.
- "spatial" is dropped: its completions are other apps, not wallpaper searches. "depth effect wallpapers" stays.

| Locale | Name | Subtitle | Keywords |
|---|---|---|---|
| `en-US` | Prism: Live & AI Wallpapers 4K | Aesthetic Lock Screen & AMOLED | backgrounds, widgets, anime, cute, dark, black, hd, generator, maker, depth, effect, 3d, photo, cool, pink |
| `en-GB` | Prism: Live & AI Wallpapers 4K | Aesthetic Backgrounds & AMOLED | lock, screen, widgets, anime, cute, dark, black, hd, generator, maker, depth, effect, 3d, photo, cool, pink |
| `de-DE` | Prism: Live & KI Wallpaper 4K | Hintergrundbilder & Widgets | sperrbildschirm, hintergründe, amoled, dunkel, schwarz, ästhetisch, anime, 3d, tiefeneffekt, generator |
| `es-ES` | Prism: Fondos animados IA 4K | Pantalla de bloqueo y widgets | inicio, wallpaper, live, estético, anime, negro, oscuro, amoled, 3d, generador, movimiento, hd |
| `es-MX` | Prism: Fondos animados IA 4K | Pantalla de bloqueo y widgets | inicio, wallpaper, live, estéticos, anime, oscuro, negro, amoled, 3d, generador, movimiento, celular |
| `hi` | Prism: लाइव, AI और 4K वॉलपेपर | AMOLED बैकग्राउंड और विजेट | लॉक, स्क्रीन, होम, डार्क, एनीमे, एचडी, 3डी, कूल, स्टाइलिश, पेंटिंग, cute, photo, hd, backgrounds |
| `id` | Prism: Wallpaper Live, AI & 4K | Bergerak, Aesthetic & AMOLED | hd, keren, kunci, layar, hp, 3d, anime, gelap, hitam, minimalis, estetik, background, beranda, widget, foto |
| `pt-BR` | Prism: Papel de Parede IA 4K | Animado e tela de bloqueio | widgets, fundo, wallpaper, live, amoled, anime, estético, escuro, preto, 3d, inicial, celular, gerador |
| `pt-PT` | Prism: Fundos de Ecrã IA e 4K | Papel de parede animado | widgets, wallpaper, live, amoled, anime, escuro, preto, 3d, bloqueio, inicial, telemóvel, gerador |

Apple combines words across the three fields, so "live" in the name plus "wallpapers" makes "live wallpapers", and "AI" plus "generator" makes "ai wallpaper generator". Play has no keyword field: its en-US and en-GB title and short description carry the same words (the other Play locales were not updated in this pass).

Baseline on 2026-12-12: Prism was outside the top 200 App Store results in the US for every head term ("wallpaper", "live wallpaper", "ai wallpaper", "4k wallpapers", "aesthetic wallpaper") and had no ratings in the US, UK or India. Ratings and download speed now limit rank more than words do.

## Push (a person runs these, after approval)

App Store. On 2026-11-02 the only App Store version was 3.8.0 (id `8210718b-93b1-4a64-88ef-197d6bf4fbc0`), waiting for review since 2026-10-21 in submission `edf0e311-a8e5-40f8-947a-c55ddf0a1125`, with no build attached. App Store Connect allows one open version, and a version in review cannot be edited. Cancel that submission, rename the version to 3.18.1 (build 358), push, then submit. The folder name must match `--version`: if `version/<version>/` is missing, the push skips the descriptions without an error.

```sh
asc --profile prism metadata validate --dir metadata/app-store --subscription-app --output table
asc --profile prism review submissions-cancel --id edf0e311-a8e5-40f8-947a-c55ddf0a1125 --confirm
asc --profile prism versions view --version-id 8210718b-93b1-4a64-88ef-197d6bf4fbc0 --output table   # state must not be WAITING_FOR_REVIEW
asc --profile prism versions update --version-id 8210718b-93b1-4a64-88ef-197d6bf4fbc0 --version 3.18.1 --release-type MANUAL
asc --profile prism metadata push --app 6670200846 --version 3.18.1 --platform IOS --dir metadata/app-store --dry-run --output table
asc --profile prism metadata push --app 6670200846 --version 3.18.1 --platform IOS --dir metadata/app-store
asc --profile prism review submit --app 6670200846 --version 3.18.1 --build-number 358 --dry-run
asc --profile prism review submit --app 6670200846 --version 3.18.1 --build-number 358 --confirm
```

Google Play. Push only after 3.18.x is in production if any Play copy names a 3.18 feature (today none does).

```sh
gplay metadata validate --dir metadata/play --output table
gplay metadata push --package com.hash.prism --dir metadata/play --locales en-GB,en-US,de-DE,es-ES,es-419,fr-FR,hi-IN,id,pt-BR,pt-PT --dry-run
gplay metadata push --package com.hash.prism --dir metadata/play --locales en-GB,en-US,de-DE,es-ES,es-419,fr-FR,hi-IN,id,pt-BR,pt-PT --confirm
```

Pull again after a push to confirm the stores match the repo:

```sh
asc --profile prism metadata pull --app 6670200846 --version 3.18.1 --platform IOS --dir /tmp/asc-check --force
gplay metadata pull --package com.hash.prism --dir /tmp/play-check
```
