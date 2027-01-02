import { readFileSync } from "node:fs";
import { join } from "node:path";
import type { Metadata } from "next";
import {
  ArrowRight,
  ArrowUpRight,
  Clock,
  Eye,
  Folder,
  Github,
  Layers,
  Palette,
  ShieldCheck,
  SlidersHorizontal,
  Smartphone,
  Terminal,
} from "lucide-react";
import { AppStoreLink, PlayStoreLink } from "@/components/download/play-store-link";
import { Footer } from "@/components/sections/footer";
import { Header } from "@/components/sections/header";
import { TopicLinks } from "@/components/seo/topic-links";
import { readChangelog } from "@/lib/changelog";
import { seoMetadata } from "@/lib/seo-pages";
import { APP_STORE_URL, GITHUB_URL, OG_IMAGE, PLAY_STORE_URL, SITE_URL } from "@/lib/site-config";

function readAppVersion(): string {
  try {
    const pubspec = readFileSync(join(process.cwd(), "..", "pubspec.yaml"), "utf8");
    const match = /^version:\s*([^\s#]+)/m.exec(pubspec);
    if (match?.[1]) return match[1];
  } catch {
    // Fall back to latest changelog version if pubspec.yaml is unavailable.
  }
  const latest = readChangelog()[0]?.version ?? "v3.43.1";
  return latest.replace(/^v/, "");
}

const appVersion = readAppVersion();
const versionLabel = `v${appVersion}`;
const changelogReleases = new Map(readChangelog().map((release) => [release.slug, release]));

function releaseHref(slug: string): string {
  return changelogReleases.has(slug) ? `/changelog/${slug}` : "/changelog";
}

const LICENSE_URL = `${GITHUB_URL}/blob/master/LICENSE.txt`;
const FIRESTORE_RULES_URL = `${GITHUB_URL}/blob/master/firestore.rules`;
const FUNCTIONS_URL = `${GITHUB_URL}/tree/master/functions`;
const AD_POLICY_URL = `${GITHUB_URL}/blob/master/lib/features/ads/data/ad_experiment_policy.dart`;
const HOME_FIT_TEST_URL = `${GITHUB_URL}/blob/master/test/features/home_fit/home_fit_widgets_test.dart#L67-L75`;

const baseMetadata = seoMetadata("why-prism");
const socialTitle = "A Wallpaper App Built for People Who Hate Wallpaper Apps";

export const metadata: Metadata = {
  ...baseMetadata,
  openGraph: {
    type: "website",
    url: `${SITE_URL}/why-prism`,
    title: socialTitle,
    description:
      "Limited ads, and on Pro only videos you choose to watch. Upfront pricing before you tap. Full Flutter app, Cloud Functions, and Firestore rules open-sourced under BSD 3-Clause.",
    images: [OG_IMAGE],
  },
  twitter: {
    card: "summary_large_image",
    title: socialTitle,
    description:
      "Limited ads, only opt-in videos on Pro, 1 free daily save, Hide AI switch, on-device Home Screen fit checks, and BSD 3-Clause open-source code.",
    images: [OG_IMAGE.url],
  },
};

const factStrip = [
  { stat: "0", label: "Ads on Prism Pro that you did not choose to watch (limited ads on free accounts)" },
  { stat: "1 / day", label: "Free standard wallpaper save after 3 welcome saves" },
  { stat: "BSD 3-Clause", label: "Open-source Flutter app, Cloud Functions, rules, and site" },
  { stat: "222K+", label: "Lifetime users (100K+ Google Play downloads)" },
];

type ReceiptLink = { label: string; href: string; external?: boolean };

type AntiSlopItem = {
  index: string;
  never: string;
  instead: string;
  details?: string[];
  receipt: string;
  links: ReceiptLink[];
};

const antiSlopItems: AntiSlopItem[] = [
  {
    index: "01",
    never: "Never fills the gallery with banners or timed pop-ups",
    instead:
      "Rewarded videos play only when you choose to watch one for extra Prism Coins. We may also test a few other ads on some signed-in free accounts: at most one ad in the For You feed and one banner on the Rewards page per session, and one full-screen ad a day when you go back to browsing after using a wallpaper. Prism Pro has none of these test ads.",
    receipt:
      "The limits are in the source: read the ad policy to see who can get a test ad and how often.",
    links: [
      { label: "ad_experiment_policy.dart", href: AD_POLICY_URL, external: true },
      { label: "Privacy Policy", href: "/privacy" },
    ],
  },
  {
    index: "02",
    never: "Never hides the price until after you tap Download or Set",
    instead:
      "Every wallpaper shows its exact cost, or how many free saves you have left, right on the action before you tap Set, Download, or Edit. You start with 3 welcome saves and get 1 free standard wallpaper save every day. You can browse the entire catalog without creating an account on both Android and iOS.",
    receipt:
      "Upfront cost and free-save indicators shipped in v3.42.0. The 3 welcome saves + 1 free daily standard save policy shipped in v3.43.0.",
    links: [
      { label: "v3.42.0 release", href: releaseHref("v3-42-0") },
      { label: "v3.43.0 release", href: releaseHref("v3-43-0") },
    ],
  },
  {
    index: "03",
    never: "Never asks you to trust a black box with your data",
    instead:
      "The complete Flutter client, TypeScript Cloud Functions, Firestore security rules, and website live in public under the BSD 3-Clause license. Anyone can read what the client requests, what the server validates, and what Firestore stores.",
    receipt: "Audit the source code, Cloud Functions, and Firestore rules directly on GitHub before installing.",
    links: [
      { label: "LICENSE.txt", href: LICENSE_URL, external: true },
      { label: "firestore.rules", href: FIRESTORE_RULES_URL, external: true },
      { label: "functions/", href: FUNCTIONS_URL, external: true },
    ],
  },
  {
    index: "04",
    never: "Never tracks you first and asks for permission later",
    instead: "Privacy rules are enforced in code, not buried in marketing copy:",
    details: [
      "On iPhone and iPad, ads use no advertising identifier and stay non-personalized unless you explicitly tap Allow after launch.",
      "Fits your Home Screen checks how a wallpaper sits behind your icons strictly on your device. Your Home Screen screenshot never leaves your phone.",
      "Prism Wrapped share cards contain zero name, email address, or user ID.",
    ],
    receipt:
      "Non-personalized ATT behavior shipped in v3.36.0. On-device Fits your Home Screen isolation is enforced by automated tests that explicitly block HttpClient during the check.",
    links: [
      { label: "v3.36.0 release", href: releaseHref("v3-36-0") },
      { label: "home_fit_widgets_test.dart", href: HOME_FIT_TEST_URL, external: true },
    ],
  },
  {
    index: "05",
    never: "Never hides what a subscription costs or how often it bills",
    instead:
      "Prism Pro comes as Monthly ($3.99 US / ₹99 India), Annual ($39.99 US / ₹999 India with a 7-day trial), or one-time Lifetime ($79.99 US / ₹1,999 Google Play / ₹2,999 iOS). Some new customers are offered a Weekly plan ($4.99 US / ₹119 India) in place of Monthly. Prices adjust to local purchasing power using World Bank PPP across 174 regions. When Prism opens the trial offer page, it shows a plain timeline of what happens today, before renewal, and on billing day.",
    receipt:
      "The trial offer timeline shipped in v3.18.2. Exact regional pricing is visible in-app and in the store listing before any purchase sheet opens.",
    links: [
      { label: "v3.18.2 release", href: releaseHref("v3-18-2") },
      { label: "Full Free vs. Pro breakdown", href: "#free-vs-pro" },
    ],
  },
  {
    index: "06",
    never: "Never buries human photography under unlabeled AI spam",
    instead:
      "Community uploads go through human review. AI-generated wallpapers carry explicit AI model labels, and a built-in \"Hide AI\" switch lets you filter them out of your feed completely if you only want human-made work.",
    receipt: "Toggle \"Hide AI\" in the app or inspect any AI wallpaper detail sheet to see its model label.",
    links: [{ label: "Browse AMOLED gallery", href: "/amoled-wallpapers" }],
  },
];

const craftFeatures = [
  {
    icon: Palette,
    title: "True-black AMOLED & Material You",
    description:
      "Pure #000000 dark theme for OLED screens, custom accent colors, and Material You integration.",
    href: "/amoled-wallpapers",
    linkLabel: "AMOLED gallery",
  },
  {
    icon: Smartphone,
    title: "Fits your Home Screen (on-device)",
    description:
      "Test any wallpaper against a screenshot of your real icon layout without uploading your screenshot anywhere.",
    href: HOME_FIT_TEST_URL,
    linkLabel: "See offline test",
    external: true,
  },
  {
    icon: Layers,
    title: "Depth Effect & Spatial Scene checks",
    description:
      "Know before you save whether a wallpaper works cleanly with iOS Depth Effect and Spatial Scene framing.",
  },
  {
    icon: Eye,
    title: "Readability Tips",
    description:
      "Spot high-contrast clashes behind your status bar, clock, and icon labels before applying.",
  },
  {
    icon: ShieldCheck,
    title: "Human-reviewed uploads & Wall of the Day",
    description:
      "Reviewed submissions plus a daily editorial pick, not an unmoderated scraper dump.",
  },
  {
    icon: SlidersHorizontal,
    title: "AI transparency + Hide AI switch",
    description:
      "Every AI piece names the model used. Flip one switch to hide AI wallpapers entirely.",
  },
  {
    icon: Folder,
    title: "Folders & Watch Sets",
    description:
      "Organize walls into your own folders and keep matching sets for your smartwatch.",
  },
  {
    icon: Clock,
    title: "Auto-rotate & Shortcuts",
    description:
      "Schedule automatic wallpaper changes or trigger updates through system Shortcuts.",
  },
  {
    icon: Terminal,
    title: "MCP API",
    description:
      "Connect Prism to your scripts, workflows, or AI tools through its Model Context Protocol API.",
    href: "/mcp",
    linkLabel: "MCP docs",
  },
];

const freeVsProRows: Array<[string, string, string]> = [
  ["Browse full gallery without an account", "Yes (Android & iOS)", "Yes (Android & iOS)"],
  ["Ads you did not choose to watch", "Limited tests on some signed-in accounts", "None"],
  ["Welcome wallpaper saves", "3 included", "Unlimited"],
  ["Daily standard wallpaper saves", "1 free save every day", "Unlimited"],
  ["Upfront cost shown before Set, Download, or Edit", "Always", "Always"],
  ["Extra saves without paying", "Optional opt-in rewarded videos for Prism Coins", "Not needed"],
  ["Hide AI switch & AI model labels", "Included", "Included"],
  ["True-black AMOLED theme & Material You", "Included", "Included"],
  ["On-device Fits your Home Screen check", "Included", "Included"],
  ["Depth Effect, Spatial Scene & Readability checks", "Included", "Included"],
  ["7-day free trial", "N/A", "On the Annual plan, if you are eligible. The trial offer page shows a billing timeline"],
];

const pricingPlans = [
  {
    name: "Monthly",
    usPrice: "$3.99",
    usCadence: "/ month",
    indiaPrice: "₹99",
    indiaCadence: "/ month",
    note: "Cancel any time through Apple or Google.",
  },
  {
    name: "Annual",
    usPrice: "$39.99",
    usCadence: "/ year",
    indiaPrice: "₹999",
    indiaCadence: "/ year",
    note: "Includes a 7-day trial, if you are eligible. The trial offer page shows a full billing timeline (v3.18.2).",
  },
  {
    name: "Lifetime",
    usPrice: "$79.99",
    usCadence: "one-time",
    indiaPrice: "₹1,999 Play / ₹2,999 iOS",
    indiaCadence: "one-time",
    note: "Pay once, no recurring charge.",
  },
];

const comparisonRows: Array<{
  category: string;
  adHeavy: string;
  aiApp: string;
  prism: string;
}> = [
  {
    category: "Browsing experience",
    adHeavy: "Banner ads and full-screen interstitials between taps",
    aiApp: "Paywall pop-up on launch before you can browse",
    prism: "Limited, capped ads on some signed-in free accounts, only opt-in videos on Pro; browse without an account",
  },
  {
    category: "Free tier",
    adHeavy: "Unlimited low-friction taps, paid for with frequent forced ads",
    aiApp: "Usually locked behind a trial card or heavy watermarks",
    prism: "3 welcome saves, then 1 free standard save every day; optional rewarded videos for extra Coins",
  },
  {
    category: "Price transparency",
    adHeavy: "Mixed free/paid items, often unclear until tap",
    aiApp: "Weekly billing often hidden in small print",
    prism: "Exact price or remaining free saves shown before Set, Download, or Edit (v3.42.0)",
  },
  {
    category: "Pricing structure",
    adHeavy: "Ad-driven or standard flat subscription",
    aiApp: "Aggressive weekly or monthly recurring plans",
    prism: "Monthly (or Weekly for some new customers), Annual with a 7-day trial, or one-time Lifetime; PPP across 174 regions",
  },
  {
    category: "Content sourcing",
    adHeavy: "High-volume unmoderated uploads, frequent re-uploads and crops",
    aiApp: "Mostly or entirely synthetic AI feeds, rarely labeled",
    prism: "Human-reviewed uploads, Wall of the Day, AI model labels, plus a \"Hide AI\" switch",
  },
  {
    category: "Source code & auditability",
    adHeavy: "Closed source",
    aiApp: "Closed source",
    prism: "Open source (BSD 3-Clause): Flutter app, Cloud Functions, Firestore rules, and website",
  },
  {
    category: "Privacy verification",
    adHeavy: "Policy text only",
    aiApp: "Policy text only",
    prism:
      "Enforced in code and tests: non-personalized ATT default (v3.36.0), on-device Home Fit (HttpClient blocked in tests), zero PII on Wrapped cards",
  },
  {
    category: "Setup & power-user tools",
    adHeavy: "Basic download and set",
    aiApp: "Prompt box and download",
    prism:
      "On-device Home Screen fit, Depth Effect & Spatial Scene checks, Readability Tips, Folders, Auto-rotate/Shortcuts, Watch Sets, MCP API",
  },
];

const auditCards: Array<{
  tag: string;
  title: string;
  description: string;
  primaryHref: string;
  primaryLabel: string;
  external?: boolean;
  quickLinks?: ReceiptLink[];
}> = [
  {
    tag: "GITHUB / BSD-3-CLAUSE",
    title: "Full Source Code (BSD 3-Clause)",
    description:
      "The Flutter Android/iOS client, TypeScript Cloud Functions, Firestore security rules, website source, and the automated tests that block HttpClient during Fits your Home Screen checks.",
    primaryHref: GITHUB_URL,
    primaryLabel: "Browse the GitHub Repository",
    external: true,
    quickLinks: [
      { label: "LICENSE.txt", href: LICENSE_URL, external: true },
      { label: "firestore.rules", href: FIRESTORE_RULES_URL, external: true },
      { label: "home_fit_widgets_test.dart", href: HOME_FIT_TEST_URL, external: true },
    ],
  },
  {
    tag: "ROUTE /privacy",
    title: "Privacy Policy",
    description:
      "Plain-language breakdown of what is stored if you create an account, how non-personalized iOS ads behave before ATT permission (v3.36.0), and why Prism Wrapped cards strip name, email, and UID.",
    primaryHref: "/privacy",
    primaryLabel: "Read the Privacy Policy",
  },
  {
    tag: "ROUTE /changelog",
    title: "Release Changelog",
    description: `Exact version history behind every claim on this page, including transparent trial timelines (v3.18.2), iOS ATT discipline (v3.36.0), upfront cost displays (v3.42.0), and daily free saves (v3.43.0) through ${versionLabel}.`,
    primaryHref: "/changelog",
    primaryLabel: "View the Changelog",
    quickLinks: [
      { label: "v3.18.2", href: releaseHref("v3-18-2") },
      { label: "v3.36.0", href: releaseHref("v3-36-0") },
      { label: "v3.42.0", href: releaseHref("v3-42-0") },
      { label: "v3.43.0", href: releaseHref("v3-43-0") },
    ],
  },
  {
    tag: "ROUTE /mcp",
    title: "MCP Server & API",
    description:
      "How to query Prism programmatically using the Model Context Protocol for your own scripts, desktops, or automation setups.",
    primaryHref: "/mcp",
    primaryLabel: "Read the MCP Documentation",
    quickLinks: [{ label: "REST API docs", href: "/docs" }],
  },
];

const skepticFaqs = [
  {
    question: "Why does a wallpaper app have Pro or Prism Coins at all?",
    answer:
      "Hosting high-resolution wallpapers, running human review, maintaining iOS and Android builds, and paying cloud infrastructure costs real money. Most wallpaper apps cover that by flooding your screen with banner ads, forced interstitials, or hidden weekly charges. Prism covers it with optional Pro plans (including a one-time Lifetime option), opt-in rewarded videos if you want extra Coins without spending money, and a few capped ads on some signed-in free accounts.",
  },
  {
    question: "Do I have to create an account just to look around?",
    answer:
      "No. You can browse Prism without an account on both Android and iOS. You only need an account if you want features tied to a profile, purchases, or syncing.",
  },
  {
    question: "I hate AI wallpapers. Will my feed be full of them?",
    answer:
      "No. Every AI wallpaper in Prism is explicitly labeled with the model that made it, and you can flip the \"Hide AI\" switch to remove AI wallpapers from your browsing experience. Human uploads are reviewed before they go live.",
  },
  {
    question: "How can I be sure Fits your Home Screen does not upload my screenshot?",
    answer:
      "Your screenshot stays strictly on your device. Instead of relying on a promise in a privacy policy, Prism enforces this with automated tests that block HttpClient during the Home Screen fit flow. Because the app is open source under BSD 3-Clause, you can read both the implementation and the test yourself.",
  },
  {
    question: "What does Prism do with ad tracking on iPhone and iPad?",
    answer:
      "Since v3.36.0, iOS ads use no advertising identifier and are not personalized unless you explicitly tap Allow on the system prompt after launch. Tapping Allow does not change the limits on how many ads Prism can show, and on Prism Pro the only ads are rewarded videos you choose to watch.",
  },
  {
    question: "Will the 7-day Annual trial trick me into paying?",
    answer:
      "No. When Prism opens the trial offer page, it shows a clear timeline of what happens today, when the trial ends, and when billing begins (v3.18.2). Some new customers see a plan list with a Weekly option instead, where the Annual plan still states its trial but the timeline is not shown. Subscriptions are handled natively by Apple App Store or Google Play, so you can cancel in two taps through your store settings.",
  },
  {
    question: "Why is Lifetime ₹1,999 on Google Play and ₹2,999 on iOS in India?",
    answer:
      "App Store and Google Play have different pricing tiers and regional mapping rules. Rather than rounding Google Play up to match iOS, Prism keeps each platform's Lifetime price as fair as the store tier structure allows, and lists both numbers upfront so there are no surprises.",
  },
  {
    question: "If Prism is open source under BSD 3-Clause, what is actually in the repo?",
    answer:
      "The full Flutter client for Android and iOS, the TypeScript Cloud Functions, the Firestore security rules, and the website. You can inspect how pricing, privacy, and server-side checks work end to end.",
  },
];

const softwareApplicationSchema = {
  "@context": "https://schema.org",
  "@type": "SoftwareApplication",
  name: "Prism: Live & AI Wallpapers 4K",
  operatingSystem: "Android, iOS",
  applicationCategory: "PersonalizationApplication",
  softwareVersion: appVersion,
  license: "https://opensource.org/licenses/BSD-3-Clause",
  url: `${SITE_URL}/why-prism`,
  downloadUrl: [PLAY_STORE_URL, APP_STORE_URL],
  installUrl: `${SITE_URL}/download`,
  author: {
    "@type": "Organization",
    name: "Hash Studios",
    url: SITE_URL,
  },
  offers: [
    {
      "@type": "Offer",
      name: "Free",
      price: "0",
      priceCurrency: "USD",
      description: "Free download with 3 welcome saves and 1 free standard wallpaper save every day.",
    },
    {
      "@type": "Offer",
      name: "Prism Pro Monthly",
      price: "3.99",
      priceCurrency: "USD",
      description: "Optional monthly subscription ($3.99 US / ₹99 India; World Bank PPP across 174 regions).",
    },
    {
      "@type": "Offer",
      name: "Prism Pro Weekly",
      price: "4.99",
      priceCurrency: "USD",
      description: "Optional weekly subscription offered to some new customers in place of Monthly ($4.99 US / ₹119 India).",
    },
    {
      "@type": "Offer",
      name: "Prism Pro Annual",
      price: "39.99",
      priceCurrency: "USD",
      description: "Optional annual subscription with 7-day trial ($39.99 US / ₹999 India; World Bank PPP across 174 regions).",
    },
    {
      "@type": "Offer",
      name: "Prism Pro Lifetime",
      price: "79.99",
      priceCurrency: "USD",
      description: "One-time purchase ($79.99 US / ₹1,999 Google Play / ₹2,999 iOS India; World Bank PPP across 174 regions).",
    },
  ],
};

const faqSchema = {
  "@context": "https://schema.org",
  "@type": "FAQPage",
  mainEntity: skepticFaqs.map(({ question, answer }) => ({
    "@type": "Question",
    name: question,
    acceptedAnswer: {
      "@type": "Answer",
      text: answer,
    },
  })),
};

const inlineLink =
  "font-medium text-white underline decoration-white/35 underline-offset-4 transition-colors hover:decoration-accent focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent";

export default function WhyPrismPage() {
  return (
    <>
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: JSON.stringify(softwareApplicationSchema) }}
      />
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: JSON.stringify(faqSchema) }}
      />

      <Header surface="black" />

      <main className="min-h-screen bg-black pb-24 pt-32 text-white">
        <div className="mx-auto w-full max-w-6xl px-4 sm:px-6 lg:px-8">
          {/* Section 1: Hero + Verifiable Fact Strip */}
          <section aria-labelledby="hero-heading">
            <div className="max-w-[760px]">
              <p className="font-mono text-xs uppercase tracking-[0.14em] text-white/65">
                PRISM {versionLabel} / ANDROID &amp; IOS / BSD 3-CLAUSE OPEN SOURCE
              </p>
              <h1
                id="hero-heading"
                className="mt-4 text-balance text-4xl font-bold tracking-tight text-white sm:text-5xl lg:text-[3.35rem] lg:leading-[1.08]"
              >
                A Wallpaper App Built for People Who Hate Wallpaper Apps
              </h1>
              <p className="mt-6 text-pretty text-lg leading-relaxed text-white/80">
                Most wallpaper apps burn your patience in ten seconds. Banner ads crowd the gallery, full-screen video
                pop-ups block every third tap, weekly subscriptions hide behind a dark-pattern trial, and unlabeled AI
                spam floods the feed.
              </p>
              <p className="mt-4 text-pretty text-lg leading-relaxed text-white/80">
                Prism is built by Hash Studios to do the opposite. Few ads, with fixed limits, and on Pro only videos
                you choose to watch. Exact costs shown before you tap. And the full codebase, backend functions, and database security rules are public on
                GitHub so you do not have to take our word for it.
              </p>

              <div className="mt-8 flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-center">
                <a
                  href="#download"
                  className="inline-flex min-h-12 items-center justify-center gap-2 rounded-2xl bg-accent px-6 py-3 text-base font-semibold text-white transition-colors hover:bg-accent-dark focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent focus-visible:ring-offset-2 focus-visible:ring-offset-black"
                >
                  Download for Android &amp; iOS
                  <ArrowRight className="size-4 shrink-0" aria-hidden="true" />
                </a>
                <a
                  href={GITHUB_URL}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex min-h-12 items-center justify-center gap-2.5 rounded-2xl border border-white/15 bg-white/[0.04] px-5 py-3 text-base font-semibold text-white transition-colors hover:border-white/30 hover:bg-white/[0.08] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent"
                >
                  <Github className="size-5 shrink-0" strokeWidth={1.75} aria-hidden="true" />
                  Inspect the Source on GitHub
                </a>
                <a
                  href="#free-vs-pro"
                  className="inline-flex min-h-12 items-center justify-center px-2 text-sm font-semibold text-white/80 underline decoration-white/30 underline-offset-4 transition-colors hover:text-white hover:decoration-accent sm:ml-2"
                >
                  Jump to Free vs. Pro
                </a>
              </div>
            </div>

            <dl className="mt-14 grid gap-px overflow-hidden rounded-2xl border border-white/10 bg-white/10 sm:grid-cols-2 lg:grid-cols-4">
              {factStrip.map((item) => (
                <div key={item.label} className="bg-black p-5 sm:p-6">
                  <dt className="font-mono text-2xl font-semibold tracking-tight text-white tabular-nums">
                    {item.stat}
                  </dt>
                  <dd className="mt-2 text-sm leading-relaxed text-white/70">{item.label}</dd>
                </div>
              ))}
            </dl>
          </section>

          {/* Section 2: 6 Things Prism Never Does */}
          <section id="never" aria-labelledby="never-heading" className="mt-24 scroll-mt-32 border-t border-white/10 pt-20">
            <div className="max-w-3xl">
              <p className="font-mono text-xs uppercase tracking-[0.14em] text-accent">THE ANTI-SLOP CONTRACT</p>
              <h2 id="never-heading" className="mt-3 text-3xl font-bold tracking-tight text-white sm:text-4xl">
                Six things Prism never does (and the receipts)
              </h2>
              <p className="mt-4 text-pretty text-base leading-relaxed text-white/75 sm:text-lg">
                Every wallpaper app claims to be &ldquo;clean&rdquo; and &ldquo;privacy-first.&rdquo; Here is what Prism
                refuses to ship, what it does instead, and how you can check it yourself.
              </p>
            </div>

            <ol className="mt-10 grid gap-5 md:grid-cols-2">
              {antiSlopItems.map((item) => (
                <li
                  key={item.index}
                  className="flex flex-col justify-between rounded-2xl border border-white/10 bg-white/[0.02] p-6"
                >
                  <div>
                    <div className="flex items-center gap-2.5 font-mono text-xs uppercase tracking-[0.12em]">
                      <span className="text-white/60">{item.index}</span>
                      <span className="rounded border border-rose-400/30 bg-rose-500/10 px-2 py-0.5 text-rose-300">
                        NEVER
                      </span>
                    </div>
                    <h3 className="mt-3 text-xl font-semibold tracking-tight text-white">{item.never}</h3>

                    <div className="mt-4">
                      <p className="font-mono text-xs uppercase tracking-[0.12em] text-emerald-300">INSTEAD</p>
                      <p className="mt-2 text-sm leading-relaxed text-white/80">{item.instead}</p>
                      {item.details ? (
                        <ul className="mt-3 space-y-2 text-sm leading-relaxed text-white/75">
                          {item.details.map((detail) => (
                            <li key={detail} className="flex gap-2.5">
                              <span aria-hidden="true" className="mt-2 size-1.5 shrink-0 rounded-full bg-white/50" />
                              <span>{detail}</span>
                            </li>
                          ))}
                        </ul>
                      ) : null}
                    </div>
                  </div>

                  <div className="mt-6 border-t border-white/10 pt-4">
                    <p className="font-mono text-[11px] uppercase tracking-[0.12em] text-white/60">RECEIPT</p>
                    <p className="mt-1.5 font-mono text-xs leading-relaxed text-white/75">{item.receipt}</p>
                    <div className="mt-3 flex flex-wrap gap-x-4 gap-y-2">
                      {item.links.map((receiptLink) => (
                        <a
                          key={receiptLink.href}
                          href={receiptLink.href}
                          target={receiptLink.external ? "_blank" : undefined}
                          rel={receiptLink.external ? "noopener noreferrer" : undefined}
                          className="inline-flex items-center gap-1 font-mono text-xs text-accent underline decoration-accent/40 underline-offset-4 transition-colors hover:decoration-accent"
                        >
                          {receiptLink.label}
                          {receiptLink.external ? (
                            <ArrowUpRight className="size-3.5 shrink-0" aria-hidden="true" />
                          ) : (
                            <ArrowRight className="size-3.5 shrink-0" aria-hidden="true" />
                          )}
                        </a>
                      ))}
                    </div>
                  </div>
                </li>
              ))}
            </ol>
          </section>

          {/* Section 3: Craft & Feature Grid */}
          <section id="craft" aria-labelledby="craft-heading" className="mt-24 scroll-mt-32 border-t border-white/10 pt-20">
            <div className="max-w-3xl">
              <p className="font-mono text-xs uppercase tracking-[0.14em] text-accent">GALLERY-FIRST CRAFT</p>
              <h2 id="craft-heading" className="mt-3 text-3xl font-bold tracking-tight text-white sm:text-4xl">
                Quiet defaults. Practical tools for setup nerds.
              </h2>
              <p className="mt-4 text-pretty text-base leading-relaxed text-white/75 sm:text-lg">
                No cluttered menus or gimmicky widgets. Just tools that help a wallpaper actually look good behind your
                icons and clock.
              </p>
            </div>

            <ul className="mt-10 grid gap-px overflow-hidden rounded-2xl border border-white/10 bg-white/10 sm:grid-cols-2 lg:grid-cols-3">
              {craftFeatures.map((feature) => {
                const Icon = feature.icon;
                return (
                  <li key={feature.title} className="flex flex-col justify-between bg-black p-6">
                    <div>
                      <Icon className="size-5 text-accent" strokeWidth={1.75} aria-hidden="true" />
                      <h3 className="mt-4 text-base font-semibold text-white">{feature.title}</h3>
                      <p className="mt-2 text-sm leading-relaxed text-white/70">{feature.description}</p>
                    </div>
                    {feature.href && feature.linkLabel ? (
                      <div className="mt-4">
                        <a
                          href={feature.href}
                          target={feature.external ? "_blank" : undefined}
                          rel={feature.external ? "noopener noreferrer" : undefined}
                          className="inline-flex items-center gap-1 font-mono text-xs text-white/80 underline decoration-white/30 underline-offset-4 transition-colors hover:text-white hover:decoration-accent"
                        >
                          {feature.linkLabel}
                          {feature.external ? (
                            <ArrowUpRight className="size-3.5 shrink-0" aria-hidden="true" />
                          ) : (
                            <ArrowRight className="size-3.5 shrink-0" aria-hidden="true" />
                          )}
                        </a>
                      </div>
                    ) : null}
                  </li>
                );
              })}
            </ul>
          </section>

          {/* Section 4: Honest Free vs. Pro Breakdown */}
          <section
            id="free-vs-pro"
            aria-labelledby="free-vs-pro-heading"
            className="mt-24 scroll-mt-32 border-t border-white/10 pt-20"
          >
            <div className="max-w-3xl">
              <p className="font-mono text-xs uppercase tracking-[0.14em] text-accent">NO HIDDEN CATCHES</p>
              <h2 id="free-vs-pro-heading" className="mt-3 text-3xl font-bold tracking-tight text-white sm:text-4xl">
                Free vs. Prism Pro, in plain English
              </h2>
              <p className="mt-4 text-pretty text-base leading-relaxed text-white/75 sm:text-lg">
                The free tier is meant to be usable indefinitely, not a locked demo. Pro removes limits and test
                ads, and funds development.
              </p>
            </div>

            <div className="mt-10 overflow-x-auto rounded-2xl border border-white/10">
              <table className="w-full min-w-[600px] border-collapse text-left text-sm">
                <thead>
                  <tr className="border-b border-white/10 bg-white/[0.03]">
                    <th scope="col" className="px-5 py-4 font-semibold text-white">
                      What you get
                    </th>
                    <th scope="col" className="px-5 py-4 font-semibold text-white">
                      Free
                    </th>
                    <th scope="col" className="px-5 py-4 font-semibold text-accent">
                      Prism Pro
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {freeVsProRows.map(([feature, freeValue, proValue]) => (
                    <tr key={feature} className="border-b border-white/10 last:border-b-0">
                      <th scope="row" className="px-5 py-4 font-medium text-white">
                        {feature}
                      </th>
                      <td className="px-5 py-4 text-white/75">{freeValue}</td>
                      <td className="px-5 py-4 text-white/90">{proValue}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="mt-12">
              <h3 className="text-xl font-bold tracking-tight text-white sm:text-2xl">
                Transparent pricing (every plan listed)
              </h3>
              <div className="mt-6 grid gap-4 md:grid-cols-3">
                {pricingPlans.map((plan) => (
                  <div
                    key={plan.name}
                    className="flex flex-col justify-between rounded-2xl border border-white/10 bg-white/[0.02] p-6"
                  >
                    <div>
                      <p className="font-mono text-xs uppercase tracking-[0.14em] text-white/65">{plan.name}</p>
                      <dl className="mt-4 space-y-3 border-t border-white/10 pt-4">
                        <div className="flex items-baseline justify-between gap-3">
                          <dt className="text-xs uppercase tracking-wider text-white/60">United States</dt>
                          <dd className="font-mono text-lg font-semibold text-white tabular-nums">
                            {plan.usPrice}{" "}
                            <span className="text-xs font-normal text-white/65">{plan.usCadence}</span>
                          </dd>
                        </div>
                        <div className="flex items-baseline justify-between gap-3">
                          <dt className="text-xs uppercase tracking-wider text-white/60">India</dt>
                          <dd className="font-mono text-sm font-semibold text-white tabular-nums text-right">
                            {plan.indiaPrice}{" "}
                            <span className="text-xs font-normal text-white/65">{plan.indiaCadence}</span>
                          </dd>
                        </div>
                      </dl>
                    </div>
                    <p className="mt-5 border-t border-white/10 pt-4 text-xs leading-relaxed text-white/70">
                      {plan.note}
                    </p>
                  </div>
                ))}
              </div>

              <p className="mt-4 text-sm leading-relaxed text-white/75">
                Some new customers are offered a Weekly plan ($4.99 US / ₹119 India) in place of Monthly. It renews every
                week until you cancel.
              </p>

              <div className="mt-6 rounded-2xl border border-white/15 bg-white/[0.03] p-5 text-sm leading-relaxed text-white/80">
                <strong className="font-semibold text-white">Fair pricing across 174 regions.</strong> Prism adjusts
                regional Pro pricing using World Bank Purchasing Power Parity (PPP) data across 174 countries and
                regions, so people outside the US are not asked to pay US-dollar equivalents for a wallpaper app.
              </div>
            </div>
          </section>

          {/* Section 5: Side-by-Side Comparison */}
          <section
            id="compare"
            aria-labelledby="compare-heading"
            className="mt-24 scroll-mt-32 border-t border-white/10 pt-20"
          >
            <div className="max-w-3xl">
              <p className="font-mono text-xs uppercase tracking-[0.14em] text-accent">HOW PRISM COMPARES</p>
              <h2 id="compare-heading" className="mt-3 text-3xl font-bold tracking-tight text-white sm:text-4xl">
                A fair look at your options
              </h2>
              <p className="mt-4 text-pretty text-base leading-relaxed text-white/75 sm:text-lg">
                If you have sworn off wallpaper apps, it is usually because of one of two patterns: ad-packed legacy
                catalogs or AI wallpaper apps with hidden weekly billing. Here is how Prism differs on the details that actually
                affect daily use.
              </p>
            </div>

            <div className="mt-10 overflow-x-auto rounded-2xl border border-white/10">
              <table className="w-full min-w-[760px] border-collapse text-left text-sm">
                <thead>
                  <tr className="border-b border-white/10 bg-white/[0.03]">
                    <th scope="col" className="w-44 px-5 py-4 font-semibold text-white">
                      Category
                    </th>
                    <th scope="col" className="px-5 py-4 font-semibold text-white/80">
                      Typical Ad-Heavy App
                    </th>
                    <th scope="col" className="px-5 py-4 font-semibold text-white/80">
                      Standalone AI App
                    </th>
                    <th
                      scope="col"
                      className="border-l border-accent/35 bg-white/[0.04] px-5 py-4 font-semibold text-accent"
                    >
                      Prism
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {comparisonRows.map((row) => (
                    <tr key={row.category} className="border-b border-white/10 last:border-b-0">
                      <th scope="row" className="px-5 py-4 align-top font-medium text-white">
                        {row.category}
                      </th>
                      <td className="px-5 py-4 align-top leading-relaxed text-white/70">{row.adHeavy}</td>
                      <td className="px-5 py-4 align-top leading-relaxed text-white/70">{row.aiApp}</td>
                      <td className="border-l border-accent/35 bg-white/[0.025] px-5 py-4 align-top leading-relaxed text-white">
                        {row.prism}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </section>

          {/* Section 6: Inspect It Yourself */}
          <section
            id="inspect"
            aria-labelledby="inspect-heading"
            className="mt-24 scroll-mt-32 border-t border-white/10 pt-20"
          >
            <div className="max-w-3xl">
              <p className="font-mono text-xs uppercase tracking-[0.14em] text-accent">DON&apos;T TRUST MARKETING</p>
              <h2 id="inspect-heading" className="mt-3 text-3xl font-bold tracking-tight text-white sm:text-4xl">
                Inspect it yourself
              </h2>
              <p className="mt-4 text-pretty text-base leading-relaxed text-white/75 sm:text-lg">
                Claims on a landing page are cheap. Everything below is public so you can verify how Prism works in five
                minutes.
              </p>
            </div>

            <div className="mt-10 grid gap-5 sm:grid-cols-2">
              {auditCards.map((card) => (
                <article
                  key={card.title}
                  className="flex flex-col justify-between rounded-2xl border border-white/10 bg-white/[0.02] p-6"
                >
                  <div>
                    <p className="font-mono text-xs uppercase tracking-[0.12em] text-white/60">{card.tag}</p>
                    <h3 className="mt-3 text-xl font-semibold text-white">{card.title}</h3>
                    <p className="mt-3 text-sm leading-relaxed text-white/75">{card.description}</p>
                  </div>

                  <div className="mt-6 border-t border-white/10 pt-4">
                    <a
                      href={card.primaryHref}
                      target={card.external ? "_blank" : undefined}
                      rel={card.external ? "noopener noreferrer" : undefined}
                      className="inline-flex items-center gap-1.5 text-sm font-semibold text-accent underline decoration-accent/40 underline-offset-4 transition-colors hover:decoration-accent"
                    >
                      {card.primaryLabel}
                      {card.external ? (
                        <ArrowUpRight className="size-4 shrink-0" aria-hidden="true" />
                      ) : (
                        <ArrowRight className="size-4 shrink-0" aria-hidden="true" />
                      )}
                    </a>

                    {card.quickLinks ? (
                      <div className="mt-3 flex flex-wrap gap-x-4 gap-y-1.5">
                        {card.quickLinks.map((quick) => (
                          <a
                            key={quick.href}
                            href={quick.href}
                            target={quick.external ? "_blank" : undefined}
                            rel={quick.external ? "noopener noreferrer" : undefined}
                            className="font-mono text-xs text-white/70 underline decoration-white/25 underline-offset-4 transition-colors hover:text-white hover:decoration-accent"
                          >
                            {quick.label}
                          </a>
                        ))}
                      </div>
                    ) : null}
                  </div>
                </article>
              ))}
            </div>
          </section>

          {/* Section 7: FAQ for Skeptics */}
          <section id="faq" aria-labelledby="faq-heading" className="mt-24 scroll-mt-32 border-t border-white/10 pt-20">
            <div className="max-w-3xl">
              <p className="font-mono text-xs uppercase tracking-[0.14em] text-accent">FAIR QUESTIONS</p>
              <h2 id="faq-heading" className="mt-3 text-3xl font-bold tracking-tight text-white sm:text-4xl">
                Questions skeptics usually ask
              </h2>
            </div>

            <div className="mt-10 divide-y divide-white/10 border-y border-white/10">
              {skepticFaqs.map((faq) => (
                <details key={faq.question} open className="group py-6">
                  <summary className="cursor-pointer list-none text-lg font-semibold text-white marker:content-none focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent">
                    <span className="flex items-start justify-between gap-4">
                      <span>{faq.question}</span>
                      <span
                        aria-hidden="true"
                        className="mt-1 shrink-0 font-mono text-xs text-white/60 transition-transform group-open:rotate-45"
                      >
                        +
                      </span>
                    </span>
                  </summary>
                  <p className="mt-3 max-w-3xl text-sm leading-relaxed text-white/75 sm:text-base">{faq.answer}</p>
                </details>
              ))}
            </div>
          </section>

          {/* Section 8: Clean Download CTAs */}
          <section
            id="download"
            aria-labelledby="download-heading"
            className="mt-24 scroll-mt-32 rounded-3xl border border-white/15 bg-white/[0.03] p-8 sm:p-12"
          >
            <h2 id="download-heading" className="text-3xl font-bold tracking-tight text-white sm:text-4xl">
              Try it for two minutes. Decide for yourself.
            </h2>
            <p className="mt-4 max-w-2xl text-base leading-relaxed text-white/75 sm:text-lg">
              Browse without an account. Start with 3 welcome saves, then 1 free standard wallpaper save every day.
              Limited ads, and on Pro only videos you choose to watch.
            </p>

            <div className="mt-8 flex flex-col gap-3 sm:flex-row sm:flex-wrap">
              <PlayStoreLink href={PLAY_STORE_URL} />
              <AppStoreLink href={APP_STORE_URL} />
              <a
                href={GITHUB_URL}
                target="_blank"
                rel="noopener noreferrer"
                className="inline-flex min-h-12 items-center justify-center gap-2.5 rounded-2xl border border-white/15 bg-white/[0.04] px-5 py-3 text-base font-semibold text-white transition-colors hover:border-white/30 hover:bg-white/[0.08] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent"
              >
                <Github className="size-5 shrink-0" strokeWidth={1.75} aria-hidden="true" />
                Read the Source on GitHub
              </a>
            </div>

            <p className="mt-8 border-t border-white/10 pt-5 font-mono text-xs leading-relaxed text-white/60">
              Prism: Live &amp; AI Wallpapers 4K ({versionLabel}) by Hash Studios | Open-source under BSD 3-Clause |
              222K lifetime users | 100K+ Google Play downloads
            </p>
            <p className="mt-2 text-xs text-white/60">
              Prefer another install path? See{" "}
              <a href="/download" className={inlineLink}>
                all download options
              </a>
              .
            </p>
          </section>

          <section aria-labelledby="more-heading" className="mt-20 border-t border-white/10 pt-16">
            <h2 id="more-heading" className="text-xl font-bold tracking-tight text-white">
              More from Prism
            </h2>
            <TopicLinks current="why-prism" />
            <a href="/" className="mt-6 inline-flex items-center gap-2 font-semibold text-accent hover:text-[#ef89a7]">
              Prism home
              <ArrowRight className="size-4" aria-hidden="true" />
            </a>
          </section>
        </div>
      </main>

      <Footer />
    </>
  );
}
