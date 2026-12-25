import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { test, expect, type Page } from "@playwright/test";

const publicDir = path.join(process.cwd(), "public");
// The links Worker serves these, not this site. Each one answered 200 on prismwalls.com on 2026-12-24.
const workerPages = new Set(["/wallpapers", "/wallpapers/popular", "/desktop-wallpapers", "/openapi.json",
  "/mcp/server-card", "/.well-known/oauth-authorization-server"]);

test.beforeEach(async ({ page }) => {
  await page.route("https://api-js.mixpanel.com/**", (route) => route.fulfill({ status: 200, body: "1" }));
});

/** WCAG contrast between an element's text and the nearest opaque-enough background behind it. */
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
    const luminance = ([r, g, b]: number[]) => [r, g, b].map((value) => value / 255)
      .map((value) => (value <= 0.03928 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4))
      .reduce((sum, value, index) => sum + value * [0.2126, 0.7152, 0.0722][index], 0);
    const back = luminance(pixel(["#fff", ...layers]));
    const text = luminance(pixel(["#fff", ...layers, getComputedStyle(element).color]));
    return (Math.max(back, text) + 0.05) / (Math.min(back, text) + 0.05);
  });
}

for (const route of ["/4k-wallpapers", "/collections"]) {
  test(`${route} text is readable`, async ({ page }) => {
    await page.goto(route);
    for (const selector of ["h1", "h1 + p", "article p", "section:last-child h2", "section:last-child a p + p"]) {
      expect(await contrast(page, `main ${selector}`), selector).toBeGreaterThanOrEqual(4.5);
    }
  });
}

for (const colorScheme of ["light", "dark"] as const) {
  test(`phones show readable Wallpapers and Desktop links in the header, ${colorScheme}`, async ({ page }) => {
    await page.emulateMedia({ colorScheme, reducedMotion: "reduce" });
    await page.setViewportSize({ width: 360, height: 800 });
    for (const route of ["/", "/download", "/4k-wallpapers", "/amoled-wallpapers", "/privacy",
      "/open-source-android-wallpaper-app"]) {
      await page.goto(route);
      for (const href of ["/wallpapers", "/desktop-wallpapers"]) {
        const link = page.locator(`nav a[href="${href}"]`).first();
        await expect(link, `${route} ${href}`).toBeInViewport({ ratio: 1 });
        expect(await contrast(page, `nav a[href="${href}"]`), `${route} ${href}`).toBeGreaterThanOrEqual(4.5);
      }
      for (const name of ["Google Play", "App Store"]) {
        await expect(page.locator("nav").first().getByRole("link", { name }), route).toBeInViewport({ ratio: 1 });
      }
    }
  });
}

for (const width of [320, 360, 390]) {
  test(`at ${width} px every header and footer link is on the screen, with no sideways scroll`, async ({ page }) => {
    await page.setViewportSize({ width, height: 800 });
    for (const route of ["/", "/delete-account", "/download", "/4k-wallpapers"]) {
      await page.goto(route);
      expect(await page.evaluate(() => document.documentElement.scrollWidth), route).toBeLessThanOrEqual(width);
      // Boxes, not toBeInViewport: the footer hides its overflow, so a cut-off link still counts as visible.
      const cut = await page.locator("a").evaluateAll((links) => links
        .filter((link) => { const box = link.getBoundingClientRect(); return box.left < 0 || box.right > innerWidth; })
        .map((link) => link.textContent));
      expect(cut, route).toEqual([]);
    }
  });
}

test("on phones the header does not cover the release a changelog link opens", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.setViewportSize({ width: 360, height: 800 });
  await page.goto("/changelog");
  const slug = await page.locator("main section[id]").first().getAttribute("id");
  await page.goto("/privacy");
  await page.goto(`/changelog#${slug}`);
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBeGreaterThan(0);
  const bar = (await page.locator("nav").first().boundingBox())!;
  const heading = (await page.locator("main section[id] h2").first().boundingBox())!;
  expect(heading.y).toBeGreaterThanOrEqual(bar.y + bar.height);
});

test("every internal link in the Markdown and text files opens", async ({ request }) => {
  const links = new Map<string, string>();
  for (const file of readdirSync(publicDir, { recursive: true, encoding: "utf8" })) {
    if (!/\.(md|txt)$/.test(file)) continue;
    const text = readFileSync(path.join(publicDir, file), "utf8");
    for (const [, href] of text.matchAll(/\]\((?:https:\/\/prismwalls\.com)?(\/[^)#?\s]*)/g)) links.set(href, file);
  }
  expect(links.size).toBeGreaterThan(10);
  const dead: string[] = [];
  for (const [href, file] of links) {
    if (workerPages.has(href)) continue;
    if (!(await request.get(href)).ok()) dead.push(`${file} links to ${href}`);
  }
  expect(dead).toEqual([]);
});

test("the delete account page gives both routes, and the site links to it", async ({ page, request }) => {
  await page.goto("/privacy");
  await page.locator("main").getByRole("link", { name: "delete your account" }).click();
  await page.waitForURL("**/delete-account");
  const main = page.locator("main");
  await expect(main.getByRole("heading", { name: "In the app" })).toBeVisible();
  await expect(main.getByRole("link", { name: "hash.studios.inc@gmail.com" })).toHaveAttribute(
    "href", "mailto:hash.studios.inc@gmail.com?subject=Delete%20my%20Prism%20account");
  await expect(main).toContainText("in the Account group near the top, or at the bottom of Settings in older versions");
  await expect(main).toContainText("within 30 days");
  await expect(main).toContainText("does not cancel a subscription");
  await expect(main).toContainText("draft setups, and uploads we did not accept");
  await expect(main).toContainText("Our record of coin packs you bought and promo codes you used");
  await expect(page.getByRole("link", { name: "Delete account", exact: true })).toHaveAttribute("href", "/delete-account");
  for (const sitemap of ["/sitemap.xml", "/sitemap-pages.xml"]) {
    expect(await (await request.get(sitemap)).text()).toContain("https://prismwalls.com/delete-account<");
  }
});
