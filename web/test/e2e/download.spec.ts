import { test, expect, type Page } from "@playwright/test";
import { APK_DOWNLOAD_AVAILABLE } from "../../lib/site-config";

test.skip(!APK_DOWNLOAD_AVAILABLE, "The APK download is paused. See docs/features/public-apk.md.");

const RELEASES_URL = "https://api.github.com/repos/Hash-Studios/Prism/releases?per_page=3";
const CACHE_KEY = "prism.apkRelease.v2";
const APK_URL = "https://github.com/Hash-Studios/Prism/releases/download/v3.18.2%2B359/prism-3.18.2-359.apk";
const RELEASES_PAGE_URL = "https://github.com/Hash-Studios/Prism/releases";
const LATEST_URL = "https://github.com/Hash-Studios/Prism/releases/latest";
const PLAY_URL = "https://play.google.com/store/apps/details?id=com.hash.prism";
const APP_STORE_URL = "https://apps.apple.com/app/id6670200846";

function releases(apkVersion = "3.18.2", code = 359) {
  const tag = `v${apkVersion}+${code}`;
  const tagEncoded = `v${apkVersion}%2B${code}`;
  const apkName = `prism-${apkVersion}-${code}.apk`;
  const downloadBase = `https://github.com/Hash-Studios/Prism/releases/download/${tagEncoded}`;
  return [
    {
      tag_name: "v3.18.3+360",
      draft: false,
      prerelease: false,
      html_url: "https://github.com/Hash-Studios/Prism/releases/tag/v3.18.3%2B360",
      assets: [
        {
          name: "app-release-360.aab",
          size: 1,
          browser_download_url: "https://github.com/x/app-release-360.aab",
          digest: "sha256:" + "1".repeat(64),
        },
      ],
    },
    {
      tag_name: tag,
      draft: false,
      prerelease: false,
      html_url: `https://github.com/Hash-Studios/Prism/releases/tag/${tagEncoded}`,
      assets: [
        {
          name: apkName,
          size: 54632448,
          browser_download_url: `${downloadBase}/${apkName}`,
          digest: "sha256:" + "ab".repeat(32),
        },
        {
          name: `${apkName}.sha256`,
          size: 87,
          browser_download_url: `${downloadBase}/${apkName}.sha256`,
          digest: "sha256:" + "2".repeat(64),
        },
      ],
    },
  ];
}

type GitHubMock = { calls: number; status: number };

async function mockGitHub(page: Page, github: GitHubMock) {
  await page.route(RELEASES_URL, async (route) => {
    github.calls += 1;
    if (github.status !== 200) {
      await route.fulfill({ status: github.status, contentType: "application/json", body: "{}" });
      return;
    }
    await route.fulfill({ status: 200, contentType: "application/json", body: JSON.stringify(releases()) });
  });
}

test.beforeEach(async ({ page }) => {
  await page.route("https://api-js.mixpanel.com/**", (route) => route.fulfill({ status: 200, body: "1" }));
});

test("shows the latest release with an APK, stores first", async ({ page }) => {
  const github: GitHubMock = { calls: 0, status: 200 };
  await mockGitHub(page, github);
  await page.goto("/download");
  const details = page.getByTestId("apk-details");
  await expect(details).toContainText("3.18.2 (359)");
  await expect(details).toContainText("52.1 MB");
  await expect(details.locator("code")).toHaveText("ab".repeat(32));

  const apkLink = page.getByRole("link", { name: /^Download APK/ });
  await expect(apkLink).toHaveAttribute("href", APK_URL);

  const playLink = page.getByRole("link", { name: "Get it on Google Play" });
  await expect(playLink).toHaveAttribute("href", PLAY_URL);

  const appStoreLink = page.getByRole("link", { name: "Download on the App Store" });
  await expect(appStoreLink).toHaveAttribute("href", APP_STORE_URL);
  await expect(page.locator("h1")).toHaveText("Get Prism for iPhone and Android");
  await expect(page.getByRole("heading", { name: "APK for Android only" })).toBeVisible();

  const hrefs = await page.locator("main a").evaluateAll((els) => els.map((el) => el.getAttribute("href")));
  const appStoreIndex = hrefs.indexOf(APP_STORE_URL);
  const playIndex = hrefs.indexOf(PLAY_URL);
  const apkIndex = hrefs.indexOf(APK_URL);
  expect(appStoreIndex).toBeGreaterThanOrEqual(0);
  expect(playIndex).toBeGreaterThanOrEqual(0);
  expect(apkIndex).toBeGreaterThanOrEqual(0);
  expect(appStoreIndex).toBeLessThan(apkIndex);
  expect(playIndex).toBeLessThan(apkIndex);

  expect(github.calls).toBe(1);
});

