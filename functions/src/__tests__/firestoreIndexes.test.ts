import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {join} from "node:path";
import test from "node:test";

type Index = {collectionGroup: string; queryScope: string; fields: Array<{fieldPath: string; order?: string; arrayConfig?: string}>};
type Override = {collectionGroup: string; fieldPath: string; ttl?: boolean};

const fixtureRoot = process.env.PRISM_REPO_ROOT ?? join(__dirname, "../../..");
const config = JSON.parse(readFileSync(join(fixtureRoot, "firestore.indexes.json"), "utf8")) as {
  indexes: Index[];
  fieldOverrides: Override[];
};
const rulesText = readFileSync(join(fixtureRoot, "firestore.rules"), "utf8");

test("walls have the tag search index: tags contains, review, newest first", () => {
  const index = config.indexes.find((i) => i.collectionGroup === "walls" &&
    i.fields[0]?.fieldPath === "tags" && i.fields[0].arrayConfig === "CONTAINS");
  assert.ok(index);
  assert.deepEqual(index.fields.slice(1).map((f) => [f.fieldPath, f.order]), [["review", "ASCENDING"], ["createdAt", "DESCENDING"]]);
});

test("walls have the search terms index next to the tag index: protected asset fields, searchTerms contains, review, newest first", () => {
  const index = config.indexes.find((i) => i.collectionGroup === "walls" &&
    i.fields.some((f) => f.fieldPath === "searchTerms"));
  assert.ok(index);
  assert.deepEqual(index.fields.map((f) => [f.fieldPath, f.order ?? f.arrayConfig]), [
    ["originalProtected", "ASCENDING"],
    ["wallpaper_url", "ASCENDING"],
    ["wallpaper_path", "ASCENDING"],
    ["wallpaper_sha", "ASCENDING"],
    ["thumb_path", "ASCENDING"],
    ["thumb_sha", "ASCENDING"],
    ["searchTerms", "CONTAINS"],
    ["review", "ASCENDING"],
    ["createdAt", "DESCENDING"],
  ]);
});

test("view rate docs expire through a TTL policy on expireAt", () => {
  assert.ok(config.fieldOverrides.some((o) => o.collectionGroup === "viewRate" && o.fieldPath === "expireAt" && o.ttl === true));
});

test("wall action rate docs and daily stats docs expire through a TTL policy on expireAt", () => {
  for (const collectionGroup of ["wallActionRate", "wallpaper_stats_daily"]) {
    assert.ok(config.fieldOverrides.some((o) => o.collectionGroup === collectionGroup && o.fieldPath === "expireAt" &&
      o.ttl === true), collectionGroup);
  }
});

test("walls have the colour search index: colors contains, review, newest first", () => {
  const index = config.indexes.find((i) => i.collectionGroup === "walls" &&
    i.fields[0]?.fieldPath === "colors" && i.fields[0].arrayConfig === "CONTAINS");
  assert.ok(index);
  assert.deepEqual(index.fields.slice(1).map((f) => [f.fieldPath, f.order]),
    [["review", "ASCENDING"], ["createdAt", "DESCENDING"], ["__name__", "DESCENDING"]]);
});

test("walls have the depth feed index: review, depth.tier in, newest first", () => {
  const index = config.indexes.find((i) => i.collectionGroup === "walls" &&
    i.fields[1]?.fieldPath === "depth.tier");
  assert.ok(index);
  assert.deepEqual(index.fields.map((f) => [f.fieldPath, f.order]),
    [["review", "ASCENDING"], ["depth.tier", "ASCENDING"], ["createdAt", "DESCENDING"], ["__name__", "DESCENDING"]]);
});

test("walls have the spatial feed index: review, spatial.tier in, newest first", () => {
  const index = config.indexes.find((i) => i.collectionGroup === "walls" &&
    i.fields[1]?.fieldPath === "spatial.tier");
  assert.ok(index);
  assert.deepEqual(index.fields.map((f) => [f.fieldPath, f.order]),
    [["review", "ASCENDING"], ["spatial.tier", "ASCENDING"], ["createdAt", "DESCENDING"], ["__name__", "DESCENDING"]]);
});

const hasIndex = (collectionGroup: string, fields: Array<[string, string]>, queryScope = "COLLECTION") =>
  config.indexes.some((i) => i.collectionGroup === collectionGroup &&
    i.queryScope === queryScope &&
    JSON.stringify(i.fields.map((f) => [f.fieldPath, f.order])) === JSON.stringify(fields));

