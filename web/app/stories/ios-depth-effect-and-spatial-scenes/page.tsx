import type { Metadata } from "next";
import { Github } from "lucide-react";
import { AppStoreLink, PlayStoreLink } from "@/components/download/play-store-link";
import { Footer } from "@/components/sections/footer";
import { Header } from "@/components/sections/header";
import { APP_NAME, APP_STORE_URL, GITHUB_URL, OG_IMAGE, PLAY_STORE_URL, SITE_URL } from "@/lib/site-config";

const SLUG = "/stories/ios-depth-effect-and-spatial-scenes";
const CANONICAL_URL = `${SITE_URL}${SLUG}`;
const PUBLISHED_DATE = "2026-12-31";

const headline = "We Decompiled iOS 18 and 26 to Fix the Most Annoying Lock Screen Bug";
const pageTitle = `${headline} | ${APP_NAME}`;
const pageDescription =
  "The exact iOS 18.2 and 26.1 Depth Effect rules (0.041 and 0.281 clock overlap), Vision-before-BiRefNet cost gating, and $0.005 iOS 26 Spatial Scene previews.";

export const metadata: Metadata = {
  title: pageTitle,
  description: pageDescription,
  alternates: {
    canonical: SLUG,
  },
  openGraph: {
    type: "article",
    url: CANONICAL_URL,
    title: headline,
    description: pageDescription,
    siteName: APP_NAME,
    publishedTime: PUBLISHED_DATE,
    authors: ["Hash Studios"],
    images: [OG_IMAGE],
  },
  twitter: {
    card: "summary_large_image",
    title: headline,
    description: pageDescription,
    images: [OG_IMAGE.url],
  },
};

const articleSchema = {
  "@context": "https://schema.org",
  "@type": "Article",
  headline,
  description: pageDescription,
  url: CANONICAL_URL,
  mainEntityOfPage: {
    "@type": "WebPage",
    "@id": CANONICAL_URL,
  },
  image: [`${SITE_URL}${OG_IMAGE.url}`],
  datePublished: PUBLISHED_DATE,
  dateModified: PUBLISHED_DATE,
  inLanguage: "en",
  author: {
    "@type": "Organization",
    name: "Hash Studios",
    url: SITE_URL,
  },
  publisher: {
    "@type": "Organization",
    name: APP_NAME,
    url: SITE_URL,
    logo: {
      "@type": "ImageObject",
      url: `${SITE_URL}/assets/ios-288.png`,
    },
  },
};

const breadcrumbSchema = {
  "@context": "https://schema.org",
  "@type": "BreadcrumbList",
  itemListElement: [
    {
      "@type": "ListItem",
      position: 1,
      name: "Home",
      item: `${SITE_URL}/`,
    },
    {
      "@type": "ListItem",
      position: 2,
      name: headline,
      item: CANONICAL_URL,
    },
  ],
};

const link =
  "font-semibold text-neutral-900 underline decoration-accent underline-offset-4 hover:decoration-current dark:text-accent";
const prose = "mt-5 text-[1.0625rem] leading-[1.75] text-neutral-700 dark:text-neutral-300";
const h2Style = "text-2xl font-bold tracking-tight text-black sm:text-3xl dark:text-white";
const h3Style = "text-lg font-bold tracking-tight text-black sm:text-xl dark:text-white";
const inlineCode =
  "rounded-md border border-neutral-200 bg-white px-1.5 py-0.5 font-mono text-[0.875em] text-neutral-900 [overflow-wrap:anywhere] dark:border-white/10 dark:bg-white/10 dark:text-white";

const summaryFacts = [
  { label: "Auto-on cutoff", value: "T_AUTO (~0.041)", note: "Top 75% of clock box" },
  { label: "Menu-toggle cutoff", value: "T_MENU (~0.281)", note: "Top 75% of clock box" },
  { label: "Min confident mask", value: "> 2% of pixels", note: "Confidence >= 0.6" },
  { label: "Spatial depth cost", value: "~$0.005 / wall", note: "Depth Anything v2 via fal" },
];

