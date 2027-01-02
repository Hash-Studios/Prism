import type { Metadata } from "next";
import { ArrowLeft, Github } from "lucide-react";
import { AppStoreLink, PlayStoreLink } from "@/components/download/play-store-link";
import { Footer } from "@/components/sections/footer";
import { Header } from "@/components/sections/header";
import { APP_NAME, APP_STORE_URL, GITHUB_URL, OG_IMAGE, PLAY_STORE_URL, SITE_URL } from "@/lib/site-config";

const SLUG = "/stories/fourth-wallpaper-cliff";
const CANONICAL_URL = `${SITE_URL}${SLUG}`;
const PUBLISHED_DATE = "2026-12-31";

const headline = "Why 40 Out of 76 Users Left on Their 4th Wallpaper (And What We Changed)";
const pageTitle = `Why 40 Out of 76 Users Left on Their 4th Wallpaper | ${APP_NAME}`;
const description =
  "How a 7,426-install viral spike and a save #4 paywall led Prism to ship upfront pricing, daily free saves, and lower prices in lower-income countries.";

export const metadata: Metadata = {
  title: pageTitle,
  description,
  alternates: { canonical: SLUG },
  openGraph: {
    type: "article",
    url: CANONICAL_URL,
    title: pageTitle,
    description,
    siteName: APP_NAME,
    publishedTime: PUBLISHED_DATE,
    authors: ["Hash Studios"],
    images: [OG_IMAGE],
  },
  twitter: {
    card: "summary_large_image",
    title: pageTitle,
    description,
    images: [OG_IMAGE.url],
  },
};

const articleSchema = {
  "@context": "https://schema.org",
  "@type": "Article",
  headline,
  description,
  url: CANONICAL_URL,
  mainEntityOfPage: {
    "@type": "WebPage",
    "@id": CANONICAL_URL,
  },
  image: [`${SITE_URL}${OG_IMAGE.url}`],
  datePublished: PUBLISHED_DATE,
  dateModified: PUBLISHED_DATE,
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
      item: SITE_URL,
    },
    {
      "@type": "ListItem",
      position: 2,
      name: headline,
      item: CANONICAL_URL,
    },
  ],
};

const linkClass =
  "font-semibold text-neutral-800 underline decoration-accent underline-offset-4 hover:decoration-current dark:text-accent";
const h2Class = "text-2xl font-bold tracking-tight text-black sm:text-3xl dark:text-white";
const h3Class = "text-xl font-bold tracking-tight text-black dark:text-white";
const bodyClass = "text-base leading-relaxed text-neutral-700 sm:text-[1.0625rem] sm:leading-[1.8] dark:text-neutral-300";

const heroStats = [
  {
    value: "40 of 76",
    label: "Stopped on save #4",
    detail: "52.6% left right after their 3 free welcome saves.",
  },
  {
    value: "7,426 / day",
    label: "Nov 29-30, 2021 spike",
    detail: "+4,192.5% above our 173/day baseline.",
  },
  {
    value: "18.8%",
    label: "Day-1 retention, early 2026",
    detail: "About 81% did not return the next day (~5% D7, ~3% D30).",
  },
  {
    value: "174 regions",
    label: "Pro on sale on Google Play",
    detail: "World Bank PPP reductions apply in lower-income countries.",
  },
];

const spikeRows = [
  {
    metric: "New users / day",
    peak: "7,426",
    after: "173 baseline",
    note: "+4,192.5% jump on Nov 29-30, 2021",
  },
  {
    metric: "Daily active users (DAU)",
    peak: "11,358",
    after: "500-800 (early 2026 est.)",
    note: "About 95% below the 2021 peak",
  },
  {
    metric: "Monthly active users (MAU)",
    peak: "44,248",
    after: "2,000-3,000 (early 2026 est.)",
    note: "37,022 unique devices at peak",
  },
  {
    metric: "Monthly revenue",
    peak: "~$600",
    after: "$0-$50 (2025-2026 est.)",
    note: "Dec 2021 peak was 100% one-time lifetime sales",
  },
];

