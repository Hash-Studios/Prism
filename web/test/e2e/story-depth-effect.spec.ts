import { test, expect, type Page } from "@playwright/test";

const SITE = "https://prismwalls.com";
const STORY_PATH = "/stories/ios-depth-effect-and-spatial-scenes";
const PLAY_URL = "https://play.google.com/store/apps/details?id=com.hash.prism";
const APP_STORE_URL = "https://apps.apple.com/app/id6670200846";
const GITHUB_URL = "https://github.com/Hash-Studios/Prism";

// Worker-owned routes served in production by the links Worker, not Next.js dev.
const workerRoutes = new Set(["/wallpapers", "/desktop-wallpapers"]);

test.beforeEach(async ({ page }) => {
  await page.route("https://api-js.mixpanel.com/**", (route) => route.fulfill({ status: 200, body: "1" }));
});

async function contrast(page: Page, selector: string): Promise<number> {
  return page.locator(selector).first().evaluate((element) => {
    const context = document.createElement("canvas").getContext("2d", { willReadFrequently: true })!;
    const pixel = (colors: string[]) => {
      context.clearRect(0, 0, 1, 1);
      for (const color of colors) {
        context.fillStyle = color;
        context.fillRect(0, 0, 1, 1);
      }
      return [...context.getImageData(0, 0, 1, 1).data];
    };
    const layers: string[] = [];
    for (let node: Element | null = element; node; node = node.parentElement) {
      layers.unshift(getComputedStyle(node).backgroundColor);
    }
    const luminance = ([r, g, b]: number[]) =>
      [r, g, b]
        .map((value) => value / 255)
        .map((value) => (value <= 0.03928 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4))
        .reduce((sum, value, index) => sum + value * [0.2126, 0.7152, 0.0722][index], 0);
    const back = luminance(pixel(["#fff", ...layers]));
    const text = luminance(pixel(["#fff", ...layers, getComputedStyle(element).color]));
    return (Math.max(back, text) + 0.05) / (Math.min(back, text) + 0.05);
  });
}

test.describe("without JavaScript", () => {
  test.use({ javaScriptEnabled: false });

  test("story renders HTTP 200 with metadata, Article + BreadcrumbList JSON-LD, and full technical content", async ({
    page,
  }) => {
    const response = await page.goto(STORY_PATH);
    expect(response?.status()).toBe(200);

    const expectedH1 = "We Decompiled iOS 18 and 26 to Fix the Most Annoying Lock Screen Bug";
    await expect(page.locator("h1")).toHaveCount(1);
    await expect(page.locator("h1")).toHaveText(expectedH1);
    await expect(page).toHaveTitle(`${expectedH1} | Prism Wallpapers`);

    const description = await page.locator('meta[name="description"]').getAttribute("content");
    expect(description).toBeTruthy();
    expect(description!.length).toBeLessThanOrEqual(160);
    await expect(page.locator('link[rel="canonical"]')).toHaveAttribute("href", `${SITE}${STORY_PATH}`);
    await expect(page.locator('meta[property="og:type"]')).toHaveAttribute("content", "article");
    await expect(page.locator('meta[property="og:url"]')).toHaveAttribute("content", `${SITE}${STORY_PATH}`);
    await expect(page.locator('meta[name="twitter:card"]')).toHaveAttribute("content", "summary_large_image");

    const jsonLdScripts = await page.locator('script[type="application/ld+json"]').allInnerTexts();
    const schemas = jsonLdScripts.map((raw) => JSON.parse(raw) as Record<string, unknown>);
    const article = schemas.find((item) => item["@type"] === "Article");
    const breadcrumbs = schemas.find((item) => item["@type"] === "BreadcrumbList");

    expect(article).toBeDefined();
    expect(article?.headline).toBe(expectedH1);
    expect(article?.url).toBe(`${SITE}${STORY_PATH}`);
    expect(breadcrumbs).toBeDefined();
    expect(Array.isArray(breadcrumbs?.itemListElement)).toBe(true);
    expect((breadcrumbs?.itemListElement as Array<{ item: string }>).map((e) => e.item)).toEqual([
      `${SITE}/`,
      `${SITE}${STORY_PATH}`,
    ]);

    const main = page.locator("main");
    const text = await main.innerText();

    // Key technical details from the story
    expect(text).toContain("PFParallaxLayoutNumericTextOverlapParameters.m");
    expect(text).toContain("PISegmentationHelper.m");
    expect(text).toContain("PUParallaxLayerStackViewModel.m");
    expect(text).toContain("0.041");
    expect(text).toContain("0.281");
    expect(text).toContain("T_AUTO");
    expect(text).toContain("T_MENU");
    expect(text).toContain("T_AUTO = 0.2 * clock_height / clock_width");
    expect(text).toContain("T_MENU = T_AUTO + 0.25 * (1 - T_AUTO)");
    expect(text).toContain("(~0.0414 on iPhone 15 Pro)");
    expect(text).toContain("(~0.2811 on iPhone 15 Pro)");
    expect(text).toContain("338 x 70 pt");
    expect(text).toContain("must be above 0.002");
    expect(text).toContain("under the wallpaper ID plus that hash");
    expect(text).toContain("on iOS 16 to 18, Apple turns off Depth Effect");
    // T_AUTO is 0.0414 and T_MENU is 0.2811, so neither is at or below its rounded value.
    expect(text).not.toMatch(/T_(AUTO <= 0\.041|MENU <= 0\.281)/);

    // The scale bar is a 0% to 100% scale, so each band must be as wide as its range.
    const autoBand = (await main.getByTitle("Auto-on (<= 4.1%)").boundingBox())!;
    const menuBand = (await main.getByTitle("Menu-toggle (4.1% to 28.1%)").boundingBox())!;
    const blockedBand = (await main.getByTitle("Blocked (> 28.1%)").boundingBox())!;
    const barWidth = autoBand.width + menuBand.width + blockedBand.width;
    expect(autoBand.width / barWidth).toBeCloseTo(0.041, 2);
    expect((autoBand.width + menuBand.width) / barWidth).toBeCloseTo(0.281, 2);
    expect(text).toContain("BiRefNet");
    expect(text).toContain("Depth Anything v2");
    expect(text).toContain("Cloudflare R2");
    expect(text).toContain("shaders/spatial_tilt.frag");
    expect(text).toContain("Where Our Pipeline Still Disagrees With Apple");
    expect(text).toContain("Spatial Scene tiers do not yet account for the Lock Screen clock zone");

    // Zero em dashes in story copy
    expect(text).not.toContain("\u2014");

    // Restrained store + GitHub CTAs
    await expect(main.getByRole("link", { name: "Download on the App Store" })).toHaveAttribute("href", APP_STORE_URL);
    await expect(main.getByRole("link", { name: "Get it on Google Play" })).toHaveAttribute("href", PLAY_URL);
    await expect(main.getByRole("link", { name: "Source on GitHub" })).toHaveAttribute("href", GITHUB_URL);
  });
});

