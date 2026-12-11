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