const cohortMetrics = [
  { label: "Day-1 retention (early 2026)", value: "18.8%" },
  { label: "Day-7 retention (early 2026)", value: "~5%" },
  { label: "Day-30 retention (early 2026)", value: "~3%" },
  { label: "DAU / MAU (2022)", value: "5-8%" },
];

const firstEconomyFailures = [
  {
    number: "01",
    title: "There was no daily reason to open the app.",
    body: 'Wallpaper apps have a built-in frequency problem. Someone installs the app, finds a wallpaper they love, sets it on their home screen, and has zero reason to come back for two months. If your app only lives in the "I\'m bored of my background" moment, your retention curve will always look like a ski jump.',
  },
  {
    number: "02",
    title: "Our sharing loop silently broke.",
    body: "Firebase Dynamic Links broke, which quietly killed organic wallpaper sharing. People who wanted to send a wallpaper to a friend hit dead ends, cutting off our most natural referral path.",
  },
  {
    number: "03",
    title: "Lifetime-only pricing killed recurring revenue.",
    body: "That $600 peak in December 2021 was 100% one-time lifetime purchases. Selling lifetime access as your only option feels generous at launch, and users love it, until the viral spike ends. Every buyer pays once and uses your servers, storage, and curation for years. Once new installs cool down, your monthly revenue drops straight toward zero.",
  },
  {
    number: "04",
    title: "A quiet loophole hollowed out our ads.",
    body: 'In Economy v1, we had an ad-fallback loophole that effectively let users "download anyway" when an ad did not load or complete. Once a free path has an accidental bypass, the entire virtual economy stops making sense. Paying users feel silly, and the system generates neither revenue nor engagement.',
  },
  {
    number: "05",
    title: "Our pricing ignored where our users actually lived.",
    body: 'Between 50% and 88% of Prism\'s audience came from India. Charging flat US dollar prices to an India-heavy user base is a polite way of saying "this app is not priced for you."',
  },
];

const retentionBlocks = [
  {
    title: "Anonymous browsing on Android and iOS.",
    body: "People can open Prism and browse wallpapers before creating an account. No login wall on launch.",
  },
  {
    title: "Taste-quiz onboarding.",
    body: "Instead of dumping a generic grid on new users, we learn what styles they like right away so the first five minutes feel curated.",
  },
  {
    title: "Wall of the Day.",
    body: "A curated daily pick delivered via a 9 AM push notification, giving the app a calm, predictable daily pulse.",
  },
  {
    title: "7-day streaks with freezes.",
    body: "Returning builds momentum, and streak freezes mean missing one busy day does not wipe out your progress and make you quit.",
  },
  {
    title: "Daily quests, weekly drops, and live and AI wallpapers.",
    body: "Fresh formats and small daily goals so returning actually feels rewarding.",
  },
];

const economyV2Rules = [
  {
    title: "Few ads, with fixed limits",
    body: "Rewarded ads are opt-in (20 coins for the first one each UTC day, then 10, with 2x and 3x Coin Doubler events). We may also test a few other ads on some signed-in free accounts, with fixed limits on how often. Prism Pro has none of these test ads.",
  },
  {
    title: "Server-owned fairness",
    body: "Prism Coins, balances, and unlocks live on the server, not in client-side state. No loopholes, no client-trusted amounts.",
  },
  {
    title: "Separate currency from status",
    body: "Prism Coins are an engagement currency you earn and spend. XP and ranks are never spent. Spending coins on a wallpaper should feel good, never like you are throwing away your level or progress.",
  },
];

const sessionSteps = [
  { step: "Save #1", detail: "Test a wallpaper on the home screen", status: "Free welcome save" },
  { step: "Save #2", detail: "Try a second one to compare", status: "Free welcome save" },
  { step: "Save #3", detail: "Grab a third for the lock screen", status: "Free welcome save" },
  { step: "Save #4", detail: "~12 minutes after install, the gate slams shut", status: "40 of 76 users leave", alert: true },
];

