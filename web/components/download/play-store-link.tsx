export const DOWNLOAD_ACTION_BASE =
  "inline-flex min-h-12 items-center justify-center gap-2.5 rounded-2xl px-5 py-3 text-base font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent focus-visible:ring-offset-2 focus-visible:ring-offset-neutral-100 dark:focus-visible:ring-offset-base-900";

export function PlayStoreIcon() {
  return (
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.5"
      strokeLinejoin="round"
      strokeLinecap="round"
      aria-hidden="true"
      className="size-5 shrink-0"
    >
      <polygon points="4,3.5 13,8.5 20.5,12 13,15.5 4,20.5 6,12" />
    </svg>
  );
}

export function PlayStoreLink({ href }: { href: string }) {
  return (
    <a
      href={href}
      target="_blank"
      rel="noopener noreferrer"
      className={`${DOWNLOAD_ACTION_BASE} bg-accent text-white shadow-lg shadow-accent/30 hover:bg-accent-dark`}
    >
      <PlayStoreIcon />
      Get it on Google Play
    </a>
  );
}

export function AppStoreIcon() {
  return (
    <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true" className="size-5 shrink-0">
      <path d="M16.37 1.43c0 1.14-.46 2.2-1.2 2.98-.8.85-2.1 1.5-3.14 1.42-.13-1.1.4-2.24 1.15-3 .83-.86 2.2-1.5 3.19-1.4zM20.5 17.1c-.55 1.27-.82 1.84-1.52 2.96-.98 1.57-2.37 3.52-4.08 3.54-1.52.02-1.91-.99-3.97-.98-2.06.01-2.49 1-4.01.99-1.71-.02-3.02-1.78-4-3.35C-.1 15.9-.4 10.7 1.3 8.1c1.2-1.85 3.1-2.93 4.88-2.93 1.81 0 2.95.99 4.45.99 1.45 0 2.34-.99 4.44-.99 1.58 0 3.26.86 4.46 2.35-3.92 2.15-3.28 7.75.97 9.58z" />
    </svg>
  );
}

export function AppStoreLink({ href }: { href: string }) {
  return (
    <a
      href={href}
      target="_blank"
      rel="noopener noreferrer"
      className={`${DOWNLOAD_ACTION_BASE} bg-accent text-white shadow-lg shadow-accent/30 hover:bg-accent-dark`}
    >
      <AppStoreIcon />
      Download on the App Store
    </a>
  );
}
