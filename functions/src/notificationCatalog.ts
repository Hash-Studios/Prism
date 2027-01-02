/** English notification copy is the compatibility fallback for old clients and unsupported locales. */
export type NotificationCopy =
  | { kind: "creatorStatsWeekly"; week: string }
  | { kind: "creatorFundPaid"; coins: number; week: string }
  | { kind: "challengeWinner"; theme: string }
  | { kind: "wallApprovedForArtist"; wallTitle: string }
  | { kind: "desktopVersionApproved"; wallTitle: string }
  | { kind: "desktopVersionRejected"; wallTitle: string; reason: string }
  | { kind: "setupApproved"; setupName: string }
  | { kind: "setupRejected"; setupName: string; reason: string }
  | { kind: "wallRejected"; wallTitle: string; reason: string }
  | { kind: "wallRestored"; wallTitle: string }
  | { kind: "commentHidden"; wallTitle: string }
  | { kind: "reviewQueueWaiting"; wallCount: number; oldestDays: number }
  | { kind: "wallLiveForFollowers"; artistName: string; wallTitle: string }
  | { kind: "wallsReleasedForArtist"; wallCount: number; wallTitle: string }
  | { kind: "wallsReleasedForFollowers"; artistName: string; wallCount: number }
  | { kind: "wallApprovedForAdmin"; wallTitle: string; artistName: string }
  | { kind: "wallRemixed"; remixerName: string; wallTitle: string }
  | { kind: "editorsChoicePicked"; wallTitle: string }
  | { kind: "newFollower"; followerName: string }
  | { kind: "streakReminder" }
  | { kind: "wotdForCreator" }
  | { kind: "wotdForAudience"; wallTitle: string }
  | { kind: "winBack2"; interests: string }
  | { kind: "winBack7" }
  | { kind: "winBack14" }
  | { kind: "winBack30" }
  | { kind: "winBack60" }
  | { kind: "dropLive"; wallCount: number }
  | { kind: "dropLastCall"; dropTitle: string; hoursLeft: number }
  | { kind: "galleryDrop"; wallCount: number; tags: string }
  | {
      kind: "followDigest";
      artistName: string;
      secondArtistName: string;
      creatorCount: number;
      wallCount: number;
      tags: string;
    }
  | { kind: "folderDigest"; folderName: string; folderCount: number; wallCount: number; tags: string }
  | {
      kind: "topicDigest";
      topicKey: string;
      topicName: string;
      secondTopicKey: string;
      secondTopicName: string;
      topicCount: number;
      wallCount: number;
      tags: string;
    }
  | { kind: "folderActivity"; adderName: string; folderName: string; wallCount: number; otherCount: number }
  | { kind: "wallRequestFilled"; requestText: string }
  | { kind: "drawWinner" }
  | { kind: "wrappedReady"; year: number }
  | { kind: "placeWallReady"; contributors: number }
  | { kind: "giftReceived"; senderName: string }
  | { kind: "tipReceived"; senderName: string; amount: number; wallTitle: string }
  | { kind: "tipsReceived"; tipCount: number; coins: number }
  | { kind: "wallCommented"; commenterName: string; wallTitle: string; text: string }
  | { kind: "reportNeedsReview"; contentType: string; reason: string }
  | {
      kind: "newContentReport";
      contentType: string;
      reason: string;
      targetId: string;
    }
  | { kind: "wallSubmittedForReview"; artistName: string; artistEmail: string }
  | { kind: "custom"; title: string; body: string };

export interface RenderedNotificationCopy {
  kind: NotificationCopy["kind"];
  args: Record<string, string | number>;
  title: string;
  body: string;
}

export interface NativeNotificationLocalization {
  titleKey: string;
  titleArgs: string[];
  bodyKey: string;
  bodyArgs: string[];
}

export const NATIVE_LOCALIZATION_TOPIC_SUFFIX = "_loc_v1";