for (const protectedAssets of [false, true]) {
  const prefix: Array<[string, string]> = protectedAssets ?
    ["originalProtected", "wallpaper_url", "wallpaper_path", "wallpaper_sha", "thumb_path", "thumb_sha"]
      .map((field): [string, string] => [field, "ASCENDING"]) : [];
  const variant = protectedAssets ? "protected" : "legacy";

  test(`category bootstrap has the ${variant} desktop index`, () => {
    const fields: Array<[string, string]> = [...prefix, ["review", "ASCENDING"], ["desktopVariant.v", "ASCENDING"]];
    assert.ok(hasIndex("walls", fields) || hasIndex("walls", [...fields, ["__name__", "ASCENDING"]]));
  });

  test(`category bootstrap has the ${variant} Prism-first category index`, () => {
    assert.ok(hasIndex("walls", [...prefix, ["category", "ASCENDING"], ["review", "ASCENDING"],
      ["createdAt", "DESCENDING"], ["__name__", "DESCENDING"]]));
  });

  test(`category bootstrap has the ${variant} Prism-source feed index`, () => {
    assert.ok(hasIndex("walls", [...prefix, ["review", "ASCENDING"],
      ["createdAt", "DESCENDING"], ["__name__", "DESCENDING"]]));
  });
}

test("economy v2 indexes: weekly xp leaderboard, drop reservation queue, active boosts", () => {
  assert.ok(hasIndex("usersv2", [["xpWeek.weekKey", "ASCENDING"], ["xpWeek.xp", "DESCENDING"]]));
  assert.ok(hasIndex("walls", [["dropReserved", "ASCENDING"], ["review", "ASCENDING"], ["createdAt", "ASCENDING"]]));
  assert.ok(hasIndex("boosts", [["endsAt", "ASCENDING"], ["startsAt", "DESCENDING"]]));
  assert.ok(hasIndex("draws", [["status", "ASCENDING"], ["settledAt", "DESCENDING"]]));
});

test("quest event rate docs expire through a TTL policy on expireAt", () => {
  assert.ok(config.fieldOverrides.some((o) => o.collectionGroup === "questEventRate" && o.fieldPath === "expireAt" &&
    o.ttl === true));
});

test("folders have the owner index: ownerId, newest update first", () => {
  assert.ok(hasIndex("folders", [["ownerId", "ASCENDING"], ["updatedAt", "DESCENDING"]]));
});

test("folders have the shared-with-you index: memberIds contains, newest update first", () => {
  const index = config.indexes.find((i) => i.collectionGroup === "folders" && i.fields[0]?.fieldPath === "memberIds");
  assert.ok(index);
  assert.deepEqual(index.fields.map((f) => [f.fieldPath, f.order ?? (f as {arrayConfig?: string}).arrayConfig]),
    [["memberIds", "CONTAINS"], ["updatedAt", "DESCENDING"]]);
});

test("folder items: account deletion finds them by owner across folders, repair reads the newest by owner", () => {
  const override = config.fieldOverrides.find((o) => o.collectionGroup === "items" && o.fieldPath === "ownerId") as
    (Override & {indexes: Array<{order?: string; queryScope: string}>}) | undefined;
  assert.ok(override);
  // An override replaces the default single-field indexes, so the client's per-folder query keeps its own scope.
  assert.deepEqual(override.indexes.map((i) => [i.order, i.queryScope]),
    [["ASCENDING", "COLLECTION"], ["ASCENDING", "COLLECTION_GROUP"]]);
  assert.ok(hasIndex("items", [["ownerId", "ASCENDING"], ["addedAt", "DESCENDING"]]));
});

test("walls have the remix index: remixOf, review, newest first", () => {
  assert.ok(hasIndex("walls", [["remixOf", "ASCENDING"], ["review", "ASCENDING"], ["createdAt", "DESCENDING"],
    ["__name__", "DESCENDING"]]));
});

test("walls have the protected spatial index the app queries: protected asset fields, review, spatial.tier, newest first", () => {
  const protectedFields = ["originalProtected", "wallpaper_url", "wallpaper_path", "wallpaper_sha", "thumb_path", "thumb_sha"]
    .map((field): [string, string] => [field, "ASCENDING"]);
  assert.ok(hasIndex("walls", [...protectedFields, ["review", "ASCENDING"], ["spatial.tier", "ASCENDING"],
    ["createdAt", "DESCENDING"], ["__name__", "DESCENDING"]]));
});

