import { test, expect } from "@playwright/test";
import { APK_DOWNLOAD_AVAILABLE, APP_STORE_URL, PLAY_STORE_URL } from "../../lib/site-config";

test.skip(APK_DOWNLOAD_AVAILABLE, "The APK download is on, so download.spec.ts covers the page.");

test("while the APK is paused, the page offers the stores, says why, and asks GitHub for nothing", async ({ page }) => {
  let githubCalls = 0;
  await page.route("https://api-js.mixpanel.com/**", (route) => route.fulfill({ status: 200, body: "1" }));
  await page.route("https://api.github.com/**", (route) => { githubCalls += 1; return route.fulfill({ json: [] }); });
  await page.goto("/download");
  const main = page.locator("main");
  await expect(main.getByRole("link", { name: "Get it on Google Play" })).toHaveAttribute("href", PLAY_STORE_URL);
  await expect(main.getByRole("link", { name: "Download on the App Store" })).toHaveAttribute("href", APP_STORE_URL);
  await expect(main.getByRole("heading", { name: "The APK download is paused" })).toBeVisible();
  await expect(main).not.toContainText("will offer");
  await expect(main.locator("a")).toHaveCount(2);
  await expect(main).not.toContainText("Prism still opens");
  await expect(main).toContainText("Prism may not work on phones without them");
  await expect(page.locator('meta[name="description"]')).not.toHaveAttribute("content", /APK/);
  await page.waitForLoadState("networkidle");
  expect(githubCalls).toBe(0);
});

test("no other page sends people to an APK that does not open", async ({ page, request }) => {
  await page.route("https://api-js.mixpanel.com/**", (route) => route.fulfill({ status: 200, body: "1" }));
  await page.goto("/open-source-android-wallpaper-app");
  await expect(page.locator("main")).not.toContainText("APK");
  expect(await (await request.get("/llms-full.txt")).text()).not.toContain("APK");
});