const pricingRows = [
  {
    tier: "Monthly",
    usd: "$3.99",
    india: "₹99",
    notes: "Full Prism Pro access, billed monthly",
  },
  {
    tier: "Annual",
    usd: "$39.99",
    india: "₹999",
    notes: "Includes a 7-day free trial",
  },
  {
    tier: "Lifetime",
    usd: "$79.99",
    india: "₹1,999 (Google Play) / ₹2,999 (App Store)",
    notes: "One-time purchase, priced sustainably",
  },
];

const fairRules = [
  "Let people browse before signing in.",
  "Keep ads few and limited, and never put banners over the art.",
  "Show every price before the user commits.",
  "Give free users a real daily experience, not a locked showroom.",
  "Charge for abundance, speed, and premium formats, not to stop annoying the user.",
];

const indieLessons = [
  {
    number: "1",
    title: "Fix Day 1 before chasing Day 0.",
    body: "Going from 173 to 7,426 installs in a day felt amazing and left us almost exactly where we started. Retention multiplies growth; without it, virality evaporates.",
  },
  {
    number: "2",
    title: "Audit the exact tap where new users stall.",
    body: "Our real cliff was not install, onboarding, or sign-up. It was save #4. One specific screen can quietly erase half your engaged cohort.",
  },
  {
    number: "3",
    title: "Never make users spend their status.",
    body: "Separate spendable currency (coins) from permanent progression (XP and ranks). People enjoy spending coins; nobody enjoys watching their rank drop.",
  },
  {
    number: "4",
    title: "Price for the map you have, not the map you want.",
    body: "If 50% to 88% of your users live in price-sensitive markets, flat USD pricing is leaving both revenue and goodwill on the table. World Bank PPP tiers are worth the afternoon it takes to configure them.",
  },
  {
    number: "5",
    title: "Show the price before the user falls in love with the item.",
    body: "Surprise paywalls burn more trust than high prices ever will.",
  },
];