test("GitHub API failure shows a fallback link", async ({ page }) => {
  const github: GitHubMock = { calls: 0, status: 403 };
  await mockGitHub(page, github);
  await page.goto("/download");
  const status = page.getByTestId("apk-status");
  await expect(status).toContainText("Unable to load the latest release");
  await expect(page.getByRole("link", { name: "See all releases on GitHub" })).toHaveAttribute(
    "href",
    RELEASES_PAGE_URL,
  );
  await expect(page.getByRole("link", { name: /^Download APK/ })).toHaveAttribute("href", LATEST_URL);
});

test("a fresh cache skips the API", async ({ page }) => {
  const github: GitHubMock = { calls: 0, status: 200 };
  await mockGitHub(page, github);
  await page.goto("/download");
  await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
  expect(github.calls).toBe(1);

  await page.reload();
  await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
  expect(github.calls).toBe(1);
});

test("a stale cache refreshes, and survives an API failure", async ({ page }) => {
  const github: GitHubMock = { calls: 0, status: 200 };
  await mockGitHub(page, github);
  await page.goto("/download");
  await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
  expect(github.calls).toBe(1);

  await page.evaluate((key) => {
    const v = JSON.parse(localStorage.getItem(key)!);
    v.fetchedAt = Date.now() - 2 * 60 * 60 * 1000;
    localStorage.setItem(key, JSON.stringify(v));
  }, CACHE_KEY);

  github.status = 500;
  await page.reload();
  await expect.poll(() => github.calls).toBe(2);
  await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
  github.status = 200;
  await page.reload();
  await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
  await expect.poll(() => github.calls).toBe(3);
});

test("a failed load is not remembered, so a reload gets the APK", async ({ page }) => {
  const github: GitHubMock = { calls: 0, status: 403 };
  await mockGitHub(page, github);
  await page.goto("/download");
  await expect(page.getByTestId("apk-status")).toContainText("Unable to load the latest release");
  github.status = 200;
  await page.reload();
  await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
  await expect(page.getByRole("link", { name: /^Download APK/ })).toHaveAttribute("href", APK_URL);
});

test("a failure saved by the old page does not block the APK", async ({ page }) => {
  const github: GitHubMock = { calls: 0, status: 200 };
  await mockGitHub(page, github);
  await page.addInitScript((key) => {
    localStorage.setItem(key, JSON.stringify({ fetchedAt: Date.now(), status: "failed", release: null }));
  }, CACHE_KEY);
  await page.goto("/download");
  await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
});

test("an APK saved before the pause is not offered again", async ({ page }) => {
  await mockGitHub(page, { calls: 0, status: 500 });
  await page.addInitScript((url) => {
    localStorage.setItem("prism.apkRelease.v1", JSON.stringify({ fetchedAt: 1, status: "ready", release: {
      version: "3.18.2", code: 359, size: 54632448, url, sha256: null, shaFileUrl: null,
      releaseUrl: "https://github.com/Hash-Studios/Prism/releases/tag/v3.18.2%2B359",
    } }));
  }, APK_URL);
  await page.goto("/download");
  await expect(page.getByTestId("apk-status")).toContainText("Unable to load the latest release");
  await expect(page.locator(`a[href="${APK_URL}"]`)).toHaveCount(0);
});

test("a reload during a slow request asks again", async ({ page }) => {
  let calls = 0;
  let releaseResponse: (() => void) | undefined;
  const responseHeld = new Promise<void>((resolve) => { releaseResponse = resolve; });
  await page.route(RELEASES_URL, async (route) => {
    calls += 1;
    await responseHeld;
    await route.fulfill({ json: releases() }).catch(() => undefined);
  });
  try {
    await page.goto("/download");
    await expect.poll(() => calls).toBe(1);
    await expect(page.getByTestId("apk-status")).toContainText("Checking the latest release");
    await page.reload();
    await expect.poll(() => calls).toBe(2);
    releaseResponse?.();
    await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
  } finally {
    releaseResponse?.();
  }
});

test("no horizontal scroll at phone width with large text", async ({ page }) => {
  const github: GitHubMock = { calls: 0, status: 200 };
  await mockGitHub(page, github);
  await page.setViewportSize({ width: 360, height: 800 });
  await page.goto("/download");
  await page.addStyleTag({ content: "html { font-size: 24px; }" });
  await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(360);
});

for (const [response, expectedCalls] of [["error", 3], ["empty", 1], ["malformed", 3], ["not a list", 3]] as const) {
  test(`${response} responses ask GitHub ${expectedCalls} times over three page loads`, async ({ page, context }) => {
    let calls = 0;
    await context.route(RELEASES_URL, (route) => {
      calls += 1;
      return route.fulfill({
        status: response === "error" ? 503 : 200,
        contentType: "application/json",
        body: response === "empty" ? "[]" : response === "not a list" ? '{"message":"error"}' : "{",
      });
    });
    await page.goto("/download");
    await expect(page.getByTestId("apk-status")).toContainText(
      response === "empty" ? "No APK is available yet" : "Unable to load the latest release",
    );
    await page.reload();
    await expect(page.getByTestId("apk-status")).not.toContainText("Checking");
    const second = await context.newPage();
    await second.goto("/download");
    await expect(second.getByTestId("apk-status")).not.toContainText("Checking");
    expect(calls).toBe(expectedCalls);
  });
}

