import { APP_STORE_URL, PLAY_STORE_URL } from "@/lib/site-config";

const surfaces = {
  light: { bar: "bg-neutral-100/95", link: "text-neutral-700 hover:text-black hover:bg-black/5" },
  dark: { bar: "bg-base-900/95", link: "text-white/80 hover:text-white hover:bg-white/10" },
  black: { bar: "bg-black/95", link: "text-white/80 hover:text-white hover:bg-white/10" },
  adaptive: {
    bar: "bg-neutral-100/95 dark:bg-base-900/95",
    link: "text-neutral-700 hover:text-black hover:bg-black/5 dark:text-white/80 dark:hover:text-white dark:hover:bg-white/10",
  },
};

/** `surface` matches the page behind the bar. `adaptive` is for pages that follow the dark colour scheme. */
export function Header({ surface = "light" }: { surface?: keyof typeof surfaces }) {
  const { bar, link } = surfaces[surface];
  return (
    <nav className={`fixed w-full top-0 z-40 flex flex-wrap items-center justify-between animate-down transition-all duration-200 px-4 py-3 md:p-6 ${bar}`}>
      <div className="flex items-start">
        <a
          className="relative w-12 h-12 squircle overflow-hidden group cursor-pointer block shrink-0"
          href="/"
          aria-label="Prism Wallpapers"
        >
          {/* Default: foreground icon on accent bg */}
          <div className="absolute -inset-1 flex items-center justify-center transition-opacity duration-300 group-hover:opacity-0">
            <picture className="absolute inset-0 h-full w-full">
              <source srcSet="/assets/ic_foreground-192.webp" type="image/webp" />
              <img
                src="/assets/ic_foreground-192.png"
                alt=""
                width={48}
                height={48}
                decoding="async"
                className="h-full w-full object-cover"
              />
            </picture>
          </div>
          {/* Hover: full app icon */}
          <picture className="absolute inset-0 h-full w-full">
            <source srcSet="/assets/ios-192.webp" type="image/webp" />
            <img
              src="/assets/ios-192.png"
              alt="Prism Wallpapers"
              width={48}
              height={48}
              loading="lazy"
              decoding="async"
              className="h-full w-full object-cover squircle opacity-0 group-hover:opacity-100 transition-opacity duration-300"
            />
          </picture>
        </a>
      </div>

      <div className="order-last flex w-full items-center gap-1 md:order-none md:ml-auto md:w-auto">
        {/* Served by the links Worker: deploy it before this site. */}
        <a
          className={`flex items-center text-base font-semibold py-2.5 px-4 rounded-3xl transition-colors ${link}`}
          href="/wallpapers"
        >
          Wallpapers
        </a>
        <a
          className={`flex items-center text-base font-semibold py-2.5 px-4 rounded-3xl transition-colors ${link}`}
          href="/desktop-wallpapers"
        >
          Desktop
        </a>
      </div>

      <div className="flex items-center gap-1 md:ml-1">
        <a
          className="flex items-center text-base justify-center font-semibold gap-2 py-2.5 px-4 rounded-xl sm:rounded-3xl transition-all shrink-0 cursor-pointer bg-accent/10 hover:bg-accent/20 text-accent"
          target="_blank"
          rel="noopener noreferrer"
          href={PLAY_STORE_URL}
        >
          Google Play
        </a>
        <a
          className="flex items-center text-base justify-center font-semibold gap-2 py-2.5 px-4 rounded-xl sm:rounded-3xl transition-all shrink-0 cursor-pointer bg-accent/10 hover:bg-accent/20 text-accent"
          target="_blank"
          rel="noopener noreferrer"
          href={APP_STORE_URL}
        >
          App Store
        </a>
      </div>
    </nav>
  );
}