export default function FourthWallpaperCliffStoryPage() {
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

      <main className="min-h-screen bg-neutral-100 pb-24 pt-32 dark:bg-base-900">
        <article className="mx-auto w-full max-w-3xl px-4 sm:px-6 lg:px-8">
          <nav aria-label="Breadcrumb" className="mb-8">
            <a
              href="/"
              className="inline-flex items-center gap-2 text-sm font-semibold text-neutral-700 transition-colors hover:text-black dark:text-neutral-300 dark:hover:text-white"
            >
              <ArrowLeft aria-hidden="true" className="size-4 shrink-0" />
              Prism Wallpapers
            </a>
          </nav>

          <header>
            <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm font-semibold text-neutral-700 dark:text-neutral-300">
              <span className="rounded-full bg-accent/15 px-3 py-1 text-xs font-semibold tracking-wide text-neutral-900 dark:text-accent">
                Founder Note
              </span>
              <span>Hash Studios</span>
              <span aria-hidden="true" className="text-neutral-400 dark:text-neutral-600">
                /
              </span>
              <time dateTime={PUBLISHED_DATE}>December 2026</time>
              <span aria-hidden="true" className="text-neutral-400 dark:text-neutral-600">
                /
              </span>
              <span>Prism v3.43.1</span>
            </div>

            <h1 className="mt-5 text-balance text-3xl font-bold tracking-tight text-black sm:text-5xl sm:leading-[1.1] dark:text-white">
              {headline}
            </h1>

            <div className="mt-8 space-y-5">
              <p className={bodyClass}>
                In late 2026, we pulled a funnel report for Prism and stared at one line until it hurt.
              </p>
              <p className={bodyClass}>
                Seventy-six new users had finished their three free welcome saves and tapped to save a fourth wallpaper.
                At that tap, they hit our price gate.
              </p>
              <p className="text-lg font-semibold leading-relaxed text-black sm:text-xl dark:text-white">
                Forty of them stopped dead and left.
              </p>
              <p className={bodyClass}>
                More than half of our most engaged new users walked out on their fourth wallpaper. Not because the art
                was bad. Not because they refused to pay for apps. They left because we put a wall in front of them ten
                minutes after install, long before we had earned a place in their daily routine.
              </p>
              <p className={bodyClass}>
                I build Prism (&quot;Prism: Live &amp; AI Wallpapers 4K&quot;) at Hash Studios. It is an open-source,{" "}
                <a href={`${GITHUB_URL}/blob/master/LICENSE.txt`} target="_blank" rel="noopener noreferrer" className={linkClass}>
                  BSD 3-Clause
                </a>{" "}
                Flutter wallpaper app for Android and iOS. Over its lifetime, 222,000 new users have installed Prism, and
                164,000 of them returned at least once (a 74% lifetime return rate). On paper, that looks like a healthy
                consumer app.
              </p>
              <p className={bodyClass}>
                In reality, Prism has been a five-year crash course in how easy it is to lose users you already won, how
                fragile indie monetization really is, and why small pricing decisions matter far more than viral spikes.
              </p>
              <p className={bodyClass}>Here are the real numbers, what broke, and what we rebuilt.</p>
            </div>
          </header>

          <dl
            aria-label="Key numbers from this story"
            className="mt-12 grid gap-px overflow-hidden rounded-3xl border border-neutral-200 bg-neutral-200 sm:grid-cols-2 dark:border-white/10 dark:bg-white/10"
          >
            {heroStats.map((stat) => (
              <div key={stat.label} className="bg-white p-5 sm:p-6 dark:bg-base-850">
                <dt className="text-sm font-medium text-neutral-600 dark:text-neutral-400">{stat.label}</dt>
                <dd className="mt-1 text-2xl font-bold tracking-tight tabular-nums text-black sm:text-3xl dark:text-white">
                  {stat.value}
                </dd>
                <dd className="mt-2 text-sm leading-relaxed text-neutral-600 dark:text-neutral-400">{stat.detail}</dd>
              </div>
            ))}
          </dl>

          <section aria-labelledby="viral-spike-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="viral-spike-heading" className={h2Class}>
              The viral spike that taught us the wrong lesson
            </h2>
            <div className="mt-6 space-y-5">
              <p className={bodyClass}>
                If you want to see how misleading top-of-funnel growth can be, look at November 29-30, 2021.
              </p>
              <p className={bodyClass}>
                Our normal baseline back then was 173 new users a day. Over those two days, a viral wave hit and brought
                7,426 new users in a single day, a 4,192.5% jump above baseline.
              </p>
              <p className={bodyClass}>
                For a few weeks, the dashboard looked incredible: 11,358 daily active users at the peak, 44,248 monthly
                active users, 37,022 unique devices, and around $600 in revenue in December 2021, our highest month ever.
                Then, within a few months, almost all of it was gone.
              </p>
            </div>

            <div className="mt-8 overflow-hidden rounded-3xl border border-neutral-200 bg-white dark:border-white/10 dark:bg-base-850">
              <div className="overflow-x-auto">
                <table className="w-full min-w-[480px] border-collapse text-left text-sm">
                  <thead>
                    <tr className="border-b border-neutral-200 bg-neutral-50 text-xs font-semibold uppercase tracking-wide text-neutral-600 dark:border-white/10 dark:bg-white/[0.03] dark:text-neutral-400">
                      <th scope="col" className="px-5 py-3.5">Metric</th>
                      <th scope="col" className="px-5 py-3.5">Peak (Nov-Dec 2021)</th>
                      <th scope="col" className="px-5 py-3.5">After spike</th>
                      <th scope="col" className="px-5 py-3.5">Context</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-neutral-200 dark:divide-white/10">
                    {spikeRows.map((row) => (
                      <tr key={row.metric}>
                        <th scope="row" className="px-5 py-4 font-semibold text-black dark:text-white">
                          {row.metric}
                        </th>
                        <td className="px-5 py-4 font-semibold tabular-nums text-black dark:text-white">{row.peak}</td>
                        <td className="px-5 py-4 tabular-nums text-neutral-700 dark:text-neutral-300">{row.after}</td>
                        <td className="px-5 py-4 text-neutral-600 dark:text-neutral-400">{row.note}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              <dl className="grid grid-cols-2 gap-px border-t border-neutral-200 bg-neutral-200 sm:grid-cols-4 dark:border-white/10 dark:bg-white/10">
                {cohortMetrics.map((item) => (
                  <div key={item.label} className="flex flex-col justify-between bg-neutral-50 px-5 py-4 dark:bg-base-900/60">
                    <dt className="text-xs font-medium text-neutral-600 dark:text-neutral-400">{item.label}</dt>
                    <dd className="mt-1 text-lg font-bold tabular-nums text-black dark:text-white">{item.value}</dd>
                  </div>
                ))}
              </dl>
            </div>

            <div className="mt-8 space-y-5">
              <p className={bodyClass}>
                In 2022, after the spike, DAU/MAU sat at 5-8%. By early 2026, we estimated roughly 500-800 DAU and
                2,000-3,000 MAU. Monthly revenue dropped to $0-$50. We do not have a retention curve for the 2021 spike
                itself, but when we measured retention in early 2026, the leak was obvious: Day-1 retention was 18.8%,
                Day-7 was around 5%, and Day-30 was around 3%.
              </p>
              <p className={bodyClass}>
                About 81% of new users in that early-2026 measurement did not return the next day.
              </p>
              <p className={bodyClass}>
                A viral spike on top of retention like that does not build a business. It just burns through your
                potential audience at high speed and leaves you with a bigger hosting bill.
              </p>
            </div>
          </section>

          <section aria-labelledby="first-economy-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="first-economy-heading" className={h2Class}>
              Five reasons our first economy failed
            </h2>
            <p className={`mt-6 ${bodyClass}`}>
              When we audited why almost everyone drifted away and why revenue dried up after December 2021, it came down
              to five structural mistakes.
            </p>
            <ol className="mt-8 space-y-5">
              {firstEconomyFailures.map((item) => (
                <li
                  key={item.number}
                  className="rounded-3xl border border-neutral-200 bg-white p-6 dark:border-white/10 dark:bg-base-850"
                >
                  <div className="flex items-baseline gap-3">
                    <span className="text-sm font-bold tabular-nums text-neutral-500 dark:text-accent">
                      {item.number}
                    </span>
                    <h3 className="text-lg font-bold tracking-tight text-black dark:text-white">{item.title}</h3>
                  </div>
                  <p className={`mt-3 ${bodyClass}`}>{item.body}</p>
                </li>
              ))}
            </ol>
          </section>

          <section aria-labelledby="retention-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="retention-heading" className={h2Class}>
              Building retention before chasing growth
            </h2>
            <p className={`mt-6 ${bodyClass}`}>
              Instead of trying to manufacture another viral day, we decided to fix the bucket first. That meant giving
              someone a real, honest reason to open Prism tomorrow morning without spamming them.
            </p>
            <p className={`mt-5 ${bodyClass}`}>We built the retention layer piece by piece:</p>
            <ul className="mt-6 space-y-4">
              {retentionBlocks.map((item) => (
                <li key={item.title} className={`flex gap-3.5 ${bodyClass}`}>
                  <span aria-hidden="true" className="mt-2.5 size-1.5 shrink-0 rounded-full bg-accent" />
                  <span>
                    <strong className="font-semibold text-black dark:text-white">{item.title}</strong> {item.body}
                  </span>
                </li>
              ))}
            </ul>
            <p className={`mt-6 ${bodyClass}`}>
              Once the product gave people a reason to come back, we rebuilt the economy from scratch.
            </p>
          </section>

          <section aria-labelledby="economy-v2-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="economy-v2-heading" className={h2Class}>
              Economy v2: server-owned, light on ads, and still one step too harsh
            </h2>
            <p className={`mt-6 ${bodyClass}`}>
              In a wallpaper app, the artwork is the hero. Covering 4K photography and illustrations with banner ads or
              interrupting every third scroll with a full-screen interstitial destroys the exact thing people came for.
            </p>
            <p className={`mt-5 ${bodyClass}`}>So Economy v2 started with three hard rules:</p>

            <div className="mt-6 grid gap-4 sm:grid-cols-3">
              {economyV2Rules.map((rule) => (
                <div
                  key={rule.title}
                  className="rounded-3xl border border-neutral-200 bg-white p-5 dark:border-white/10 dark:bg-base-850"
                >
                  <h3 className="text-base font-bold tracking-tight text-black dark:text-white">{rule.title}</h3>
                  <p className="mt-2.5 text-sm leading-relaxed text-neutral-600 dark:text-neutral-300">{rule.body}</p>
                </div>
              ))}
            </div>

            <div className="mt-8 space-y-5">
              <p className={bodyClass}>
                It was a much cleaner system than v1. And yet, in November and December 2026, we hit the 40-out-of-76
                cliff.
              </p>
              <p className={bodyClass}>Here is why that happened.</p>
              <p className={bodyClass}>
                New users received three free welcome saves. That sounded generous on paper. In practice, three saves
                happen in a single ten-minute first session. You save one wallpaper to test it on your home screen. You
                save a second one to compare. You grab a third for your lock screen.
              </p>
              <p className={bodyClass}>Then you tap a fourth wallpaper, and the gate slams shut.</p>
            </div>

            <ol
              aria-label="First-session save funnel"
              className="mt-8 grid gap-px overflow-hidden rounded-3xl border border-neutral-200 bg-neutral-200 sm:grid-cols-2 dark:border-white/10 dark:bg-white/10"
            >
              {sessionSteps.map((item) => (
                <li
                  key={item.step}
                  className={
                    item.alert
                      ? "bg-accent/10 p-5 dark:bg-accent/15"
                      : "bg-white p-5 dark:bg-base-850"
                  }
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-sm font-bold text-black dark:text-white">{item.step}</span>
                    <span
                      className={
                        item.alert
                          ? "rounded-full bg-black px-2.5 py-0.5 text-xs font-semibold text-white dark:bg-accent dark:text-black"
                          : "text-xs font-medium text-neutral-600 dark:text-neutral-400"
                      }
                    >
                      {item.status}
                    </span>
                  </div>
                  <p className="mt-2 text-sm leading-relaxed text-neutral-700 dark:text-neutral-300">{item.detail}</p>
                </li>
              ))}
            </ol>

            <p className={`mt-8 ${bodyClass}`}>
              At that moment, the user has owned Prism for twelve minutes. They have not received a single 9 AM Wall of
              the Day. They have not seen a weekly drop. They have not built a streak or earned a coin. Asking them to
              pull out a credit card or start watching rewarded ads ten minutes into their first visit turned exploration
              into a hard stop. Forty out of seventy-six people simply closed the app.
            </p>
          </section>

          <section aria-labelledby="changes-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="changes-heading" className={h2Class}>
              What we changed in v3.42.0 and v3.43.0
            </h2>
            <p className={`mt-6 ${bodyClass}`}>
              Looking at that single drop-off point changed how we thought about free access and price transparency. We
              shipped two targeted fixes back to back.
            </p>

            <div className="mt-10 space-y-10">
              <div>
                <h3 className={h3Class}>1. Upfront pricing before intent (v3.42.0)</h3>
                <div className="mt-4 space-y-4">
                  <p className={bodyClass}>
                    Previously, you could browse, pick a wallpaper, decide you wanted it, tap Set, Download, or Edit, and
                    only then find out what it cost. That feels like a bait-and-switch, even when it is unintentional.
                  </p>
                  <p className={bodyClass}>
                    In v3.42.0, we put the exact cost upfront before the user taps Set, Download, or Edit. When people
                    know the price before they invest attention, there is no ambush.
                  </p>
                </div>
              </div>

              <div>
                <h3 className={h3Class}>2. One free standard wallpaper every UTC day (v3.43.0)</h3>
                <div className="mt-4 space-y-4">
                  <p className={bodyClass}>
                    After the three welcome saves are used, every user now gets one free standard wallpaper save every
                    UTC day.
                  </p>
                  <p className={bodyClass}>
                    No ad to watch first. No countdown dark pattern. No &quot;invite 3 friends to unlock.&quot;
                  </p>
                  <p className={bodyClass}>
                    This single change aligned our retention goal with our monetization goal:
                  </p>
                  <ul className="space-y-3 pt-1">
                    <li className={`flex gap-3.5 ${bodyClass}`}>
                      <span aria-hidden="true" className="mt-2.5 size-1.5 shrink-0 rounded-full bg-accent" />
                      <span>
                        <strong className="font-semibold text-black dark:text-white">
                          Casual users never hit a permanent dead end.
                        </strong>{" "}
                        Even if you never spend a cent, Prism is genuinely useful every single day. That brings people
                        back tomorrow, which is how habits form.
                      </span>
                    </li>
                    <li className={`flex gap-3.5 ${bodyClass}`}>
                      <span aria-hidden="true" className="mt-2.5 size-1.5 shrink-0 rounded-full bg-accent" />
                      <span>
                        <strong className="font-semibold text-black dark:text-white">
                          Power users have clear, fair paths.
                        </strong>{" "}
                        If you want to save five wallpapers in one sitting, or grab live and AI wallpapers without
                        waiting, you can spend Prism Coins earned through quests, streaks, and optional rewarded ads, or
                        upgrade to Prism Pro.
                      </span>
                    </li>
                  </ul>
                </div>
              </div>

              <div>
                <h3 className={h3Class}>3. Honest, localized Prism Pro pricing</h3>
                <p className={`mt-4 ${bodyClass}`}>
                  We replaced our old lifetime-only model with a full tier structure. Pro is on sale in 174 regions on
                  Google Play, and World Bank purchasing power parity (PPP) data sets lower prices in lower-income
                  countries. India keeps its own local prices:
                </p>

                <div className="mt-6 overflow-hidden rounded-3xl border border-neutral-200 bg-white dark:border-white/10 dark:bg-base-850">
                  <div className="overflow-x-auto">
                    <table className="w-full min-w-[480px] border-collapse text-left text-sm">
                      <thead>
                        <tr className="border-b border-neutral-200 bg-neutral-50 text-xs font-semibold uppercase tracking-wide text-neutral-600 dark:border-white/10 dark:bg-white/[0.03] dark:text-neutral-400">
                          <th scope="col" className="px-5 py-3.5">Prism Pro tier</th>
                          <th scope="col" className="px-5 py-3.5">US price</th>
                          <th scope="col" className="px-5 py-3.5">India price</th>
                          <th scope="col" className="px-5 py-3.5">Notes</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-neutral-200 dark:divide-white/10">
                        {pricingRows.map((row) => (
                          <tr key={row.tier}>
                            <th scope="row" className="px-5 py-4 font-semibold text-black dark:text-white">
                              {row.tier}
                            </th>
                            <td className="px-5 py-4 font-semibold tabular-nums text-black dark:text-white">
                              {row.usd}
                            </td>
                            <td className="px-5 py-4 tabular-nums text-neutral-700 dark:text-neutral-300">
                              {row.india}
                            </td>
                            <td className="px-5 py-4 text-neutral-600 dark:text-neutral-400">{row.notes}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>

                <p className={`mt-6 ${bodyClass}`}>
                  We kept Lifetime because some people genuinely hate subscriptions and want to buy software once. This
                  time, it is priced sustainably instead of acting as an underpriced giveaway that starves the app. And
                  with local pricing, a user in India is no longer asked to pay a US-calibrated price just to customize
                  their phone.
                </p>
              </div>
            </div>
          </section>

          <section aria-labelledby="dark-patterns-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="dark-patterns-heading" className={h2Class}>
              Dark patterns vs. fair monetization
            </h2>
            <div className="mt-6 space-y-5">
              <p className={bodyClass}>
                If you read most mobile growth threads, you get the same script: force sign-in on screen one, show a hard
                paywall before the user sees the app, hide the close button in low-contrast gray, run interstitials every
                few taps, and treat churn as a volume problem you solve with more paid ads.
              </p>
              <p className={bodyClass}>
                That playbook can squeeze short-term revenue out of an install spike. It also builds software that users
                resent and uninstall the second they find an alternative.
              </p>
              <p className={bodyClass}>
                Because Prism is{" "}
                <a href="/open-source-android-wallpaper-app" className={linkClass}>
                  open-source under BSD 3-Clause
                </a>
                , anyone can read how our client works. You cannot hide sloppy incentives behind a black box, and
                honestly, you should not want to. Building indie software you are proud to keep maintaining for five
                years requires an economy you can explain to a user in plain English without getting defensive.
              </p>
              <p className={bodyClass}>Our rules are simple now:</p>
            </div>
            <ul className="mt-5 space-y-3 rounded-3xl border border-neutral-200 bg-white p-6 dark:border-white/10 dark:bg-base-850">
              {fairRules.map((rule) => (
                <li key={rule} className={`flex gap-3.5 ${bodyClass}`}>
                  <span aria-hidden="true" className="mt-2.5 size-1.5 shrink-0 rounded-full bg-accent" />
                  <span>{rule}</span>
                </li>
              ))}
            </ul>
          </section>

          <section aria-labelledby="lessons-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="lessons-heading" className={h2Class}>
              Five lessons any indie app maker can steal
            </h2>
            <p className={`mt-6 ${bodyClass}`}>
              If you are building a consumer mobile app and staring at a stubborn leak in your funnel, these are the five
              things Prism&apos;s numbers taught us the hard way:
            </p>
            <ol className="mt-8 space-y-4">
              {indieLessons.map((lesson) => (
                <li
                  key={lesson.number}
                  className="rounded-3xl border border-neutral-200 bg-white p-6 dark:border-white/10 dark:bg-base-850"
                >
                  <div className="flex items-baseline gap-3">
                    <span className="text-sm font-bold tabular-nums text-neutral-500 dark:text-accent">
                      0{lesson.number}
                    </span>
                    <h3 className="text-lg font-bold tracking-tight text-black dark:text-white">{lesson.title}</h3>
                  </div>
                  <p className={`mt-2.5 ${bodyClass}`}>{lesson.body}</p>
                </li>
              ))}
            </ol>
          </section>

          <section aria-labelledby="now-heading" className="mt-16 border-t border-neutral-200 pt-12 dark:border-white/10">
            <h2 id="now-heading" className={h2Class}>
              Where we are now
            </h2>
            <div className="mt-6 space-y-5">
              <p className={bodyClass}>
                As of December 2026, Prism is at v3.43.1. We are still a small independent team, the code is still
                open-source, and we are still watching every cohort closely.
              </p>
              <p className={bodyClass}>
                I do not have a hockey-stick MRR chart to wave around at the end of this post. What we have is a product
                that respects the person holding the phone, server-side rules that hold up, and numbers we actually
                understand.
              </p>
              <p className="text-lg font-semibold leading-relaxed text-black dark:text-white">
                If your own app has a sharp drop-off early in the funnel, look at the very first moment you tell a
                curious new user &quot;no.&quot; Odds are, you are saying it ten minutes too early.
              </p>
            </div>
          </section>

          <aside
            aria-labelledby="closing-note-heading"
            className="mt-16 rounded-3xl border border-neutral-200 bg-white p-6 sm:p-8 dark:border-white/10 dark:bg-base-850"
          >
            <h2 id="closing-note-heading" className="text-xl font-bold tracking-tight text-black dark:text-white">
              Try Prism or inspect the code
            </h2>
            <p className="mt-3 text-sm leading-relaxed text-neutral-600 sm:text-base dark:text-neutral-300">
              Prism is free to browse without signing in, backed by a BSD 3-Clause codebase on GitHub, and updated in
              the open. Read recent releases in the{" "}
              <a href="/changelog" className={linkClass}>
                changelog
              </a>{" "}
              or browse our{" "}
              <a href="/amoled-wallpapers" className={linkClass}>
                AMOLED wallpapers
              </a>
              .
            </p>
            <div className="mt-6 flex flex-col gap-3 sm:flex-row sm:flex-wrap">
              <PlayStoreLink href={PLAY_STORE_URL} />
              <AppStoreLink href={APP_STORE_URL} />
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
          </aside>
        </article>
      </main>

      <div className="dark:bg-base-900">
        <Footer adaptive />
      </div>
    </>
  );
}