const thresholdRows = [
  {
    range: "<= T_AUTO (~0.041)",
    badge: "Auto-on",
    badgeClass:
      "bg-emerald-100 text-emerald-900 ring-1 ring-emerald-700/20 dark:bg-emerald-500/15 dark:text-emerald-200 dark:ring-emerald-400/25",
    behavior: "Depth Effect enables automatically when you set the wallpaper.",
  },
  {
    range: "> T_AUTO and <= T_MENU (~0.281)",
    badge: "Menu-toggle",
    badgeClass:
      "bg-amber-100 text-amber-950 ring-1 ring-amber-700/20 dark:bg-amber-500/15 dark:text-amber-200 dark:ring-amber-400/25",
    behavior: "Depth Effect starts off, but stays enabled as a manual choice in the Lock Screen menu.",
  },
  {
    range: "> T_MENU (~0.281)",
    badge: "Blocked",
    badgeClass:
      "bg-rose-100 text-rose-950 ring-1 ring-rose-700/20 dark:bg-rose-500/15 dark:text-rose-200 dark:ring-rose-400/25",
    behavior: "Too much of the upper clock is occluded, so iOS grays out Depth Effect.",
  },
];

const decisionPseudocode = `1. subject_kind in {people, pets, sky}
2. fraction(mask >= 0.6) > 0.02
3. intersects(mask, clock_box) == true
4. top75_mean = mean(mask[top_75_percent(clock_box)])
   T_AUTO = 0.2 * clock_height / clock_width   (~0.0414 on iPhone 15 Pro)
   T_MENU = T_AUTO + 0.25 * (1 - T_AUTO)       (~0.2811 on iPhone 15 Pro)
   - if top75_mean <= T_AUTO -> DEPTH_AUTO
   - else if top75_mean <= T_MENU -> DEPTH_MENU
   - else -> DEPTH_UNAVAILABLE`;

const spatialSteps = [
  {
    step: "01",
    title: "Depth map generation (~$0.005 per wallpaper)",
    body: "On the backend, we run Depth Anything v2 via fal to produce a dense depth map for the image, at roughly half a cent per wallpaper.",
  },
  {
    step: "02",
    title: "Content-hashed storage in Cloudflare R2",
    body: "Once the depth map comes back, we shrink it, hash the result, and store it in Cloudflare R2 under the wallpaper ID plus that hash. If a rerun produces a different map, it gets a new URL, so caches never serve a stale one. Every user who previews the wallpaper loads the same stored map, so previews never trigger another inference call.",
  },
  {
    step: "03",
    title: "Real-time 3D tilt in a custom Flutter fragment shader",
    body: "When you open a wallpaper preview in Prism, the app fetches the image and its paired depth map and renders them through a custom fragment shader (shaders/spatial_tilt.frag). The shader reads the depth texture per pixel and shifts sample coordinates based on depth and tilt, producing a smooth, responsive 3D parallax preview right inside the app.",
  },
];