export function nativeLocalizationTopic(topic: string): string {
  return topic.endsWith(NATIVE_LOCALIZATION_TOPIC_SUFFIX) ?
    topic :
    `${topic}${NATIVE_LOCALIZATION_TOPIC_SUFFIX}`;
}

export function isNativeLocalizationTopic(topic: string): boolean {
  return topic.endsWith(NATIVE_LOCALIZATION_TOPIC_SUFFIX);
}

/** Renders server-owned notification copy. User-authored names and titles are passed as arguments. */
export function renderNotificationCopy(
  copy: NotificationCopy,
): RenderedNotificationCopy {
  switch (copy.kind) {
  case "creatorStatsWeekly":
    return {kind: copy.kind, args: {week: copy.week}, title: "Your walls this week",
      body: `See how your walls did in ${copy.week}.`};
  case "creatorFundPaid":
    return {kind: copy.kind, args: {coins: copy.coins, week: copy.week},
      title: copy.coins === 1 ? "You earned 1 coin from the Creator fund" :
        `You earned ${copy.coins.toLocaleString("en-US")} coins from the Creator fund`,
      body: "See your share in Creator stats."};
  case "challengeWinner":
    return {kind: copy.kind, args: {theme: copy.theme}, title: "You won the weekly challenge",
      body: `Your wallpaper won “${copy.theme}”. See the results.`};
  case "wallApprovedForArtist":
    return {
      kind: copy.kind,
      args: {wallTitle: copy.wallTitle},
      title: "Your wallpaper is live! 🎉",
      body: copy.wallTitle ?
        `"${copy.wallTitle}" has been approved and is now visible to everyone.` :
        "Your wallpaper has been approved and is now visible to everyone.",
    };
  case "desktopVersionApproved":
    return {
      kind: copy.kind,
      args: {wallTitle: copy.wallTitle},
      title: "Your desktop version is live",
      body: copy.wallTitle ?
        `"${copy.wallTitle}" now has a desktop version.` :
        "Your wallpaper now has a desktop version.",
    };
  case "desktopVersionRejected":
    return {
      kind: copy.kind,
      args: {wallTitle: copy.wallTitle, reason: copy.reason},
      title: "Desktop version not approved",
      body: `Reason: ${copy.reason}`,
    };
  case "setupApproved":
    return {
      kind: copy.kind,
      args: {setupName: copy.setupName},
      title: "Your setup is live",
      body: `People can now find "${copy.setupName}" in Setups.`,
    };
  case "setupRejected":
    return {
      kind: copy.kind,
      args: {setupName: copy.setupName, reason: copy.reason},
      title: `"${copy.setupName}" needs a change`,
      body: `Reason: ${copy.reason}`,
    };
  case "wallRejected": {
    const reason = copy.reason ? `Reason: ${copy.reason}` : "Open Your uploads to see it.";
    return {
      kind: copy.kind,
      args: {wallTitle: copy.wallTitle, reason: copy.reason},
      title: "Wallpaper rejected",
      body: copy.wallTitle ? `"${copy.wallTitle}" was not approved. ${reason}` : reason,
    };
  }
  case "wallRestored":
    return {
      kind: copy.kind,
      args: {wallTitle: copy.wallTitle},
      title: "Your wallpaper is back",
      body: copy.wallTitle ?
        `We took back our decision on "${copy.wallTitle}". You do not need to do anything.` :
        "We took back our decision on your wallpaper. You do not need to do anything.",
    };
  case "commentHidden":
    return {
      kind: copy.kind,
      args: {wallTitle: copy.wallTitle},
      title: "Your comment was hidden",
      body: copy.wallTitle ?
        `Other people can no longer see your comment on "${copy.wallTitle}".` :
        "Other people can no longer see your comment.",
    };
  case "reviewQueueWaiting":
    return {
      kind: copy.kind,
      args: {wallCount: copy.wallCount, oldestDays: copy.oldestDays},
      title: copy.wallCount === 1 ? "1 wall is waiting for review" : `${copy.wallCount} walls are waiting for review`,
      body: copy.oldestDays < 1 ? "Nothing has waited longer than a day." :
        copy.oldestDays === 1 ? "The oldest has waited 1 day." : `The oldest has waited ${copy.oldestDays} days.`,
    };
  case "wallLiveForFollowers":
    return {
      kind: copy.kind,
      args: {artistName: copy.artistName, wallTitle: copy.wallTitle},
      title: `New wall by ${copy.artistName}`,
      body: `"${copy.wallTitle}" is now live on Prism.`,
    };
  case "wallApprovedForAdmin":
    return {
      kind: copy.kind,
      args: {wallTitle: copy.wallTitle, artistName: copy.artistName},
      title: "Wall approved ✅",
      body: `"${copy.wallTitle}" by ${copy.artistName} is now live.`,
    };
  case "newFollower":
    return {
      kind: copy.kind,
      args: {followerName: copy.followerName},
      title: "You have a new follower! 🎉",
      body: `${copy.followerName} is now following you.`,
    };
  case "streakReminder":
    return {
      kind: copy.kind,
      args: {},
      title: "Your streak is about to break!",
      body: "Open Prism now to keep your login streak alive 🔥",
    };
  case "wotdForCreator":
    return {
      kind: copy.kind,
      args: {},
      title: "Your wallpaper is the Wall of the Day",
      body: "Prism picked your wallpaper for everyone today. Thank you for sharing it.",
    };
  case "wotdForAudience":
    return {
      kind: copy.kind,
      args: {wallTitle: copy.wallTitle},
      title: "Today's Wall of the Day is here",
      body: copy.wallTitle || "Open Prism to see today's Wall of the Day.",
    };
  case "wrappedReady":
    return {
      kind: copy.kind,
      args: {year: copy.year},
      title: `Your ${copy.year} in Prism is here`,
      body: "See the walls you saved, your colours and your creators.",
    };
  case "winBack2":
    return {
      kind: copy.kind,
      args: {interests: copy.interests},
      title: "New walls are waiting",
      body: copy.interests || "Fresh wallpapers landed while you were away.",
    };
  case "winBack7":
    return {
      kind: copy.kind,
      args: {},
      title: "Your feed has new walls",
      body: "Fresh wallpapers landed while you were away.",
    };
  case "winBack14":
    return {
      kind: copy.kind,
      args: {},
      title: "New walls are waiting",
      body: "Come see what creators added this fortnight.",
    };
  case "winBack30":
    return {
      kind: copy.kind,
      args: {},
      title: "New AI styles to try",
      body: "Make a wallpaper that feels like you.",
    };
  case "winBack60":
    return {
      kind: copy.kind,
      args: {},
      title: "Prism misses you",
      body: "Your next favourite wall is a tap away.",
    };
  case "wallsReleasedForArtist":
    return {
      kind: copy.kind,
      args: {wallCount: copy.wallCount, wallTitle: copy.wallTitle},
      title: copy.wallCount === 1 ? "Your wall is live" : "Your walls are live",
      body: copy.wallCount !== 1 ?
        `${copy.wallCount} walls are now public on Prism.` :
        copy.wallTitle ? `"${copy.wallTitle}" is now public on Prism.` : "Your wall is now public on Prism.",
    };
  case "wallsReleasedForFollowers":
    return {
      kind: copy.kind,
      args: {artistName: copy.artistName, wallCount: copy.wallCount},
      title: `${copy.artistName} released ${copy.wallCount} walls`,
      body: "See the new set on Prism.",
    };
  case "dropLive":
    return {
      kind: copy.kind,
      args: {wallCount: copy.wallCount},
      title: "A new Drop is live",
      body:
          copy.wallCount === 1 ?
            "1 wall, this week only. Preview it before it is gone." :
            `${copy.wallCount} walls, this week only. Preview them before they are gone.`,
    };
  case "dropLastCall":
    return {
      kind: copy.kind,
      args: {dropTitle: copy.dropTitle, hoursLeft: copy.hoursLeft},
      title: "Last call on this week's Drop",
      body: `${copy.dropTitle} ends in ${copy.hoursLeft} ${copy.hoursLeft === 1 ? "hour" : "hours"}. Then these walls are gone for a month.`,
    };
  case "galleryDrop": {
    const live = renderNotificationCopy({kind: "dropLive", wallCount: copy.wallCount});
    return {
      kind: copy.kind,
      args: {wallCount: copy.wallCount, tags: copy.tags},
      title: live.title,
      body: copy.tags || live.body,
    };
  }
  case "followDigest":
    return {
      kind: copy.kind,
      args: {
        artistName: copy.artistName,
        secondArtistName: copy.secondArtistName,
        creatorCount: copy.creatorCount,
        wallCount: copy.wallCount,
        tags: copy.tags,
      },
      title: followDigestTitle(copy),
      body: copy.tags || "Tap to see them all.",
    };
  case "folderDigest":
    return {
      kind: copy.kind,
      args: {folderName: copy.folderName, folderCount: copy.folderCount, wallCount: copy.wallCount, tags: copy.tags},
      title: copy.folderCount > 1 ? `New in ${copy.folderName} and ${copy.folderCount - 1} more` :
        `New in ${copy.folderName}`,
      body: copy.tags || "Tap to see them all.",
    };
  case "topicDigest":
    return {
      kind: copy.kind,
      args: {
        topicKey: copy.topicKey,
        topicName: copy.topicName,
        secondTopicKey: copy.secondTopicKey,
        secondTopicName: copy.secondTopicName,
        topicCount: copy.topicCount,
        wallCount: copy.wallCount,
        tags: copy.tags,
      },
      title: topicDigestTitle(copy),
      body: copy.tags || "Tap to see what's new.",
    };
  case "folderActivity":
    return {
      kind: copy.kind,
      args: {adderName: copy.adderName, folderName: copy.folderName, wallCount: copy.wallCount, otherCount: copy.otherCount},
      title: copy.otherCount > 0 ?
        `${copy.adderName} and ${copy.otherCount} more added ${copy.wallCount} walls to ${copy.folderName}` :
        copy.wallCount === 1 ? `${copy.adderName} added a wall to ${copy.folderName}` :
          `${copy.adderName} added ${copy.wallCount} walls to ${copy.folderName}`,
      body: "Tap to open the folder.",
    };
  case "wallRequestFilled":
    return {
      kind: copy.kind,
      args: {requestText: copy.requestText},
      title: "Your request is here",
      body: copy.requestText,
    };
  case "drawWinner":
    return {
      kind: copy.kind,
      args: {},
      title: "You won the Prism Draw",
      body: "One month of Pro and the Prism frame are yours.",
    };
  case "tipReceived":
    return {
      kind: copy.kind,
      args: {senderName: copy.senderName, amount: copy.amount, wallTitle: copy.wallTitle},
      title: copy.wallTitle ?
        `${copy.senderName} tipped you ${copy.amount} coins for ${copy.wallTitle}` :
        `${copy.senderName} tipped you ${copy.amount} coins`,
      body: "See your tips in your creator stats.",
    };
  case "tipsReceived":
    return {
      kind: copy.kind,
      args: {tipCount: copy.tipCount, coins: copy.coins},
      title: `You got ${copy.tipCount} tips today`,
      body: `${copy.coins} coins in all. See them in your creator stats.`,
    };
  case "wallCommented":
    return {
      kind: copy.kind,
      args: {commenterName: copy.commenterName, wallTitle: copy.wallTitle, text: copy.text},
      title: copy.wallTitle ?
        `${copy.commenterName} commented on ${copy.wallTitle}` :
        `${copy.commenterName} commented on your wall`,
      body: copy.text,
    };
  case "giftReceived":
    return {
      kind: copy.kind,
      args: {senderName: copy.senderName},
      title: `${copy.senderName} sent you a 24-hour Pro pass`,
      body: "Premium collections and premium walls are open until tomorrow.",
    };
  case "reportNeedsReview":
    return {
      kind: copy.kind,
      args: {contentType: copy.contentType, reason: copy.reason},
      title: "Report waiting for review",
      body: "A content report has been waiting for review for over 12 hours.",
    };
  case "newContentReport":
    return {
      kind: copy.kind,
      args: {
        contentType: copy.contentType,
        reason: copy.reason,
        targetId: copy.targetId,
      },
      title: "New content report",
      body: "A new content report is ready for review.",
    };
  case "wallRemixed":
    return {
      kind: copy.kind,
      args: {remixerName: copy.remixerName, wallTitle: copy.wallTitle},
      title: "Your wallpaper was remixed",
      body: copy.wallTitle ?
        `${copy.remixerName} remixed ${copy.wallTitle}.` :
        `${copy.remixerName} remixed your wallpaper.`,
    };
  case "editorsChoicePicked":
    return {
      kind: copy.kind,
      args: {wallTitle: copy.wallTitle},
      title: "Your wallpaper is an Editors' Choice",
      body: copy.wallTitle ?
        `Our editors picked ${copy.wallTitle}. Everyone can find it on Home.` :
        "Our editors picked your wallpaper. Everyone can find it on Home.",
    };
  case "wallSubmittedForReview":
    return {
      kind: copy.kind,
      args: {artistName: copy.artistName, artistEmail: copy.artistEmail},
      title: "New Premium Wall for review! 🎉",
      body: `New post by ${copy.artistName} (${copy.artistEmail}) is up for review.`,
    };
  case "placeWallReady":
    return {
      kind: copy.kind,
      args: {contributors: copy.contributors},
      title: "Prism Place is a wallpaper now",
      body: `${copy.contributors} people drew it one pixel at a time. Find your pixels.`,
    };
  case "custom":
    return {kind: copy.kind, args: {}, title: copy.title, body: copy.body};
  default: {
    const exhaustive: never = copy;
    return exhaustive;
  }
  }
}

