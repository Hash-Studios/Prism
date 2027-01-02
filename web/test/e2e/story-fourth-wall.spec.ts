import { test, expect } from "@playwright/test";

const ROUTE = "/stories/fourth-wallpaper-cliff";
const SITE = "https://prismwalls.com";
const PLAY_URL = "https://play.google.com/store/apps/details?id=com.hash.prism";
const APP_STORE_URL = "https://apps.apple.com/app/id6670200846";
const GITHUB_URL = "https://github.com/Hash-Studios/Prism";

// Worker-served routes checked on prismwalls.com, not hosted by Next.js dev server.
const workerRoutes = new Set(["/wallpapers", "/desktop-wallpapers"]);

test.beforeEach(async ({ page }) => {
  await page.route("https://api-js.mixpanel.com/**", (route) => route.fulfill({ status: 200, body: "1" }));
});

test.describe("fourth wallpaper cliff story", () => {
  test("returns HTTP 200, renders H1, metadata, JSON-LD, key stats, and zero em dashes", async ({ page }) => {
    const response = await page.goto(ROUTE);
    expect(response?.status()).toBe(200);

    await expect(page.locator("h1")).toHaveCount(1);
    await expect(page.locator("h1")).toHaveText(
      "Why 40 Out of 76 Users Left on Their 4th Wallpaper (And What We Changed)",
    );

    await expect(page.locator('link[rel="canonical"]')).toHaveAttribute("href", `${SITE}${ROUTE}`);
    await expect(page.locator('meta[property="og:type"]')).toHaveAttribute("content", "article");
    await expect(page.locator('meta[property="og:url"]')).toHaveAttribute("content", `${SITE}${ROUTE}`);
    await expect(page.locator('meta[name="twitter:card"]')).toHaveAttribute("content", "summary_large_image");

    const description = await page.locator('meta[name="description"]').getAttribute("content");
    expect(description).toBeTruthy();
    expect(description!.length).toBeLessThanOrEqual(160);

    const jsonLdScripts = await page.locator('script[type="application/ld+json"]').allTextContents();
    const schemas = jsonLdScripts.map((text) => JSON.parse(text) as Record<string, unknown>);
    const article = schemas.find((schema) => schema["@type"] === "Article");
    const breadcrumb = schemas.find((schema) => schema["@type"] === "BreadcrumbList");

    expect(article).toBeDefined();
    expect(article?.headline).toBe("Why 40 Out of 76 Users Left on Their 4th Wallpaper (And What We Changed)");
    expect(article?.url).toBe(`${SITE}${ROUTE}`);
    expect(breadcrumb).toBeDefined();
    expect(Array.isArray(breadcrumb?.itemListElement)).toBe(true);
    expect((breadcrumb?.itemListElement as Array<{ item: string }>).map((item) => item.item)).toEqual([
      SITE,
      `${SITE}${ROUTE}`,
    ]);

    const main = page.locator("main");
    const mainText = await main.innerText();
    expect(mainText).not.toContain("\u2014");

    for (const stat of [
      "40 of 76",
      "7,426",
      "18.8%",
      "222,000",
      "164,000",
      "11,358",
      "44,248",
      "v3.42.0",
      "v3.43.0",
      "v3.43.1",
      "174 regions",
      "$3.99",
      "₹99",
      "$39.99",
      "₹999",
      "$79.99",
      "₹1,999",
      "₹2,999",
    ]) {
      expect(mainText, `expected story to contain "${stat}"`).toContain(stat);
    }

    // Figures from different periods and scopes must stay labelled as such.
    for (const claim of [
      "Day-1 retention, early 2026",
      "DAU / MAU (2022)",
      "500-800 (early 2026 est.)",
      "$0-$50 (2025-2026 est.)",
      "did not return the next day",
      "Pro on sale on Google Play",
      "lower prices in lower-income countries",
      "India keeps its own local prices",
    ]) {
      expect(mainText, `expected story to contain "${claim}"`).toContain(claim);
    }
    expect(mainText).not.toMatch(/never (return|c[ao]me back)/i);
    // The app can show capped test ads to some free accounts (ad_experiment_policy.dart).
    expect(mainText).not.toMatch(/zero (banner|interstitial)|only ads in Prism|banner-free|completely opt-in|no forced ad|no loopholes/i);
    expect(mainText).toContain("20 coins for the first one each UTC day, then 10, with 2x and 3x Coin Doubler events");
    expect(mainText).toContain("We may also test a few other ads on some signed-in free accounts");
    // India kept its own prices, so its column must not be labelled as PPP.
    await expect(main.getByRole("columnheader", { name: "India" })).toHaveText("India price");

    await expect(main.getByRole("link", { name: "Get it on Google Play" })).toHaveAttribute("href", PLAY_URL);
    await expect(main.getByRole("link", { name: "Download on the App Store" })).toHaveAttribute("href", APP_STORE_URL);
    await expect(main.getByRole("link", { name: "Source on GitHub" })).toHaveAttribute("href", GITHUB_URL);
  });

  test("has zero broken internal links and is listed in both sitemaps", async ({ page, request }) => {
    await page.goto(ROUTE);
    const hrefs = await page.locator("a[href]").evaluateAll((links) =>
      links.map((link) => link.getAttribute("href") ?? ""),
    );
    const internalPaths = [...new Set(hrefs.filter((href) => href.startsWith("/") && !href.startsWith("//")))];
    expect(internalPaths.length).toBeGreaterThan(0);

    for (const path of internalPaths) {
      if (workerRoutes.has(path)) continue;
      const res = await request.get(path);
      expect(res.ok(), `internal link ${path} returned ${res.status()}`).toBe(true);
    }

    for (const sitemapPath of ["/sitemap.xml", "/sitemap-pages.xml"]) {
      const body = await (await request.get(sitemapPath)).text();
      expect(body).toContain(`<loc>${SITE}${ROUTE}</loc>`);
    }
  });

  for (const width of [320, 360, 1280]) {
    test(`has no horizontal overflow at ${width}px`, async ({ page }) => {
      await page.setViewportSize({ width, height: 800 });
      await page.goto(ROUTE);
      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
      expect(overflow).toBeLessThanOrEqual(0);
    });
  }
});