test("walls have the protected Editors' Choice index the app queries: protected asset fields, review, newest pick first", () => {
  const protectedFields = ["originalProtected", "wallpaper_url", "wallpaper_path", "wallpaper_sha", "thumb_path", "thumb_sha"]
    .map((field): [string, string] => [field, "ASCENDING"]);
  assert.ok(hasIndex("walls", [...protectedFields, ["review", "ASCENDING"], ["editorsChoiceAt", "DESCENDING"],
    ["__name__", "DESCENDING"]]));
});

test("wall requests have the status and hidden indexes for top, new, filled and the token search", () => {
  for (const [field, order] of [["voteCount", "DESCENDING"], ["createdAt", "DESCENDING"], ["filledAt", "DESCENDING"]]) {
    assert.ok(hasIndex("wallRequests", [["status", "ASCENDING"], ["hidden", "ASCENDING"], [field, order]]), field);
  }
  assert.ok(config.indexes.some((i) => i.collectionGroup === "wallRequests" &&
    JSON.stringify(i.fields.map((f) => [f.fieldPath, f.order ?? f.arrayConfig])) ===
      JSON.stringify([["status", "ASCENDING"], ["hidden", "ASCENDING"], ["tokens", "CONTAINS"]])));
});

test("wall request votes have a collection group index on uid for account deletion", () => {
  const override = config.fieldOverrides.find((o) => o.collectionGroup === "votes" && o.fieldPath === "uid") as
    (Override & {indexes: Array<{order?: string; queryScope: string}>}) | undefined;
  assert.ok(override);
  assert.ok(override.indexes.some((i) => i.order === "ASCENDING" && i.queryScope === "COLLECTION_GROUP"));
});

test("daily creator stats queue has its oldest-ready composite index", () => {
  assert.ok(hasIndex("creatorStatsDailyQueue", [
    ["state", "ASCENDING"], ["firstEnqueuedAt", "ASCENDING"], ["__name__", "ASCENDING"],
  ]));
});

test("all eight private creator stats collections have explicit client read and write denials", () => {
  for (const collection of [
    "creatorStatsHistory",
    "creatorStatsCache",
    "creatorStatsDailyCheckpoints",
    "creatorStatsFolderMarkers",
    "creatorStatsRemixMarkers",
    "creatorStatsWeeklyMarkers",
    "creatorStatsDailyQueue",
    "creatorStatsProcessorState",
  ]) {
    const match = new RegExp(`match /${collection}/\\{document=\\*\\*\\} \\{ allow read, write: if false; \\}`);
    assert.match(rulesText, match, collection);
  }
});

test("daily creator stats payload fields do not get single-field indexes or TTL", () => {
  const unindexedFields = [
    ["creatorStatsDailyQueue", "schemaVersion"],
    ["creatorStatsDailyQueue", "sourcePath"],
    ["creatorStatsDailyQueue", "incarnation"],
    ["creatorStatsDailyQueue", "sourceCreatedAt"],
    ["creatorStatsDailyQueue", "wallId"],
    ["creatorStatsDailyQueue", "day"],
    ["creatorStatsDailyQueue", "counters"],
    ["creatorStatsDailyQueue", "failure"],
    ["creatorStatsDailyQueue", "updatedAt"],
    ["creatorStatsDailyCheckpoints", "schemaVersion"],
    ["creatorStatsDailyCheckpoints", "sourcePath"],
    ["creatorStatsDailyCheckpoints", "incarnation"],
    ["creatorStatsDailyCheckpoints", "sourceCreatedAt"],
    ["creatorStatsDailyCheckpoints", "wallId"],
    ["creatorStatsDailyCheckpoints", "day"],
    ["creatorStatsDailyCheckpoints", "counters"],
    ["creatorStatsProcessorState", "schemaVersion"],
    ["creatorStatsProcessorState", "owner"],
    ["creatorStatsProcessorState", "leaseUntil"],
    ["creatorStatsProcessorState", "notBefore"],
  ];
  for (const [collectionGroup, fieldPath] of unindexedFields) {
    const override = config.fieldOverrides.find((o) => o.collectionGroup === collectionGroup && o.fieldPath === fieldPath) as
      (Override & {indexes?: Array<unknown>}) | undefined;
    assert.ok(override, `${collectionGroup}.${fieldPath} override`);
    assert.deepEqual(override.indexes, [], `${collectionGroup}.${fieldPath} indexes`);
    assert.notEqual(override.ttl, true, `${collectionGroup}.${fieldPath} TTL`);
  }
  for (const collectionGroup of ["creatorStatsDailyQueue", "creatorStatsDailyCheckpoints", "creatorStatsProcessorState"]) {
    assert.ok(!config.fieldOverrides.some((o) => o.collectionGroup === collectionGroup && o.ttl === true), collectionGroup);
  }
});