test("a long-lived tab can refresh after an hour", async ({ page }) => {
  const github: GitHubMock = { calls: 0, status: 200 };
  await mockGitHub(page, github);
  await page.goto("/download");
  await expect(page.getByTestId("apk-details")).toBeVisible();
  await page.evaluate((key) => {
    const value = JSON.parse(localStorage.getItem(key)!);
    value.fetchedAt = Date.now() - 2 * 60 * 60 * 1000;
    localStorage.setItem(key, JSON.stringify(value));
  }, CACHE_KEY);
  await page.getByRole("link", { name: "Changelog", exact: true }).click();
  await page.getByRole("link", { name: "Download", exact: true }).click();
  await expect(page.getByTestId("apk-details")).toBeVisible();
  await expect.poll(() => github.calls).toBe(2);
});

for (const releaseUrl of ["javascript:alert(1)", "https://evil.example/download"]) {
  test(`rejects cached hostile release link ${releaseUrl}`, async ({ page }) => {
    await page.addInitScript(({ key, url, apk }) => {
      localStorage.setItem(key, JSON.stringify({ fetchedAt: Date.now(), status: "ready", release: {
        version: "3.18.2", code: 359, size: 54632448, url: apk,
        sha256: "ab".repeat(32), shaFileUrl: null, releaseUrl: url,
      } }));
    }, { key: CACHE_KEY, url: releaseUrl, apk: APK_URL });
    await page.route(RELEASES_URL, (route) => route.fulfill({ json: [] }));
    await page.goto("/download");
    await expect(page.getByTestId("apk-status")).toContainText("No APK is available yet");
    await expect(page.locator(`a[href="${releaseUrl}"]`)).toHaveCount(0);
  });
}

for (const [field, value] of [["code", "359"], ["size", -1], ["sha256", "z".repeat(64)]] as const) {
  test(`rejects malformed cached ${field}`, async ({ page }) => {
    await page.addInitScript(({ key, field, value, apk }) => {
      const release: Record<string, unknown> = {
        version: "3.18.2", code: 359, size: 54632448, url: apk,
        sha256: "ab".repeat(32), shaFileUrl: null,
        releaseUrl: "https://github.com/Hash-Studios/Prism/releases/tag/v3.18.2%2B359",
      };
      release[field] = value;
      localStorage.setItem(key, JSON.stringify({ fetchedAt: Date.now(), status: "ready", release }));
    }, { key: CACHE_KEY, field, value, apk: APK_URL });
    await page.route(RELEASES_URL, (route) => route.fulfill({ json: [] }));
    await page.goto("/download");
    await expect(page.getByTestId("apk-status")).toContainText("No APK is available yet");
  });
}

for (const url of [
  "https://evil.example/prism.apk",
  "https://github.com/Hash-Studios/Prism/releases/download/../../../../../other/repo/prism.apk",
  "https://github.com/Hash-Studios/Prism/releases/download/%2e%2e/%2e%2e/%2e%2e/evil.apk",
  "https://github.com/Hash-Studios/Prism/releases/download/tag/\\..\\..\\..\\other/repo/file.apk",
  "https://github.com/Hash-Studios/Prism/releases/download/tag/../../../other\n/repo/file.apk",
]) {
  test(`rejects unsafe API download URL ${url}`, async ({ page }) => {
    const payload = releases();
    payload[1].assets[0].browser_download_url = url;
    await page.route(RELEASES_URL, (route) => route.fulfill({ json: payload }));
    await page.goto("/download");
    await expect(page.getByTestId("apk-status")).toContainText("No APK is available yet");
    await expect(page.getByRole("link", { name: /^Download APK/ })).toHaveCount(0);
  });
}

test("with no APK, the action links to the releases list, not a download", async ({ page }) => {
  await page.route(RELEASES_URL, (route) => route.fulfill({ json: [] }));
  await page.goto("/download");
  await expect(page.getByTestId("apk-status")).toContainText("No APK is available yet");
  await expect(page.getByRole("link", { name: /^Download APK/ })).toHaveCount(0);
  await expect(page.getByRole("link", { name: "Releases on GitHub", exact: true })).toHaveAttribute("href", RELEASES_PAGE_URL);
});

test("blocked storage still shows the release, one request per page load", async ({ page }) => {
  let calls = 0;
  await page.route(RELEASES_URL, (route) => { calls += 1; return route.fulfill({ json: releases() }); });
  await page.addInitScript(() => {
    Storage.prototype.setItem = () => { throw new Error("blocked"); };
  });
  await page.goto("/download");
  await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
  expect(calls).toBe(1);
  await page.reload();
  await expect(page.getByTestId("apk-details")).toContainText("3.18.2 (359)");
  expect(calls).toBe(2);
});