type FollowDigestShape = "one" | "solo" | "pair" | "group";

/** One creator and one wall, one creator, two creators, or more. Native resources have no plurals, so each is a key. */
export function followDigestShape(creatorCount: number, wallCount: number): FollowDigestShape {
  if (creatorCount <= 1) return wallCount <= 1 ? "one" : "solo";
  return creatorCount === 2 ? "pair" : "group";
}

function followDigestTitle(copy: Extract<NotificationCopy, {kind: "followDigest"}>): string {
  switch (followDigestShape(copy.creatorCount, copy.wallCount)) {
  case "one":
    return `${copy.artistName} posted a new wall`;
  case "solo":
    return `${copy.artistName} posted ${copy.wallCount} new walls`;
  case "pair":
    return `${copy.artistName} and ${copy.secondArtistName} posted ${copy.wallCount} new walls`;
  case "group":
    return `${copy.artistName} and ${copy.creatorCount - 1} others posted ${copy.wallCount} new walls`;
  }
}

/** One wall, one topic, two topics, or more. Native resources have no plurals, so each is a key. */
export function topicDigestShape(topicCount: number, wallCount: number): FollowDigestShape {
  if (wallCount <= 1) return "one";
  if (topicCount <= 1) return "solo";
  return topicCount === 2 ? "pair" : "group";
}