test("story page has no dead internal links or broken images", async ({ page, request }) => {
  await page.goto(STORY_PATH);

  const hrefs = await page.locator("a[href]").evaluateAll((links) =>
    links.map((el) => el.getAttribute("href") ?? "").filter((href) => href.startsWith("/")),
  );
  const uniqueInternal = [...new Set(hrefs)];
  expect(uniqueInternal.length).toBeGreaterThan(0);

  const dead: string[] = [];
  for (const href of uniqueInternal) {
    if (workerRoutes.has(href)) continue;
    const res = await request.get(href);
    if (!res.ok()) dead.push(`${href} (${res.status()})`);
  }
  expect(dead).toEqual([]);

  // Lazy images load only near the viewport, so scroll to each one before checking it.
  const images = await page.locator("img").all();
  expect(images.length).toBeGreaterThan(0);
  for (const image of images) {
    const src = await image.getAttribute("src");
    await image.evaluate((img) => img.scrollIntoView({ block: "center" }));
    await expect
      .poll(() => image.evaluate((img: HTMLImageElement) => img.complete && img.naturalWidth > 0), {
        message: `image loads: ${src}`,
      })
      .toBe(true);
  }
});

test("both sitemaps include the story route", async ({ request }) => {
  for (const path of ["/sitemap.xml", "/sitemap-pages.xml"]) {
    const res = await request.get(path);
    expect(res.ok()).toBe(true);
    const body = await res.text();
    expect(body).toContain(`<loc>${SITE}${STORY_PATH}</loc>`);
  }
});

for (const colorScheme of ["light", "dark"] as const) {
  test(`readable contrast and no sideways scroll in ${colorScheme} mode`, async ({ page }) => {
    await page.emulateMedia({ colorScheme, reducedMotion: "reduce" });
    for (const width of [320, 360, 1280]) {
      await page.setViewportSize({ width, height: 800 });
      await page.goto(STORY_PATH);
      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
      expect(overflow, `${colorScheme} @ ${width}px`).toBeLessThanOrEqual(0);
    }

    for (const selector of ["main h1", "main h2", "main p", "main td"]) {
      expect(await contrast(page, selector), `${colorScheme} ${selector}`).toBeGreaterThanOrEqual(4.5);
    }
  });
}
