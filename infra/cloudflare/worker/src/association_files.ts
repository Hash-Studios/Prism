import { etagMatches, notModifiedResponse, utf8ByteLength, weakEtagSync } from './http_cache';

const ASSETLINKS_PAYLOAD = [
  {
    relation: ['delegate_permission/common.handle_all_urls'],
    target: {
      namespace: 'android_app',
      package_name: 'com.hash.prism',
      sha256_cert_fingerprints: ['46:F7:AD:7F:C2:4B:A1:F3:22:53:A8:72:C1:72:C2:67:D4:0E:96:1B:94:14:3F:B0:A1:B8:20:5B:97:83:05:2F'],
    },
  },
];

const APP_LINK_PATHS = [
  '/share', '/share/*', '/user', '/user/*', '/fprofile', '/fprofile/*', '/follower-profile', '/follower-profile/*',
  '/profile', '/profile/*', '/setup', '/setup/*', '/share-setup', '/share-setup/*', '/refer', '/refer/*',
  '/referral', '/referral/*', '/redeem', '/redeem/*', '/collection', '/collection/*', '/category', '/category/*', '/wallpaper', '/wallpaper/*',
  '/folder/*', '/mood/*', '/challenges/*',
  '/l', '/l/*', '/onboarding/v2', '/dashboard', '/dashboard/home', '/dashboard/search', '/dashboard/search/users',
  '/dashboard/rewards', '/dashboard/streak', '/dashboard/collection', '/ai',
  '/wallpaper-detail', '/wotd-archive', '/download-wallpaper', '/wallpaper-filter', '/choose-wallpaper', '/premium', '/paywall',
  '/edit-profile', '/share-prism',
  '/settings', '/layout', '/blocked-accounts', '/about', '/fav-walls', '/downloads', '/library', '/upload-wall', '/edit-wall',
  '/review', '/coin-transactions', '/theme', '/notifications', '/collection-view', '/gallery', '/requests', '/creators', '/folders', '/editors-choice', '/wrapped', '/place', '/followers', '/following',
  '/admin-review', '/admin-review/swipe', '/admin-review/image', '/admin-firestore-telemetry', '/admin-promo-codes', '/debug-panel',
  '/daily-moment', '/daily-chest', '/spin-wheel',
  '/photo-preview', '/clock-preview', '/quick-tile-settings',
  '/auto-rotate', '/ios-shortcuts', '/wallpaper-history', '/wallpaper-position', '/live-wallpaper', '/rewards',
  '/coin-history', '/shop', '/drops', '/drops/*', '/leaderboard', '/draw', '/streak', '/creator-stats', '/not-found',
];

const APPLE_ASSOCIATION_PAYLOAD = {
  applinks: {
    apps: [],
    details: [
      {
        appID: 'X2955Z4CKQ.com.hash.prism',
        paths: APP_LINK_PATHS,
      },
    ],
  },
};

const ASSOCIATION_CACHE_CONTROL = 'public, max-age=3600, stale-while-revalidate=86400';

interface StaticJsonAsset {
  body: string;
  etag: string;
  length: string;
}

function staticJsonAsset(payload: unknown): StaticJsonAsset {
  const body = JSON.stringify(payload);
  return { body, etag: weakEtagSync(body), length: String(utf8ByteLength(body)) };
}

const ASSETLINKS_ASSET = staticJsonAsset(ASSETLINKS_PAYLOAD);
const APPLE_ASSOCIATION_ASSET = staticJsonAsset(APPLE_ASSOCIATION_PAYLOAD);

function buildAssociationResponse(asset: StaticJsonAsset, request: Request): Response {
  const headers: HeadersInit = {
    'content-type': 'application/json; charset=utf-8',
    'cache-control': ASSOCIATION_CACHE_CONTROL,
    etag: asset.etag,
    'content-length': asset.length,
    'x-content-type-options': 'nosniff',
  };
  if (etagMatches(request.headers.get('if-none-match'), asset.etag)) {
    return notModifiedResponse(headers);
  }
  if (request.method === 'HEAD') {
    return new Response(null, { status: 200, headers });
  }
  return new Response(asset.body, { status: 200, headers });
}

export function maybeHandleAssociationRequest(request: Request, pathname: string): Response | null {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return null;
  }

  if (pathname === '/.well-known/assetlinks.json') {
    return buildAssociationResponse(ASSETLINKS_ASSET, request);
  }

  if (pathname === '/.well-known/apple-app-site-association' || pathname === '/apple-app-site-association') {
    return buildAssociationResponse(APPLE_ASSOCIATION_ASSET, request);
  }

  return null;
}
