import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {join} from "node:path";
import test from "node:test";
import {DEFAULT_ECONOMY} from "../economy";
import {LIVE_VIDEO_LIMITS} from "../liveVideo";
import {MAX_FOLDER_EDITORS} from "../sharedFolders";
import {PLACE_BAND_ROWS, PLACE_HEIGHT, PLACE_PALETTE, PLACE_WIDTH} from "../place";
import {TIP_AMOUNTS} from "../tips";
import {CATEGORY_NAMES} from "../wallCategory";
import {REQUEST_CATEGORIES} from "../wallRequests";

// Values that live in both Dart (or Swift, or the worker) and the functions. Each test reads the other side with a regex.
const root = process.env.PRISM_REPO_ROOT ?? join(__dirname, "..", "..", "..");
const read = (path: string) => readFileSync(join(root, path), "utf8");
const strings = (block: string) => [...block.matchAll(/'([^']*)'/g)].map((m) => m[1]);
const dartInt = (source: string, name: string) => {
  const match = new RegExp(`\\b${name}\\s*=\\s*([\\d_]+(?:\\s*\\*\\s*[\\d_]+)*);`).exec(source);
  assert.ok(match, `no ${name} constant`);
  return match[1].split("*").reduce((product, part) => product * Number(part.replace(/_/g, "")), 1);
};

test("Dart prismClassifierCategories is CATEGORY_NAMES without General", () => {
  const block = /const Set<String> prismClassifierCategories = <String>\{([\s\S]*?)\};/.exec(read("lib/data/categories/category_definition.dart"));
  assert.ok(block, "category_definition.dart has no prismClassifierCategories");
  assert.deepStrictEqual(new Set(strings(block[1])), new Set(CATEGORY_NAMES.filter((name) => name !== "General")));
});

test("Dart wallRequestCategoryTags is REQUEST_CATEGORIES", () => {
  const block = /const List<String> wallRequestCategoryTags = <String>\[([\s\S]*?)\];/.exec(read("lib/features/wall_requests/domain/entities/wall_request.dart"));
  assert.ok(block, "wall_request.dart has no wallRequestCategoryTags");
  assert.deepStrictEqual(strings(block[1]), [...REQUEST_CATEGORIES]);
});

test("Dart tipAmounts is TIP_AMOUNTS", () => {
  const block = /const List<int> tipAmounts = <int>\[([^\]]*)\];/.exec(read("lib/features/creator_tips/views/widgets/tip_sheet.dart"));
  assert.ok(block, "tip_sheet.dart has no tipAmounts");
  assert.deepStrictEqual(block[1].split(",").map(Number), [...TIP_AMOUNTS]);
});

test("Dart economy spend and award defaults match DEFAULT_ECONOMY", () => {
  const source = read("lib/core/coins/economy_config.dart");
  const defaults = (cls: string) => {
    const start = source.indexOf(`class ${cls} {`);
    const block = source.slice(start, source.indexOf("factory", start));
    return [...block.matchAll(/this\.(\w+) = (-?[\d.]+),/g)].map((m): [string, number] => [m[1], Number(m[2])]);
  };
  for (const [cls, ts] of [["EconomySpend", DEFAULT_ECONOMY.spend], ["EconomyAward", DEFAULT_ECONOMY.award]] as const) {
    const pairs = defaults(cls);
    assert.ok(pairs.length > 10, `${cls} defaults not read`);
    for (const [key, value] of pairs) assert.equal((ts as Record<string, unknown>)[key], value, `${cls}.${key}`);
  }
  const daily = /this\.streakDaily = const <int>\[([^\]]*)\]/.exec(source);
  assert.ok(daily, "no streakDaily default");
  assert.deepStrictEqual(daily[1].split(",").map(Number), DEFAULT_ECONOMY.award.streakDaily);
});

test("the Cloudflare worker's AI tier prices are the server's", () => {
  const match = /AI_COIN_COST_BY_TIER[^=]*=\s*\{\s*fast:\s*(\d+),\s*balanced:\s*(\d+),\s*quality:\s*(\d+)\s*\}/
    .exec(read("infra/cloudflare/worker/src/ai.ts"));
  assert.ok(match, "ai.ts has no AI_COIN_COST_BY_TIER");
  const {aiFast, aiBalanced, aiQuality} = DEFAULT_ECONOMY.spend;
  assert.deepStrictEqual(match.slice(1).map(Number), [aiFast, aiBalanced, aiQuality]);
});

test("Dart folder limits match the server's", () => {
  const dart = (file: string) => read(`lib/features/folders/domain/entities/${file}`);
  const publicFolders = read("functions/src/publicFolders.ts");
  assert.equal(dartInt(dart("folder_entity.dart"), "folderNameMaxLength"), dartInt(publicFolders, "MAX_NAME_LENGTH"));
  assert.equal(dartInt(dart("folder_section.dart"), "folderMaxSections"), dartInt(publicFolders, "MAX_SECTIONS"));
  assert.equal(dartInt(dart("folder_member.dart"), "folderMaxEditors"), MAX_FOLDER_EDITORS);
});

test("Dart live video limits match LIVE_VIDEO_LIMITS", () => {
  const source = read("lib/features/wallpaper_upload/biz/live_upload_limits.dart");
  const limits = {} as Record<string, number>;
  for (const key of Object.keys(LIVE_VIDEO_LIMITS)) limits[key] = dartInt(source, key);
  assert.deepStrictEqual(limits, LIVE_VIDEO_LIMITS);
});

test("the iOS widget reloads at the second the Wall of the Day cron fires", () => {
  const cron = /schedule:\s*"(\d+) (\d+) \* \* \*",[^\n]*\n\s*timeZone:\s*"([^"]+)"/.exec(read("functions/src/wallOfTheDay.ts"));
  assert.ok(cron, "wallOfTheDay.ts has no daily cron with a timeZone");
  // The widget counts seconds from the UTC day start, so the cron must fire in UTC.
  assert.equal(cron[3], "UTC");
  const swift = /rotationSecondOfDay: TimeInterval = (\d+) \* 3_600 \+ (\d+) \* 60/.exec(read("ios/Runner/Shortcuts/Core/PrismWidgetCore.swift"));
  assert.ok(swift, "PrismWidgetCore.swift has no rotationSecondOfDay");
  assert.deepStrictEqual([Number(swift[1]), Number(swift[2])], [Number(cron[2]), Number(cron[1])]);
});

test("Dart Prism Place size and palette match place.ts", () => {
  const source = read("lib/features/place/domain/place_canvas.dart");
  assert.equal(dartInt(source, "placeWidth"), PLACE_WIDTH);
  assert.equal(dartInt(source, "placeHeight"), PLACE_HEIGHT);
  assert.equal(dartInt(source, "placeBandRows"), PLACE_BAND_ROWS);
  const block = /const List<int> placePalette = <int>\[([^\]]*)\];/.exec(source);
  assert.ok(block, "place_canvas.dart has no placePalette");
  const dart = [...block[1].matchAll(/0xFF([0-9A-F]{6})/g)].map((m) => `#${m[1]}`);
  assert.deepStrictEqual(dart, [...PLACE_PALETTE]);
});
