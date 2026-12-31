const botUserAgents = [
  'GPTBot',
  'ChatGPT-User',
  'ClaudeBot',
  'Claude-User',
  'PerplexityBot',
  'Perplexity-User',
];

const htmlLinks = [
  '</sitemap.xml>; rel="sitemap"',
  '</index.md>; rel="alternate"; type="text/markdown"',
  '</openapi.json>; rel="service-desc"',
  '</.well-known/api-catalog>; rel="api-catalog"',
].join(', ');

const HOME_CACHE_CONTROL = 'public, max-age=300, stale-while-revalidate=86400';

function acceptsMarkdown(accept) {
  return accept.split(',').some((entry) => {
    const [mediaType, ...parameters] = entry.trim().toLowerCase().split(';');
    const quality = parameters.find((parameter) => parameter.trim().startsWith('q='));
    return mediaType === 'text/markdown' && (quality == null || Number(quality.trim().slice(2)) > 0);
  });
}

function appendVary(headers, value) {
  const existing = headers.get('Vary');
  if (!existing) {
    headers.set('Vary', value);
  } else if (!existing.split(',').some((item) => item.trim().toLowerCase() === value.toLowerCase())) {
    headers.set('Vary', `${existing}, ${value}`);
  }
}

function responseWithHeaders(response, headers, body = response.body) {
  return new Response(body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}

function normalizeEtag(tag) {
  const trimmed = tag.trim();
  return trimmed.startsWith('W/') || trimmed.startsWith('w/') ? trimmed.slice(2).trim() : trimmed;
}

function matchesIfNoneMatch(ifNoneMatch, etag) {
  if (!ifNoneMatch || !etag) return false;
  const trimmed = ifNoneMatch.trim();
  if (trimmed === '*') return true;
  const target = normalizeEtag(etag);
  return trimmed.split(',').some((candidate) => normalizeEtag(candidate) === target);
}

async function computeWeakEtag(bytes) {
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  const hex = Array.from(new Uint8Array(digest).subarray(0, 8), (b) => b.toString(16).padStart(2, '0')).join('');
  return `W/"${hex}"`;
}

function notModifiedResponse(headers) {
  const responseHeaders = new Headers();
  for (const name of ['ETag', 'Cache-Control', 'Vary', 'Link', 'Expires', 'Date', 'Content-Location']) {
    const value = headers.get(name);
    if (value != null) responseHeaders.set(name, value);
  }
  return new Response(null, { status: 304, headers: responseHeaders });
}

function withHomeVary(headers) {
  const out = new Headers(headers);
  const savedVary = out.get('X-Prism-Upstream-Vary');
  if (savedVary) {
    out.delete('X-Prism-Upstream-Vary');
    for (const token of savedVary.split(',')) {
      const value = token.trim();
      if (value) appendVary(out, value);
    }
  }
  appendVary(out, 'Accept');
  appendVary(out, 'User-Agent');
  return out;
}

function buildCacheableCopy(bodyBytes, headers) {
  // Cloudflare's caches.default skips or mishandles non-Accept-Encoding Vary values.
  // Because our cache key already isolates html vs md, strip Vary in storage and re-apply on serve.
  const cacheHeaders = new Headers(headers);
  const vary = cacheHeaders.get('Vary');
  if (vary) {
    const nonNegotiated = vary
      .split(',')
      .map((item) => item.trim())
      .filter((item) => item && item.toLowerCase() !== 'accept' && item.toLowerCase() !== 'user-agent');
    if (nonNegotiated.length > 0) {
      cacheHeaders.set('X-Prism-Upstream-Vary', nonNegotiated.join(', '));
    }
    cacheHeaders.delete('Vary');
  }
  return new Response(bodyBytes, { status: 200, headers: cacheHeaders });
}

function cleanAssetGetRequest(targetUrl, originalRequest) {
  const headers = new Headers(originalRequest.headers);
  headers.delete('If-None-Match');
  headers.delete('If-Modified-Since');
  return new Request(targetUrl, { method: 'GET', headers });
}

function agentResponse() {
  return Response.json({
    name: 'Prism Wallpapers',
    description: 'Discover and set beautiful wallpapers with Prism.',
    api: {
      baseUrl: 'https://prismwalls.com/api/v1',
      openapi: 'https://prismwalls.com/openapi.json',
    },
    mcp: {
      server: 'https://prismwalls.com/mcp',
      docs: 'https://prismwalls.com/mcp/docs',
      serverCard: 'https://prismwalls.com/.well-known/mcp/server-card.json',
    },
    auth: 'https://prismwalls.com/auth.md',
    pricing: 'https://prismwalls.com/pricing.md',
    llms: 'https://prismwalls.com/llms.txt',
    capabilities: ['search wallpapers', 'browse collections', 'view wallpaper details'],
  }, { headers: { 'Cache-Control': HOME_CACHE_CONTROL } });
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const isHome = url.pathname === '/';
    const isRead = request.method === 'GET' || request.method === 'HEAD';

    if (isHome && isRead && url.searchParams.get('mode') === 'agent') {
      const response = agentResponse();
      const headers = new Headers(response.headers);
      appendVary(headers, 'Accept');
      return responseWithHeaders(response, headers, request.method === 'HEAD' ? null : response.body);
    }

    if (isHome) {
      const accept = request.headers.get('Accept') ?? '';
      const userAgent = request.headers.get('User-Agent') ?? '';
      const wantsMarkdown = acceptsMarkdown(accept)
        || botUserAgents.some((bot) => userAgent.toLowerCase().includes(bot.toLowerCase()));
      const variant = wantsMarkdown ? 'md' : 'html';
      const cache = isRead ? globalThis.caches?.default : undefined;
      const cacheKey = cache ? new Request(`${url.origin}/__home_cache/${variant}`, { method: 'GET' }) : null;
      const ifNoneMatch = isRead ? request.headers.get('If-None-Match') : null;

      if (cache && cacheKey) {
        const cached = await cache.match(cacheKey);
        if (cached) {
          const clientHeaders = withHomeVary(cached.headers);
          if (matchesIfNoneMatch(ifNoneMatch, clientHeaders.get('ETag'))) {
            return notModifiedResponse(clientHeaders);
          }
          return responseWithHeaders(cached, clientHeaders, request.method === 'HEAD' ? null : cached.body);
        }
      }

      if (isRead && wantsMarkdown) {
        const markdownUrl = new URL('/index.md', url.origin);
        const assetResponse = await env.ASSETS.fetch(cleanAssetGetRequest(markdownUrl, request));
        if (assetResponse.status !== 404) {
          const markdownHeaders = new Headers(assetResponse.headers);
          markdownHeaders.set('Content-Type', 'text/markdown; charset=utf-8');
          if (!markdownHeaders.has('Cache-Control')) {
            markdownHeaders.set('Cache-Control', HOME_CACHE_CONTROL);
          }
          appendVary(markdownHeaders, 'Accept');
          appendVary(markdownHeaders, 'User-Agent');
          if (assetResponse.status === 200) {
            const bodyBytes = await assetResponse.arrayBuffer();
            if (!markdownHeaders.has('ETag')) {
              markdownHeaders.set('ETag', await computeWeakEtag(bodyBytes));
            }
            if (cache && cacheKey) {
              const storePromise = cache.put(cacheKey, buildCacheableCopy(bodyBytes, markdownHeaders));
              if (ctx?.waitUntil) ctx.waitUntil(storePromise);
              else await storePromise;
            }
            if (matchesIfNoneMatch(ifNoneMatch, markdownHeaders.get('ETag'))) {
              return notModifiedResponse(markdownHeaders);
            }
            return new Response(request.method === 'HEAD' ? null : bodyBytes, {
              status: 200,
              headers: markdownHeaders,
            });
          }
          return responseWithHeaders(assetResponse, markdownHeaders, request.method === 'HEAD' ? null : assetResponse.body);
        }
      }

      const assetResponse = await env.ASSETS.fetch(isRead ? cleanAssetGetRequest(url, request) : request);
      if (assetResponse.status === 404 && acceptsMarkdown(accept)) {
        return new Response(request.method === 'HEAD' ? null : '# Not found\n\nSee [/llms.txt](/llms.txt) and [/sitemap.xml](/sitemap.xml).\n', {
          status: 404,
          headers: {
            'Content-Type': 'text/markdown; charset=utf-8',
            Vary: mergeVary(mergeVary(assetResponse.headers.get('Vary'), 'Accept'), 'User-Agent'),
          },
        });
      }

      const responseHeaders = new Headers(assetResponse.headers);
      appendVary(responseHeaders, 'Accept');
      appendVary(responseHeaders, 'User-Agent');
      const contentType = responseHeaders.get('Content-Type') ?? '';
      if (assetResponse.ok && contentType.toLowerCase().includes('text/html')) {
        const existingLink = responseHeaders.get('Link');
        responseHeaders.set('Link', existingLink ? `${existingLink}, ${htmlLinks}` : htmlLinks);
      }
      if (isRead && assetResponse.status === 200) {
        if (!responseHeaders.has('Cache-Control')) {
          responseHeaders.set('Cache-Control', HOME_CACHE_CONTROL);
        }
        const bodyBytes = await assetResponse.arrayBuffer();
        if (!responseHeaders.has('ETag')) {
          responseHeaders.set('ETag', await computeWeakEtag(bodyBytes));
        }
        if (cache && cacheKey && !wantsMarkdown) {
          const storePromise = cache.put(cacheKey, buildCacheableCopy(bodyBytes, responseHeaders));
          if (ctx?.waitUntil) ctx.waitUntil(storePromise);
          else await storePromise;
        }
        if (matchesIfNoneMatch(ifNoneMatch, responseHeaders.get('ETag'))) {
          return notModifiedResponse(responseHeaders);
        }
        return new Response(request.method === 'HEAD' ? null : bodyBytes, {
          status: 200,
          headers: responseHeaders,
        });
      }
      return responseWithHeaders(assetResponse, responseHeaders, request.method === 'HEAD' ? null : assetResponse.body);
    }

    const assetResponse = await env.ASSETS.fetch(request);
    if (assetResponse.status === 404 && acceptsMarkdown(request.headers.get('Accept') ?? '')) {
      return new Response(request.method === 'HEAD' ? null : '# Not found\n\nSee [/llms.txt](/llms.txt) and [/sitemap.xml](/sitemap.xml).\n', {
        status: 404,
        headers: {
          'Content-Type': 'text/markdown; charset=utf-8',
          Vary: mergeVary(assetResponse.headers.get('Vary'), 'Accept'),
        },
      });
    }
    return assetResponse;
  },
};

function mergeVary(existing, value) {
  const headers = new Headers();
  if (existing) headers.set('Vary', existing);
  appendVary(headers, value);
  return headers.get('Vary');
}
