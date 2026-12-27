// HTML and platform helpers shared by the link landings (index.ts) and the web catalogue (catalog.ts).

const ANDROID_PACKAGE = 'com.hash.prism';
const MAX_REFERRER_BYTES = 512;
export const FOLDER_INVITE_CODE = /^[23456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz]{10}$/;

export type Platform = 'android' | 'ios' | 'other';

export interface ScreenshotEnv {
  BROWSER_RENDERING_ACCOUNT_ID?: string;
  BROWSER_RENDERING_API_TOKEN?: string;
}

export function escapeHtml(value: string): string {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

export function escapeAttribute(value: string): string {
  return escapeHtml(value).replaceAll('`', '&#96;');
}

export function detectPlatform(request: Request): Platform {
  const userAgent = request.headers.get('user-agent')?.toLowerCase() ?? '';
  if (userAgent.includes('iphone') || userAgent.includes('ipad') || userAgent.includes('ipod')) {
    return 'ios';
  }
  if (userAgent.includes('android')) {
    return 'android';
  }
  return 'other';
}

/**
 * The Play listing with the page to open after the install. Google Play gives `referrer` to the app on its first
 * launch. The app reads `prism_path=<URL-encoded path and query>`, at most 512 bytes. A longer path is left out.
 */
export function playStoreLink(appUrl: string, playStoreUrl: string): string {
  const referrer = `prism_path=${encodeURIComponent(installPath(new URL(appUrl)))}`;
  if (referrer.length > MAX_REFERRER_BYTES) return playStoreUrl;
  const store = new URL(playStoreUrl);
  store.searchParams.set('referrer', referrer);
  return store.toString();
}

/**
 * A share link carries a long thumbnail URL, so it becomes the short wallpaper path. A profile, invite or setup is
 * named by its path: other keys, such as fbclid, make the app refuse a profile or push an invite over the limit.
 */
function installPath(target: URL): string {
  const id = target.searchParams.get('id') ?? '';
  const source = (target.searchParams.get('source') || target.searchParams.get('provider') || 'prism').toLowerCase();
  if (target.pathname === '/share' && /^[A-Za-z0-9_-]{1,200}$/.test(id) && ['prism', 'wallhaven', 'pexels'].includes(source)) {
    return `/wallpaper/${id}${source === 'prism' ? '' : `?source=${source}`}`;
  }
  if (/^\/(user|refer|setup)\/[^/]+$/.test(target.pathname)) return target.pathname;
  return `${target.pathname}${target.search}`;
}

export function buildAndroidIntentUrl(canonicalUrl: string, fallbackUrl: string): string {
  const target = new URL(canonicalUrl);
  const path = `${target.host}${target.pathname}${target.search}`.replaceAll(';', '%3B');
  return `intent://${path}#Intent;scheme=https;package=${ANDROID_PACKAGE};S.browser_fallback_url=${encodeURIComponent(fallbackUrl)};end`;
}

/**
 * iOS opens a universal link in Safari when it points at the page's own host, so an "Open in Prism" link on
 * prismwalls.com does nothing. Both hosts are associated with the app, so the link goes to the other one.
 */
export function iosUniversalLinkUrl(canonicalUrl: string, pageHost: string): string {
  const target = new URL(canonicalUrl);
  if (target.host !== pageHost || !['prismwalls.com', 'www.prismwalls.com'].includes(target.host)) return canonicalUrl;
  target.host = target.host.startsWith('www.') ? target.host.slice(4) : `www.${target.host}`;
  return target.toString();
}

/**
 * Tells the visitor when "Open in Prism" did nothing, and puts the store button first.
 * iPhone: without the app, the tap loads this page again from the other Prism host, so that host is the referrer. The
 * link itself gets no marker, because installed apps refuse unknown query keys. Android: some in-app browsers ignore
 * intent links, so the page is still on screen after the tap. A browser that asks first takes the focus: that is no failure.
 */
export const NOT_OPENED_SCRIPT = `(function(){var d=document,n=navigator,h=['prismwalls.com','www.prismwalls.com'],`
  + `ios=/iphone|ipad|ipod/i.test(n.userAgent)||n.maxTouchPoints>1&&/mac/i.test(n.platform);`
  + `if(!ios&&!/android/i.test(n.userAgent))return;`
  + `var open=d.querySelector('[data-open]'),store=d.querySelector('.actions [data-store='+(ios?'ios':'android')+']'),note=d.querySelector('[data-open-note]');`
  + `if(!open||!store||!note)return;`
  + `function show(){if(note.textContent)return;note.textContent='Prism did not open. '+(ios?'Get it from the App Store first.'`
  + `:'If you have it, open this page in Chrome or another browser. If not, get it on Google Play.');`
  + `open.classList.remove('primary');store.classList.add('primary');open.parentNode.insertBefore(store.closest('.stores')||store,open)}`
  + `if(ios){var from=d.referrer?new URL(d.referrer).host:'';`
  + `if(from!==location.host&&h.indexOf(from)>=0&&h.indexOf(location.host)>=0){show();note.scrollIntoView({block:'center'})}return}`
  + `open.addEventListener('click',function(){var left=false;function away(){left=true}function leave(){if(d.visibilityState==='hidden')left=true}`
  + `d.addEventListener('visibilitychange',leave);window.addEventListener('blur',away);`
  + `setTimeout(function(){d.removeEventListener('visibilitychange',leave);window.removeEventListener('blur',away);if(!left)show()},2000)})})()`;

/** A 1200x630 JPEG of a card page, or null when Browser Rendering is not configured or fails. */
export async function screenshotCard(htmlTemplate: string, env: ScreenshotEnv): Promise<Uint8Array | null> {
  if (!env.BROWSER_RENDERING_ACCOUNT_ID || !env.BROWSER_RENDERING_API_TOKEN) {
    return null;
  }

  const endpoint = `https://api.cloudflare.com/client/v4/accounts/${env.BROWSER_RENDERING_ACCOUNT_ID}/browser-rendering/screenshot`;
  try {
    const response = await fetch(endpoint, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${env.BROWSER_RENDERING_API_TOKEN}`,
        'Content-Type': 'application/json',
      },
      signal: AbortSignal.timeout(30_000),
      body: JSON.stringify({
        html: htmlTemplate,
        viewport: {
          width: 1200,
          height: 630,
        },
        // Fonts and images load from the network; wait for them before the screenshot.
        gotoOptions: {
          waitUntil: 'networkidle0',
        },
        screenshotOptions: {
          type: 'jpeg',
          quality: 85,
        },
      }),
    });

    if (!response.ok) {
      console.warn('Browser rendering screenshot failed', response.status, await response.text());
      return null;
    }

    return new Uint8Array(await response.arrayBuffer());
  } catch (error) {
    console.warn('Browser rendering screenshot failed', error);
    return null;
  }
}