test("wall comments have the visible feed index: state, createdAt newest first", () => {
  assert.ok(hasIndex("comments", [["state", "ASCENDING"], ["createdAt", "DESCENDING"]]));
});

test("wall comments have a collection group index on authorUid for account deletion", () => {
  const override = config.fieldOverrides.find((o) => o.collectionGroup === "comments" && o.fieldPath === "authorUid") as
    (Override & {indexes: Array<{order?: string; queryScope: string}>}) | undefined;
  assert.ok(override);
  assert.deepEqual(override.indexes.map((i) => [i.order, i.queryScope]),
    [["ASCENDING", "COLLECTION"], ["ASCENDING", "COLLECTION_GROUP"]]);
});

test("desktop submissions have the admin queue index: state, newest first", () => {
  const index = config.indexes.find((i) => i.collectionGroup === "desktopSubmissions");
  assert.ok(index);
  assert.deepEqual(index.fields.map((f) => [f.fieldPath, f.order]), [["state", "ASCENDING"], ["createdAt", "DESCENDING"]]);
});

test("home setups have an index for every list the app reads", () => {
  const shapes = config.indexes.filter((i) => i.collectionGroup === "homeSetups")
    .map((i) => i.fields.map((f) => `${f.fieldPath} ${f.order ?? f.arrayConfig}`).join(", ")).sort();
  assert.deepEqual(shapes, [
    "creatorUid ASCENDING, createdAt DESCENDING",
    "creatorUid ASCENDING, state ASCENDING, approvedAt DESCENDING",
    "facets CONTAINS, state ASCENDING, approvedAt DESCENDING",
    "facets CONTAINS, state ASCENDING, saveCount DESCENDING, approvedAt DESCENDING",
    "state ASCENDING, approvedAt DESCENDING",
    "state ASCENDING, saveCount DESCENDING, approvedAt DESCENDING",
    "state ASCENDING, submittedAt ASCENDING",
  ]);
});

const shapeOf = (i: Index) => i.fields.map((f) => [f.fieldPath, f.order ?? f.arrayConfig]);
const hasTtl = (collectionGroup: string) =>
  config.fieldOverrides.some((o) => o.collectionGroup === collectionGroup && o.fieldPath === "expireAt" && o.ttl === true);
const PROTECTED = ["originalProtected", "wallpaper_url", "wallpaper_path", "wallpaper_sha", "thumb_path", "thumb_sha"];

test("the docs' named indexes exist: desktopVariant.v, creatorDirectory, releaseAt", () => {
  assert.ok(hasIndex("walls", [["review", "ASCENDING"], ["desktopVariant.v", "ASCENDING"]]));
  assert.ok(config.indexes.some((i) => i.collectionGroup === "creatorDirectory" &&
    JSON.stringify(shapeOf(i)) === JSON.stringify([["categories", "CONTAINS"], ["rank", "ASCENDING"]])));
  assert.ok(hasIndex("walls", [["review", "ASCENDING"], ["releaseAt", "ASCENDING"]]));
});

test("the three search kind indexes keep the protected fields before review, the kind field and newest first", () => {
  for (const kindField of ["kind", "desktopVariant.width", "variantIndex"]) {
    assert.ok(config.indexes.some((i) => i.collectionGroup === "walls" &&
      JSON.stringify(i.fields.slice(0, 6).map((f) => f.fieldPath)) === JSON.stringify(PROTECTED) &&
      i.fields[6]?.fieldPath === "review" && i.fields[7]?.fieldPath === kindField &&
      i.fields[8]?.fieldPath === "createdAt" && i.fields[8]?.order === "DESCENDING"), kindField);
  }
});

test("rate and quota docs expire through a TTL policy on expireAt", () => {
  for (const collectionGroup of ["followedByCache", "followedByRateDaily", "photoSearchRate", "shareLinkQuota"]) {
    assert.ok(hasTtl(collectionGroup), collectionGroup);
  }
});

test("place freeze has the placeUsers index for its week sum: weekKey, count", () => {
  assert.ok(config.indexes.some((index) => index.collectionGroup === "placeUsers" &&
    index.fields.map((field) => field.fieldPath).join(",") === "weekKey,count"));
});

test("the app's newest frozen Place wall query has its index: status, endsAt newest first", () => {
  assert.ok(config.indexes.some((index) => index.collectionGroup === "placeCanvases" &&
    index.fields.map((field) => `${field.fieldPath}:${field.order}`).join(",") === "status:ASCENDING,endsAt:DESCENDING"));
});