function topicDigestTitle(copy: Extract<NotificationCopy, {kind: "topicDigest"}>): string {
  switch (topicDigestShape(copy.topicCount, copy.wallCount)) {
  case "one":
    return `A new wall in ${copy.topicName}`;
  case "solo":
    return `${copy.wallCount} new walls in ${copy.topicName}`;
  case "pair":
    return `${copy.wallCount} new walls in ${copy.topicName} and ${copy.secondTopicName}`;
  case "group":
    return `${copy.wallCount} new walls in ${copy.topicName} and ${copy.topicCount - 1} other topics`;
  }
}

export function notificationCopyPayload(copy: NotificationCopy): {
  title: string;
  body: string;
  message: RenderedNotificationCopy;
} {
  const message = renderNotificationCopy(copy);
  return {title: message.title, body: message.body, message};
}

/** Native resource keys let Android and iOS localize background system banners by device locale. */
export function nativeNotificationLocalization(
  message: Pick<RenderedNotificationCopy, "kind" | "args">,
): NativeNotificationLocalization | null {
  const kind = message.kind;
  // Installed builds lack notif_push_creator_fund_paid_* resources, so the banner stays English and the inbox localizes.
  if (kind === "creatorFundPaid") return null;
  if (kind === "custom" || kind === "wallRemixed" || kind === "editorsChoicePicked" || kind === "creatorStatsWeekly" ||
    kind === "challengeWinner") return null;
  // Later tips of the day only rewrite the inbox item, so this copy never reaches a system banner.
  if (kind === "tipsReceived") return null;
  // Installed builds that advertise localization version 2 lack these resources, so they get the English copy until a
  // later localization version ships the notif_push_wall_commented_* keys.
  if (kind === "wallCommented") return null;
  // Installed builds lack notif_push_desktop_version_* resources, so banners stay English and the inbox localizes.
  if (kind === "desktopVersionApproved" || kind === "desktopVersionRejected") return null;
  // Installed builds lack notif_push_setup_* resources, so banners stay English and the inbox localizes.
  if (kind === "setupApproved" || kind === "setupRejected") return null;
  // Installed builds lack resources for these kinds, so banners stay English and the inbox localizes.
  if (kind === "wallRejected" || kind === "wallRestored" || kind === "commentHidden" ||
    kind === "reviewQueueWaiting") return null;
  // Installed builds lack notif_push_walls_released_* resources, so release banners stay English and the inbox localizes.
  if (kind === "wallsReleasedForArtist" || kind === "wallsReleasedForFollowers") return null;
  // A shared folder owner can be on a build without notif_push_folder_activity_* keys, so this copy stays English.
  if (kind === "folderActivity") return null;
  // Installed builds lack notif_push_place_wall_ready_* resources, so the banner stays English and the inbox localizes.
  if (kind === "placeWallReady") return null;

  const prefix = `notif_push_${kind.replace(/[A-Z]/g, (letter) => `_${letter.toLowerCase()}`)}`;
  const stringArg = (key: string): string => String(message.args[key] ?? "");
  let titleArgs: string[] = [];
  let bodyArgs: string[] = [];
  let titleSuffix = "";
  let bodySuffix = "";
  const tagsBody = () => {
    if (!stringArg("tags")) bodySuffix = "_untitled";
    else bodyArgs = [stringArg("tags")];
  };

  switch (kind) {
  case "wallLiveForFollowers":
    titleArgs.push(stringArg("artistName"));
    bodyArgs = [stringArg("wallTitle")];
    break;
  case "wallApprovedForArtist":
    if (!stringArg("wallTitle")) bodySuffix = "_untitled";
    else bodyArgs = [stringArg("wallTitle")];
    break;
  case "wotdForAudience":
    if (!stringArg("wallTitle")) bodySuffix = "_untitled";
    else bodyArgs = [stringArg("wallTitle")];
    break;
  case "wallApprovedForAdmin":
    bodyArgs = [stringArg("wallTitle"), stringArg("artistName")];
    break;
  case "newFollower":
    bodyArgs = [stringArg("followerName")];
    break;
  case "dropLive": {
    bodyArgs = [String(Number(message.args.wallCount ?? 0))];
    break;
  }
  case "dropLastCall": {
    bodyArgs = [
      stringArg("dropTitle"),
      String(Number(message.args.hoursLeft ?? 0)),
    ];
    break;
  }
  case "giftReceived":
    titleArgs.push(stringArg("senderName"));
    break;
  case "tipReceived":
    titleArgs = [stringArg("senderName"), String(Number(message.args.amount ?? 0))];
    if (!stringArg("wallTitle")) titleSuffix = "_untitled";
    else titleArgs.push(stringArg("wallTitle"));
    break;
  case "galleryDrop":
    // Topic pushes reach builds that predate this kind, so it uses only shipped resources: the Drop title, and the
    // pass-through body of the Wall of the Day push for the tags line.
    return stringArg("tags") ?
      {titleKey: "notif_push_drop_live_title", titleArgs: [], bodyKey: "notif_push_wotd_for_audience_body",
        bodyArgs: [stringArg("tags")]} :
      {titleKey: "notif_push_drop_live_title", titleArgs: [], bodyKey: "notif_push_drop_live_body",
        bodyArgs: [String(Number(message.args.wallCount ?? 0))]};
  case "winBack2":
    // Installed builds have no notif_push_win_back2_* resources, so this kind uses shipped ones: the day 14 title, the
    // pass-through body of the Wall of the Day push for the interests, and the day 7 body when there are none.
    return stringArg("interests") ?
      {titleKey: "notif_push_win_back14_title", titleArgs: [], bodyKey: "notif_push_wotd_for_audience_body",
        bodyArgs: [stringArg("interests")]} :
      {titleKey: "notif_push_win_back14_title", titleArgs: [], bodyKey: "notif_push_win_back7_body", bodyArgs: []};
  case "followDigest": {
    const creators = Number(message.args.creatorCount ?? 0);
    const walls = String(Number(message.args.wallCount ?? 0));
    const shape = followDigestShape(creators, Number(walls));
    titleSuffix = `_${shape}`;
    titleArgs = {
      one: [stringArg("artistName")],
      solo: [stringArg("artistName"), walls],
      pair: [stringArg("artistName"), stringArg("secondArtistName"), walls],
      group: [stringArg("artistName"), String(creators - 1), walls],
    }[shape];
    tagsBody();
    break;
  }
  case "folderDigest": {
    const folders = Number(message.args.folderCount ?? 0);
    titleSuffix = folders > 1 ? "_more" : "_one";
    titleArgs = folders > 1 ? [stringArg("folderName"), String(folders - 1)] : [stringArg("folderName")];
    tagsBody();
    break;
  }
  case "topicDigest": {
    const topics = Number(message.args.topicCount ?? 0);
    const walls = String(Number(message.args.wallCount ?? 0));
    const shape = topicDigestShape(topics, Number(walls));
    titleSuffix = `_${shape}`;
    titleArgs = {
      one: [stringArg("topicName")],
      solo: [stringArg("topicName"), walls],
      pair: [stringArg("topicName"), stringArg("secondTopicName"), walls],
      group: [stringArg("topicName"), String(topics - 1), walls],
    }[shape];
    tagsBody();
    break;
  }
  case "wallRequestFilled":
    bodyArgs = [stringArg("requestText")];
    break;
  case "reportNeedsReview":
    break;
  case "newContentReport":
    break;
  case "wallSubmittedForReview":
    bodyArgs = [stringArg("artistName"), stringArg("artistEmail")];
    break;
  case "streakReminder":
  case "wotdForCreator":
  case "winBack7":
  case "winBack14":
  case "winBack30":
  case "winBack60":
  case "drawWinner":
    break;
  case "wrappedReady":
    titleArgs = [stringArg("year")];
    break;
  default: {
    const exhaustive: never = kind;
    return exhaustive;
  }
  }

  return {
    titleKey: `${prefix}_title${titleSuffix}`,
    titleArgs,
    bodyKey: `${prefix}_body${bodySuffix}`,
    bodyArgs,
  };
}