export default function IosDepthEffectStoryPage() {
  return (
    <>
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: JSON.stringify(articleSchema) }}
      />
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: JSON.stringify(breadcrumbSchema) }}
      />

      <Header surface="adaptive" />

      <main className="min-h-screen bg-neutral-100 pb-24 pt-32 text-neutral-900 dark:bg-base-900 dark:text-neutral-100">
        <article className="mx-auto w-full max-w-3xl px-4 sm:px-6 lg:px-8">
          <nav aria-label="Breadcrumb" className="flex flex-wrap items-center gap-2 text-sm text-neutral-600 dark:text-neutral-400">
            <a href="/" className={link}>
              Home
            </a>
            <span aria-hidden="true">/</span>
            <span>Engineering Story</span>
          </nav>

          <header className="mt-6">
            <p className="text-sm font-semibold text-neutral-700 dark:text-accent">
              iOS 18.2 &amp; iOS 26.1 Engineering Deep Dive
            </p>
            <h1 className="mt-3 text-balance text-3xl font-bold tracking-tight text-black sm:text-5xl sm:leading-[1.1] dark:text-white">
              {headline}
            </h1>
            <p className="mt-6 text-pretty text-lg font-medium leading-relaxed text-neutral-800 sm:text-xl sm:leading-relaxed dark:text-neutral-200">
              Every wallpaper app has a &ldquo;Depth Effect&rdquo; tag. Almost none of them check the four rules iOS
              actually uses to gray out the toggle. Here is the exact clock-overlap math inside iOS 18.2 and 26.1, how
              we run it at catalog scale without burning API bills, and how we built a $0.005-per-wall live 3D preview
              for iOS 26 Spatial Scenes.
            </p>
          </header>

          <dl className="mt-10 grid gap-px overflow-hidden rounded-3xl border border-neutral-200 bg-neutral-200 sm:grid-cols-2 dark:border-white/10 dark:bg-white/10">
            {summaryFacts.map((fact) => (
              <div key={fact.label} className="bg-white p-5 dark:bg-base-850">
                <dt className="text-xs font-semibold uppercase tracking-wide text-neutral-600 dark:text-neutral-400">
                  {fact.label}
                </dt>
                <dd className="mt-1.5 font-mono text-base font-bold text-black dark:text-white">{fact.value}</dd>
                <dd className="mt-1 text-xs text-neutral-600 dark:text-neutral-400">{fact.note}</dd>
              </div>
            ))}
          </dl>

          <div className="mt-12 border-t border-neutral-200 pt-10 dark:border-white/10">
            <p className={prose}>
              If you have ever spent twenty minutes customizing an iPhone Lock Screen, you know this loop.
            </p>
            <p className={prose}>
              You find a great photo in a wallpaper app with a &ldquo;Depth Effect&rdquo; badge on it. You save it to
              Photos, open the Lock Screen editor, pinch and drag until the framing looks right, tap the menu button,
              and stare at a grayed-out &ldquo;Depth Effect&rdquo; toggle. iOS gives no explanation. You nudge the
              wallpaper down a few millimeters. Still gray. You zoom in slightly. Suddenly the clock slides behind the
              subject. You breathe on the screen, it shifts a millimeter, and the effect disappears again.
            </p>
            <p className={prose}>
              Wallpaper apps usually handle Depth Effect tagging in one of two ways: a curator labels images by eye, or
              a backend script runs a generic background remover and tags anything with a foreground object. Both fail
              constantly. Human reviewers cannot predict every crop, and iOS is far stricter than &ldquo;this photo has
              a foreground subject.&rdquo;
            </p>
            <p className={prose}>
              We build{" "}
              <a href="/" className={link}>
                Prism
              </a>
              , an{" "}
              <a href="/open-source-android-wallpaper-app" className={link}>
                open-source (BSD 3-Clause)
              </a>{" "}
              Flutter wallpaper app for iOS and Android. When we added Depth Effect filtering and iOS 26 Spatial Scene
              previews, we did not want another badge that guesses and wastes a user&apos;s time. We wanted our pipeline
              to predict, before you ever save an image, whether iOS will actually layer your subject in front of the
              clock.
            </p>
            <p className={prose}>
              To do that, we stopped guessing and inspected what iOS 18.2 and iOS 26.1 actually do.
            </p>
          </div>

          <section aria-labelledby="four-rules-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="four-rules-heading" className={h2Style}>
              The Four Rules Inside iOS
            </h2>
            <p className={prose}>
              Apple does not document the exact acceptance criteria for Lock Screen Depth Effect. By decompiling the
              parallax and segmentation pipeline across iOS 18.2 and 26.1, specifically{" "}
              <code className={inlineCode}>PFParallaxLayoutNumericTextOverlapParameters.m</code>,{" "}
              <code className={inlineCode}>PISegmentationHelper.m</code>, and{" "}
              <code className={inlineCode}>PUParallaxLayerStackViewModel.m</code>, the mystery turns into four concrete
              checks.
            </p>
            <p className={prose}>Every single one has to pass.</p>

            <div className="mt-10 space-y-10">
              <div>
                <h3 className={h3Style}>1. The subject has to belong to a supported class</h3>
                <p className={prose}>
                  iOS does not trigger Depth Effect for arbitrary objects. Its segmentation helper checks for a subject
                  mask covering <strong className="font-semibold text-black dark:text-white">people, pets, or sky</strong>.
                </p>
                <p className={prose}>
                  This single rule explains half the &ldquo;why won&apos;t this work?&rdquo; posts on r/iOSsetups. A
                  crisp cutout of a sports car, a coffee cup, or a geometric sculpture can look like an obvious foreground
                  object to a human eye and to an off-the-shelf background remover. If the scene does not produce a
                  valid mask in iOS&apos;s supported subject categories, Depth Effect stays off.
                </p>
              </div>

              <div>
                <h3 className={h3Style}>2. The mask needs enough confident pixels</h3>
                <p className={prose}>
                  Once a supported subject mask exists, iOS checks its footprint and certainty:{" "}
                  <strong className="font-semibold text-black dark:text-white">
                    more than 2% of the image&apos;s pixels must have a mask confidence of at least{" "}
                    <code className={inlineCode}>0.6</code>
                  </strong>
                  .
                </p>
                <p className={prose}>
                  Distant silhouettes, thin outlines, or hazy cutouts with low segmentation confidence fail right here.
                  Even if the subject sits directly across the clock, a weak or tiny mask gets rejected before overlap
                  math even starts.
                </p>
              </div>

              <div>
                <h3 className={h3Style}>3. The mask has to touch the clock bounding box</h3>
                <p className={prose}>
                  If the subject sits cleanly below the Lock Screen time, there is nothing to composite in front of the
                  digits. The subject mask must intersect the clock box. That sounds obvious, yet naive &ldquo;has
                  foreground subject&rdquo; detectors ignore layout geometry completely and tag portraits where the
                  person&apos;s head ends an inch below the clock.
                </p>
              </div>

              <div>
                <h3 className={h3Style}>4. Coverage over the top 75% of the clock must stay under two exact thresholds</h3>
                <p className={prose}>
                  This is the rule behind the millimeter-sensitive flicker every iPhone user has fought with.
                </p>
                <p className={prose}>
                  iOS does not measure overlap across the whole clock box. It computes the{" "}
                  <strong className="font-semibold text-black dark:text-white">
                    mean mask coverage over the top 75% of the clock bounding box
                  </strong>
                  , then compares that number against two distinct thresholds:
                </p>

                <figure className="mt-8 rounded-3xl border border-neutral-200 bg-white p-5 sm:p-6 dark:border-white/10 dark:bg-base-850">
                  <div className="grid gap-6 sm:grid-cols-[minmax(0,220px)_minmax(0,1fr)] sm:items-center">
                    <div
                      aria-hidden="true"
                      className="mx-auto w-full max-w-[220px] rounded-2xl border border-neutral-200 bg-neutral-100 p-4 dark:border-white/10 dark:bg-base-900"
                    >
                      <div className="text-center text-[11px] font-semibold uppercase tracking-wider text-neutral-600 dark:text-neutral-400">
                        Clock bounding box
                      </div>
                      <div className="relative mt-3 overflow-hidden rounded-xl border border-neutral-300 bg-white dark:border-white/15 dark:bg-white/5">
                        <div className="border-b border-dashed border-accent bg-accent/10 px-3 py-4 text-center dark:bg-accent/15">
                          <span className="block font-sans text-4xl font-bold tracking-tight text-black dark:text-white">
                            10:09
                          </span>
                          <span className="mt-1 block text-[11px] font-semibold text-neutral-800 dark:text-neutral-200">
                            Top 75% measured
                          </span>
                        </div>
                        <div className="bg-neutral-50 px-3 py-2 text-center text-[11px] text-neutral-600 dark:bg-white/[0.03] dark:text-neutral-400">
                          Bottom 25% forgiving
                        </div>
                      </div>
                    </div>

                    <div>
                      <div className="text-sm font-semibold text-black dark:text-white">
                        Mean mask over top 75% of clock box
                      </div>
                      <p className="mt-1 text-xs leading-relaxed text-neutral-600 dark:text-neutral-400">
                        Scale from 0% to 100% occlusion across the upper three-quarters of the Lock Screen time.
                      </p>

                      <div className="mt-4 flex h-3 w-full overflow-hidden rounded-full bg-neutral-200 dark:bg-white/10">
                        <div className="h-full w-[4.1%] bg-emerald-600 dark:bg-emerald-400" title="Auto-on (<= 4.1%)" />
                        <div className="h-full w-[24%] bg-amber-500 dark:bg-amber-400" title="Menu-toggle (4.1% to 28.1%)" />
                        <div className="h-full flex-1 bg-rose-600 dark:bg-rose-400" title="Blocked (> 28.1%)" />
                      </div>

                      <div className="mt-3 grid grid-cols-3 gap-2 text-xs">
                        <div>
                          <div className="font-mono font-bold text-emerald-800 dark:text-emerald-300">&lt;= 0.041</div>
                          <div className="text-neutral-600 dark:text-neutral-400">Auto-on</div>
                        </div>
                        <div>
                          <div className="font-mono font-bold text-amber-900 dark:text-amber-300">0.041 - 0.281</div>
                          <div className="text-neutral-600 dark:text-neutral-400">Menu-toggle</div>
                        </div>
                        <div>
                          <div className="font-mono font-bold text-rose-800 dark:text-rose-300">&gt; 0.281</div>
                          <div className="text-neutral-600 dark:text-neutral-400">Blocked</div>
                        </div>
                      </div>
                    </div>
                  </div>
                  <figcaption className="mt-5 border-t border-neutral-200 pt-4 text-xs leading-relaxed text-neutral-600 dark:border-white/10 dark:text-neutral-400">
                    iOS only scores occlusion over the upper 75% of the clock box. Crossing{" "}
                    <code className={inlineCode}>T_AUTO</code> (~0.041) disables automatic activation; crossing{" "}
                    <code className={inlineCode}>T_MENU</code> (~0.281) grays out the Depth Effect toggle altogether.
                  </figcaption>
                </figure>

                <div className="mt-6 overflow-x-auto rounded-2xl border border-neutral-200 bg-white dark:border-white/10 dark:bg-base-850">
                  <table className="w-full min-w-[280px] border-collapse text-left text-sm">
                    <thead>
                      <tr className="border-b border-neutral-200 bg-neutral-50 dark:border-white/10 dark:bg-white/[0.03]">
                        <th className="px-4 py-3 font-semibold text-black dark:text-white">
                          Mean mask over top 75% of clock box
                        </th>
                        <th className="px-4 py-3 font-semibold text-black dark:text-white">What iOS does</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-neutral-200 dark:divide-white/10">
                      {thresholdRows.map((row) => (
                        <tr key={row.badge}>
                          <td className="px-4 py-3.5 align-top font-mono text-xs text-neutral-900 sm:text-sm dark:text-neutral-100">
                            {row.range}
                          </td>
                          <td className="px-4 py-3.5 align-top leading-relaxed text-neutral-700 dark:text-neutral-300">
                            <span className={`mr-2 inline-block rounded-full px-2.5 py-0.5 text-xs font-semibold ${row.badgeClass}`}>
                              {row.badge}
                            </span>
                            {row.behavior}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>

                <p className={prose}>
                  Look closely at why Apple designed it around the top 75% of the digits. Humans read numerals primarily
                  from their top halves and upper counters. If a mountain ridge or a dog&apos;s ears tuck across the
                  bottom quarter of the clock, &ldquo;10:09&rdquo; is still instantly readable. Once a subject creeps
                  into the upper three-quarters, legibility collapses quickly.
                </p>
                <p className={prose}>
                  Those two thresholds also explain a quirk iPhone users have noticed for years without a name for it:
                  why some wallpapers magically tuck the clock behind the subject the moment you pick them, while others
                  load flat and only turn on when you open the menu and tap Depth Effect yourself. The cutoff between
                  &ldquo;automatic&rdquo; and &ldquo;manual toggle&rdquo; is around 4.1% mean coverage over the top 75%
                  of the clock box. The hard cutoff where iOS refuses the toggle altogether is around 28.1%.
                </p>
                <p className={prose}>
                  Both numbers are rounded, and both come from the shape of the clock box.{" "}
                  <code className={inlineCode}>T_AUTO</code> is 0.2 times the box height divided by its width, and{" "}
                  <code className={inlineCode}>T_MENU</code> adds a quarter of what is left above it. The values here
                  are for the standard clock on an iPhone 15 Pro (338 x 70 pt). The tall clock in iOS 26 can tolerate
                  more overlap, so our tiers can be strict there.
                </p>
                <p className={prose}>Put all four checks together and the decision function is clean:</p>

                <pre className="mt-5 overflow-x-auto rounded-2xl border border-neutral-800 bg-neutral-950 p-5 font-mono text-xs leading-relaxed text-neutral-100 sm:text-sm">
                  <code>{decisionPseudocode}</code>
                </pre>
              </div>
            </div>
          </section>

          <section aria-labelledby="cost-gating-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="cost-gating-heading" className={h2Style}>
              Running the Detector Without Burning API Bills
            </h2>
            <p className={prose}>
              Knowing the rules is half the work. Running them across an entire wallpaper catalog without blowing up
              inference costs is the other half.
            </p>
            <p className={prose}>
              High-resolution foreground segmentation models are not cheap when you run them blindly on every upload. In
              a wallpaper app, huge parts of the catalog are true-black AMOLED abstracts, typography, architecture, and
              minimal gradients. Running a heavy segmentation model on an abstract gradient just to discover there is no
              person, pet, or sky in it is pure waste.
            </p>
            <p className={prose}>Our backend detector splits the job into two stages:</p>

            <ol className="mt-6 grid gap-4 sm:grid-cols-2">
              <li className="rounded-3xl border border-neutral-200 bg-white p-6 dark:border-white/10 dark:bg-base-850">
                <div className="text-xs font-semibold uppercase tracking-wide text-neutral-600 dark:text-accent">
                  Stage 1: Gatekeeper
                </div>
                <h3 className="mt-2 text-lg font-bold text-black dark:text-white">Cheap classification pass first</h3>
                <p className="mt-3 text-sm leading-relaxed text-neutral-700 dark:text-neutral-300">
                  Every candidate image goes through a Vision pass first to check whether a supported subject kind
                  (people, pets, or sky) is actually present. If nothing matches, the pipeline stops immediately and
                  records the wallpaper as not eligible for Depth Effect.
                </p>
              </li>
              <li className="rounded-3xl border border-neutral-200 bg-white p-6 dark:border-white/10 dark:bg-base-850">
                <div className="text-xs font-semibold uppercase tracking-wide text-neutral-600 dark:text-accent">
                  Stage 2: Overlap math
                </div>
                <h3 className="mt-2 text-lg font-bold text-black dark:text-white">High-resolution mask only on matches</h3>
                <p className="mt-3 text-sm leading-relaxed text-neutral-700 dark:text-neutral-300">
                  Only when Vision confirms a matching subject kind do we call BiRefNet on fal to generate the subject
                  mask. From that mask, we check pixel confidence (
                  <code className={inlineCode}>&gt;2%</code> of pixels at <code className={inlineCode}>&gt;= 0.6</code>
                  ), clock contact, and mean mask coverage over the top 75% of the clock box against{" "}
                  <code className={inlineCode}>T_AUTO</code> (~0.041) and <code className={inlineCode}>T_MENU</code>{" "}
                  (~0.281). For clock contact we are slightly stricter than a plain intersection: mean coverage over
                  the full clock box must be above <code className={inlineCode}>0.002</code>, so a few stray mask pixels
                  do not count as a touch.
                </p>
              </li>
            </ol>

            <p className={prose}>
              Gatekeeping BiRefNet behind Vision keeps costs predictable while preserving accurate mask edges where they
              actually matter: around hair, ears, horizons, and silhouettes crossing the Lock Screen time.
            </p>
          </section>

          <section aria-labelledby="spatial-scenes-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="spatial-scenes-heading" className={h2Style}>
              Previewing iOS 26 Spatial Scenes Before You Save
            </h2>
            <p className={prose}>
              iOS 26 introduced another Lock Screen feature with the exact same &ldquo;you only find out after you
              save&rdquo; problem:{" "}
              <strong className="font-semibold text-black dark:text-white">Spatial Scenes</strong>.
            </p>
            <p className={prose}>
              Tilt your phone on an iOS 26 Lock Screen and a compatible wallpaper shifts in subtle 3D parallax. When it
              works, foreground layers glide cleanly across the background. When a photo has flat depth or noisy edges,
              the effect looks muddy or barely moves at all. A static thumbnail in a wallpaper grid tells you nothing
              about which one you are about to download.
            </p>
            <p className={prose}>
              So we built a full Spatial Scene preview pipeline inside Prism so users can tilt their phone and judge the
              3D effect live before saving.
            </p>
            <p className={prose}>Here is how a wallpaper moves from upload to a live tilt preview on screen:</p>

            <ol className="mt-6 space-y-4">
              {spatialSteps.map((item) => (
                <li
                  key={item.step}
                  className="rounded-3xl border border-neutral-200 bg-white p-6 dark:border-white/10 dark:bg-base-850"
                >
                  <div className="flex items-baseline gap-3">
                    <span className="font-mono text-xs font-bold text-neutral-600 dark:text-accent">{item.step}</span>
                    <h3 className="text-base font-bold text-black sm:text-lg dark:text-white">{item.title}</h3>
                  </div>
                  <p className="mt-3 text-sm leading-relaxed text-neutral-700 sm:text-base dark:text-neutral-300">
                    {item.step === "03" ? (
                      <>
                        When you open a wallpaper preview in Prism, the app fetches the image and its paired depth map
                        and renders them through a custom fragment shader (
                        <code className={inlineCode}>shaders/spatial_tilt.frag</code>). The shader reads the depth
                        texture per pixel and shifts sample coordinates based on depth and tilt, producing a smooth,
                        responsive 3D parallax preview right inside the app.
                      </>
                    ) : (
                      item.body
                    )}
                  </p>
                </li>
              ))}
            </ol>

            <p className={prose}>
              That same depth map also ended up paying rent elsewhere in the app: our Watch Sets feature reuses the
              Spatial depth map&apos;s subject bounding box to smart-crop a matching Apple Watch face image from the
              phone wallpaper without needing a separate watch app.
            </p>
          </section>

          <section aria-labelledby="limitations-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="limitations-heading" className={h2Style}>
              Where Our Pipeline Still Disagrees With Apple
            </h2>
            <p className={prose}>
              Reverse-engineering platform rules gets you surprisingly close, not to 100%. Being honest about the edges
              matters, especially for anyone thinking about building something similar.
            </p>

            <div className="mt-8 space-y-8">
              <div>
                <h3 className={h3Style}>1. Open models are approximations of Apple&apos;s on-device segmenter</h3>
                <p className={prose}>
                  Our coverage thresholds match iOS 18.2 and 26.1 for the standard clock, but the mask we score comes from
                  Vision plus BiRefNet, not Apple&apos;s private on-device segmentation stack.
                </p>
                <p className={prose}>
                  In practice, BiRefNet is occasionally <em className="italic">better</em> or sharper at isolating thin
                  foreground edges than iOS, and occasionally more conservative. If a wallpaper lands solidly inside{" "}
                  <code className={inlineCode}>T_AUTO</code> (<code className={inlineCode}>&lt;= 0.041</code>) or
                  clearly above <code className={inlineCode}>T_MENU</code> (
                  <code className={inlineCode}>&gt; 0.281</code>), the prediction holds up reliably. When a subject
                  hovers right on the boundary of <code className={inlineCode}>0.041</code> or{" "}
                  <code className={inlineCode}>0.281</code>, a tiny disagreement in mask confidence along the top edge
                  of a head or roofline can flip a wallpaper from auto-on to menu-only, or from menu-only to disabled on
                  a real device.
                </p>
              </div>

              <div>
                <h3 className={h3Style}>2. Custom crops and Lock Screen widgets change the answer</h3>
                <p className={prose}>
                  Our detector evaluates the default Lock Screen framing. The moment a user pinches to zoom in the iOS
                  editor, the subject moves relative to the clock bounding box and{" "}
                  <code className={inlineCode}>top75_mean</code> changes. And if you place widgets directly under the
                  clock on iOS 16 to 18, Apple turns off Depth Effect regardless of how clean the segmentation is.
                </p>
              </div>

              <div>
                <h3 className={h3Style}>3. Our open gap in Spatial Scene scoring</h3>
                <p className={prose}>
                  There is one known flaw we have not solved yet:{" "}
                  <strong className="font-semibold text-black dark:text-white">
                    our Spatial Scene tiers do not yet account for the Lock Screen clock zone.
                  </strong>
                </p>
                <p className={prose}>
                  Right now, a wallpaper can score well for 3D depth separation and look dramatic in our tilt shader while
                  still putting busy, high-contrast foreground detail straight across the clock area. In other words, we
                  solved clock-zone geometry for Depth Effect, and we solved live 3D depth previews for Spatial Scenes,
                  but we have not yet unified clock-zone awareness into the Spatial tier scoring itself. That is still
                  on our list to fix.
                </p>
              </div>
            </div>
          </section>

          <section aria-labelledby="why-bother-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="why-bother-heading" className={h2Style}>
              Why Bother?
            </h2>
            <p className={prose}>
              None of this makes for flashy marketing copy. Most users will never read the name{" "}
              <code className={inlineCode}>PFParallaxLayoutNumericTextOverlapParameters.m</code> or care that{" "}
              <code className={inlineCode}>0.041</code> is the line between an automatic Depth Effect and a menu tap.
            </p>
            <p className={prose}>
              They just notice that when they tap a Depth Effect wallpaper in Prism, it works on the first try, and
              when they tilt their phone on a Spatial Scene preview, they already know how it will move on their Lock
              Screen before they save it.
            </p>
            <p className={prose}>
              That is the bar we try to hold across Prism. The app is open source under BSD 3-Clause, and you can
              browse the code or try Prism (&ldquo;Prism: Live &amp; AI Wallpapers 4K&rdquo; on the App Store and Google
              Play) at{" "}
              <a href="/" className={link}>
                prismwalls.com
              </a>
              .
            </p>
          </section>

          <section
            aria-labelledby="try-prism-heading"
            className="mt-16 rounded-3xl border border-neutral-200 bg-white p-6 sm:p-8 dark:border-white/10 dark:bg-base-850"
          >
            <h2 id="try-prism-heading" className="text-xl font-bold tracking-tight text-black sm:text-2xl dark:text-white">
              Try Prism or read the source
            </h2>
            <p className="mt-3 max-w-2xl text-sm leading-relaxed text-neutral-700 sm:text-base dark:text-neutral-300">
              Prism is open source under BSD 3-Clause. Try Depth Effect wallpapers and live Spatial Scene tilt previews
              in the app, or inspect the Flutter app and shader code on GitHub.
            </p>
            <div className="mt-6 flex flex-col gap-3 sm:flex-row sm:flex-wrap">
              <AppStoreLink href={APP_STORE_URL} />
              <PlayStoreLink href={PLAY_STORE_URL} />
              <a
                href={GITHUB_URL}
                target="_blank"
                rel="noopener noreferrer"
                className="inline-flex min-h-12 items-center justify-center gap-2.5 rounded-2xl border border-neutral-300 bg-white px-5 py-3 text-base font-semibold text-black transition-colors hover:bg-neutral-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent dark:border-white/15 dark:bg-white/5 dark:text-white dark:hover:bg-white/10"
              >
                <Github aria-hidden="true" className="size-5 shrink-0" strokeWidth={1.75} />
                Source on GitHub
              </a>
            </div>
            <p className="mt-5 text-sm text-neutral-600 dark:text-neutral-400">
              Explore more at{" "}
              <a href="/" className={link}>
                prismwalls.com
              </a>{" "}
              or read the{" "}
              <a href="/open-source-android-wallpaper-app" className={link}>
                open-source overview
              </a>
              .
            </p>
          </section>
        </article>
      </main>

      <div className="dark:bg-base-900">
        <Footer adaptive />
      </div>
    </>
  );
}
