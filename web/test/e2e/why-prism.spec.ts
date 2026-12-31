import { test, expect, type Page } from "@playwright/test";
import { topicPages } from "../../lib/seo-pages";
import { APP_STORE_URL, GITHUB_URL, PLAY_STORE_URL, SITE_URL } from "../../lib/site-config";

const ROUTE = "/why-prism";
const workerPages = new Set(["/wallpapers", "/wallpapers/popular", "/desktop-wallpapers"]);

async function stubExternal(page: Page) {
  await page.context().route("https://api-js.mixpanel.com/**", (route) => route.fulfill({ status: 200, body: "1" }));
}

test.describe("why-prism landing page", () => {
  test("returns HTTP 200, canonical metadata, H1, and zero em dashes", async ({ page, request }) => {
    await stubExternal(page);
    const response = await request.get(ROUTE);
    expect(response.status()).toBe(200);

    await page.goto(ROUTE);
    const { title, description } = topicPages["why-prism"];
    await expect(page).toHaveTitle(title);
    await expect(page.locator('meta[name="description"]')).toHaveAttribute("content", description);
    await expect(page.locator('link[rel="canonical"]')).toHaveAttribute("href", `${SITE_URL}${ROUTE}`);
    await expect(page.locator('meta[property="og:url"]')).toHaveAttribute("content", `${SITE_URL}${ROUTE}`);

    const h1 = page.locator("h1");
    await expect(h1).toHaveCount(1);
    await expect(h1).toHaveText("A Wallpaper App Built for People Who Hate Wallpaper Apps");

    const mainText = await page.locator("main").innerText();
    expect(mainText).not.toContain("\u2014");
    expect(mainText).not.toContain("\u2013");
  });

  test("includes SoftwareApplication and FAQPage JSON-LD matching visible FAQ copy verbatim", async ({ page }) => {
    await stubExternal(page);
    await page.goto(ROUTE);

    const schemas = await page.locator('script[type="application/ld+json"]').evaluateAll((nodes) =>
      nodes.map((node) => JSON.parse(node.textContent ?? "{}")),
    );

    const software = schemas.find((item) => item["@type"] === "SoftwareApplication");
    expect(software).toBeTruthy();
    expect(software.name).toBe("Prism: Live & AI Wallpapers 4K");
    expect(software.operatingSystem).toBe("Android, iOS");
    expect(software.applicationCategory).toBe("PersonalizationApplication");
    expect(software.license).toBe("https://opensource.org/licenses/BSD-3-Clause");
    expect(software.softwareVersion).toMatch(/^\d+\.\d+\.\d+/);
    expect(software.downloadUrl).toEqual([PLAY_STORE_URL, APP_STORE_URL]);

    const faq = schemas.find((item) => item["@type"] === "FAQPage");
    expect(faq).toBeTruthy();
    expect(Array.isArray(faq.mainEntity)).toBe(true);
    expect(faq.mainEntity.length).toBe(8);

    const details = page.locator("#faq details");
    await expect(details).toHaveCount(faq.mainEntity.length);

    for (let i = 0; i < faq.mainEntity.length; i++) {
      const entry = faq.mainEntity[i];
      const item = details.nth(i);
      await expect(item).toHaveAttribute("open", "");
      await expect(item.locator("summary span span").first()).toHaveText(entry.name);
      await expect(item.locator("p")).toHaveText(entry.acceptedAnswer.text);
    }
  });

  test("renders comparison tables, regional pricing, audit panel, and store CTAs", async ({ page }) => {
    await stubExternal(page);
    await page.goto(ROUTE);

    const main = page.locator("main");

    // 6 anti-slop cards
    await expect(main.locator("#never ol > li")).toHaveCount(6);

    // Free vs Pro table + regional pricing
    const freeVsPro = main.locator("#free-vs-pro");
    await expect(freeVsPro.locator("table tbody tr")).toHaveCount(11);
    await expect(freeVsPro).toContainText("$3.99");
    await expect(freeVsPro).toContainText("₹99");
    await expect(freeVsPro).toContainText("$39.99");
    await expect(freeVsPro).toContainText("₹999");
    await expect(freeVsPro).toContainText("$79.99");
    await expect(freeVsPro).toContainText("₹1,999 Play / ₹2,999 iOS");
    await expect(freeVsPro).toContainText("174 regions");

    // Side-by-side comparison table
    const compare = main.locator("#compare");
    await expect(compare.locator("thead th")).toHaveText([
      "Category",
      "Typical Ad-Heavy App",
      "Standalone AI App",
      "Prism",
    ]);
    await expect(compare.locator("tbody tr")).toHaveCount(8);

    // Inspect It Yourself 4-card audit panel
    const inspect = main.locator("#inspect");
    await expect(inspect.locator("article")).toHaveCount(4);
    await expect(inspect.getByRole("link", { name: "Browse the GitHub Repository" })).toHaveAttribute("href", GITHUB_URL);
    await expect(inspect.getByRole("link", { name: "LICENSE.txt" })).toHaveAttribute(
      "href",
      `${GITHUB_URL}/blob/master/LICENSE.txt`,
    );
    await expect(inspect.getByRole("link", { name: "firestore.rules" })).toHaveAttribute(
      "href",
      `${GITHUB_URL}/blob/master/firestore.rules`,
    );
    await expect(inspect.getByRole("link", { name: "home_fit_widgets_test.dart" })).toHaveAttribute(
      "href",
      `${GITHUB_URL}/blob/master/test/features/home_fit/home_fit_widgets_test.dart#L67-L75`,
    );
    await expect(inspect.getByRole("link", { name: "Read the Privacy Policy" })).toHaveAttribute("href", "/privacy");
    await expect(inspect.getByRole("link", { name: "View the Changelog" })).toHaveAttribute("href", "/changelog");
    await expect(inspect.getByRole("link", { name: "Read the MCP Documentation" })).toHaveAttribute("href", "/mcp");

    // Clean download CTAs
    const download = main.locator("#download");
    await expect(download.getByRole("link", { name: "Get it on Google Play" })).toHaveAttribute("href", PLAY_STORE_URL);
    await expect(download.getByRole("link", { name: "Download on the App Store" })).toHaveAttribute("href", APP_STORE_URL);
    await expect(download.getByRole("link", { name: "Read the Source on GitHub" })).toHaveAttribute("href", GITHUB_URL);
  });

  test("ad, weekly plan, and trial copy matches what the app can show", async ({ page }) => {
    await stubExternal(page);
    await page.goto(ROUTE);

    // The app can show capped test ads to signed-in free accounts (ad_experiment_policy.dart), so no copy,
    // metadata, or JSON-LD may promise that there are none.
    const html = await page.content();
    expect(html).not.toMatch(/(zero|no) (forced|banners?|pop-ups?|interstitials?)\b/i);
    expect(html).not.toMatch(/nothing plays unless|completely free of banner|no weekly traps/i);
    await expect(page.locator("#never ol > li").first()).toContainText("one full-screen ad a day");

    // Pro accounts can still choose a rewarded video (rewards_earn_section.dart), so Pro is not free of all ads.
    expect(html).not.toMatch(/none on pro|pro has no ads|pro has none of these\.|ads on prism pro \(|limits and ads/i);
    await expect(page.locator("#faq")).toContainText("on Prism Pro the only ads are rewarded videos you choose to watch");

    // Half of new customers get the v3_weekly offering, which has no trial timeline.
    await expect(page.locator("#free-vs-pro")).toContainText("Weekly plan ($4.99 US / ₹119 India)");
    await expect(page.locator("#faq")).toContainText("the timeline is not shown");
    // The weekly plan list also states the annual trial, so only the trial offer page may promise a timeline.
    expect(html).not.toMatch(/when the trial offer is shown|shows you the trial offer/i);
    expect(html).not.toMatch(/predatory weekly|weekly-billed/i);
    const schemas = await page.locator('script[type="application/ld+json"]').evaluateAll((nodes) =>
      nodes.map((node) => JSON.parse(node.textContent ?? "{}")),
    );
    const software = schemas.find((item) => item["@type"] === "SoftwareApplication");
    expect(software.offers.map((offer: { name: string }) => offer.name)).toEqual([
      "Free",
      "Prism Pro Monthly",
      "Prism Pro Weekly",
      "Prism Pro Annual",
      "Prism Pro Lifetime",
    ]);
  });

  test("every internal link resolves with HTTP 200 and sitemaps include /why-prism", async ({ page, request }) => {
    await stubExternal(page);
    await page.goto(ROUTE);

    const hrefs = await page.locator("main a").evaluateAll((links) =>
      links.map((link) => link.getAttribute("href")).filter((href): href is string => Boolean(href)),
    );

    const internalPaths = new Set<string>();
    const hashTargets = new Set<string>();
    for (const href of hrefs) {
      if (href.startsWith("#")) {
        hashTargets.add(href.slice(1));
      } else if (href.startsWith("/")) {
        const cleanPath = href.split("#")[0].split("?")[0];
        if (cleanPath && !workerPages.has(cleanPath)) internalPaths.add(cleanPath);
      }
    }

    expect(internalPaths.size).toBeGreaterThanOrEqual(8);
    for (const id of hashTargets) {
      await expect(page.locator(`[id="${id}"]`), `anchor #${id} exists`).toHaveCount(1);
    }

    const broken: string[] = [];
    for (const path of internalPaths) {
      const res = await request.get(path);
      if (!res.ok()) broken.push(`${path} -> ${res.status()}`);
    }
    expect(broken).toEqual([]);

    for (const sitemap of ["/sitemap.xml", "/sitemap-pages.xml"]) {
      const body = await (await request.get(sitemap)).text();
      expect(body).toContain(`<loc>${SITE_URL}${ROUTE}</loc>`);
    }
  });

  for (const width of [320, 360, 1280]) {
    test(`no sideways page scroll at ${width} px`, async ({ page }) => {
      await stubExternal(page);
      await page.setViewportSize({ width, height: 800 });
      await page.goto(ROUTE);
      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
      expect(overflow).toBeLessThanOrEqual(0);
    });
  }
});
