import type { Metadata } from "next";
import { ChangelogShareHandler } from "@/components/changelog/share-button";
import { Footer } from "@/components/sections/footer";
import { Header } from "@/components/sections/header";
import { ogImagePath, readChangelog } from "@/lib/changelog";
import { APP_NAME, SITE_URL } from "@/lib/site-config";

const releases = readChangelog();
const latest = releases[0];

const title = `Changelog | ${APP_NAME}`;
const description = "What's new in every Prism release, newest first.";

export const metadata: Metadata = {
  title,
  description,
  alternates: {
    canonical: "/changelog",
    types: {
      "application/rss+xml": "/changelog/rss.xml",
    },
  },
  openGraph: {
    url: `${SITE_URL}/changelog`,
    title,
    description,
    images: [
      {
        url: ogImagePath(latest.slug),
        width: 1200,
        height: 630,
        alt: `Prism ${latest.version}`,
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title,
    description,
    images: [ogImagePath(latest.slug)],
  },
};

export default function ChangelogPage() {
  return (
    <>
      <Header />

      <main className="min-h-screen bg-neutral-100 pt-32 pb-24">
        <div className="mx-auto w-full max-w-3xl px-4 sm:px-6 lg:px-8 [&_button]:inline-flex [&_button]:h-8 [&_button]:w-8 [&_button]:items-center [&_button]:justify-center [&_button]:rounded-full [&_button]:text-neutral-400 [&_button]:transition-colors [&_button:hover]:bg-white [&_button:hover]:text-black [&_button:focus-visible]:outline-2 [&_button:focus-visible]:outline-accent [&_button_svg]:h-4 [&_button_svg]:w-4 [&_span[role=status]]:text-sm [&_span[role=status]]:text-neutral-500">
          <h1 className="text-3xl font-bold tracking-tight text-black sm:text-4xl">Changelog</h1>
          <p className="mt-3 text-neutral-500">
            What&apos;s new in Prism, newest first.{" "}
            <a href="/changelog/rss.xml" className="text-accent hover:text-accent-dark transition-colors">
              RSS feed
            </a>
          </p>

          <svg className="absolute h-0 w-0 overflow-hidden" aria-hidden="true">
            <defs>
              <symbol id="sl" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                <path d="M9 17H7A5 5 0 0 1 7 7h2" />
                <path d="M15 7h2a5 5 0 1 1 0 10h-2" />
                <line x1="8" x2="16" y1="12" y2="12" />
              </symbol>
              <symbol id="sc" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                <path d="M20 6 9 17l-5-5" />
              </symbol>
            </defs>
          </svg>
          <ChangelogShareHandler />

          {releases.map((r) => (
            <section
              key={r.slug}
              id={r.slug}
              className="mt-10 scroll-mt-28 border-t border-neutral-200 pt-10 first-of-type:border-t-0 first-of-type:pt-0"
            >
              <div className="flex items-center gap-2">
                <h2 className="text-xl font-semibold text-black">
                  <a href={`#${r.slug}`} className="hover:text-accent transition-colors">
                    {r.version}
                  </a>
                </h2>
                <button
                  type="button"
                  data-share={r.slug}
                  data-v={r.version}
                  aria-label={`Share ${r.version}`}
                  title={`Share ${r.version}`}
                >
                  <svg aria-hidden="true"><use href="#sl" /></svg>
                </button>
                <span role="status" />
              </div>
              <ul className="mt-3 list-disc space-y-2 pl-5 text-neutral-600 leading-relaxed">
                {r.bullets.map((bullet, i) => (
                  <li key={i}>{bullet}</li>
                ))}
              </ul>
            </section>
          ))}
        </div>
      </main>

      <Footer />
    </>
  );
}
