import 'package:Prism/features/followed_topics/domain/entities/followed_topic.dart';
import 'package:Prism/features/followed_topics/views/topic_copy.dart';
import 'package:Prism/features/in_app_notifications/domain/entities/in_app_notification_entity.dart';
import 'package:Prism/l10n/l10n.dart';

String _stringArg(Map<String, Object?> args, String key) => switch (args[key]) {
  final String value => value,
  _ => '',
};

int _intArg(Map<String, Object?> args, String key) => switch (args[key]) {
  final int value => value,
  _ => 0,
};

String _reportContentTypeLabel(String wireValue, AppLocalizations l10n) => switch (wireValue) {
  'user' => l10n.coreContentReportUser,
  'wall' || 'setup' => l10n.coreContentReportWallpaper,
  _ => l10n.notifReportUnknownContentType,
};

String _reportReasonLabel(String wireValue, AppLocalizations l10n) => switch (wireValue) {
  'copyright' => l10n.coreReportReasonCopyright,
  'harassment' => l10n.coreReportReasonHarassment,
  'sexual' => l10n.coreReportReasonSexual,
  'spam' => l10n.coreReportReasonSpam,
  'other' => l10n.coreReportReasonOther,
  _ => l10n.coreReportReasonOther,
};

String _followDigestTitle(Map<String, Object?> args, AppLocalizations l10n) {
  final String artist = _stringArg(args, 'artistName');
  final int creators = _intArg(args, 'creatorCount');
  final int walls = _intArg(args, 'wallCount');
  if (creators <= 1) {
    return walls <= 1 ? l10n.notifPushFollowDigestTitleOne(artist) : l10n.notifPushFollowDigestTitleSolo(artist, walls);
  }
  if (creators == 2) return l10n.notifPushFollowDigestTitlePair(artist, _stringArg(args, 'secondArtistName'), walls);
  return l10n.notifPushFollowDigestTitleGroup(artist, creators - 1, walls);
}

String _topicName(String key, String fallback, AppLocalizations l10n) =>
    FollowedTopic.parse(key)?.title(l10n) ?? fallback;

String _topicDigestTitle(Map<String, Object?> args, AppLocalizations l10n) {
  final String topic = _topicName(_stringArg(args, 'topicKey'), _stringArg(args, 'topicName'), l10n);
  final int topics = _intArg(args, 'topicCount');
  final int walls = _intArg(args, 'wallCount');
  if (walls <= 1) return l10n.notifPushTopicDigestTitleOne(topic);
  if (topics <= 1) return l10n.notifPushTopicDigestTitleSolo(walls, topic);
  if (topics == 2) {
    final String secondTopic = _topicName(
      _stringArg(args, 'secondTopicKey'),
      _stringArg(args, 'secondTopicName'),
      l10n,
    );
    return l10n.notifPushTopicDigestTitlePair(walls, topic, secondTopic);
  }
  return l10n.notifPushTopicDigestTitleGroup(walls, topic, topics - 1);
}

({String title, String body}) localizedNotificationCopy(InAppNotificationEntity notification, AppLocalizations l10n) =>
    localizedNotificationCopyData(
      notification.copyKind,
      notification.copyArgs,
      fallbackTitle: notification.title,
      fallbackBody: notification.body,
      l10n: l10n,
    );

({String title, String body}) localizedNotificationCopyData(
  String? copyKind,
  Map<String, Object?> args, {
  required String fallbackTitle,
  required String fallbackBody,
  required AppLocalizations l10n,
}) => switch (copyKind) {
  'wallApprovedForArtist' => (
    title: l10n.notifPushWallApprovedArtistTitle,
    body: _stringArg(args, 'wallTitle').trim().isEmpty
        ? l10n.notifPushWallApprovedArtistBodyUntitled
        : l10n.notifPushWallApprovedArtistBody(_stringArg(args, 'wallTitle')),
  ),
  'desktopVersionApproved' => (
    title: l10n.notifPushDesktopVersionApprovedTitle,
    body: _stringArg(args, 'wallTitle').trim().isEmpty
        ? l10n.notifPushDesktopVersionApprovedBodyUntitled
        : l10n.notifPushDesktopVersionApprovedBody(_stringArg(args, 'wallTitle')),
  ),
  'desktopVersionRejected' => (
    title: l10n.notifPushDesktopVersionRejectedTitle,
    body: _stringArg(args, 'reason').trim().isEmpty
        ? fallbackBody
        : l10n.notifPushDesktopVersionRejectedBody(_stringArg(args, 'reason')),
  ),
  'setupApproved' => (
    title: l10n.notifPushSetupApprovedTitle,
    body: l10n.notifPushSetupApprovedBody(_stringArg(args, 'setupName')),
  ),
  'setupRejected' => (
    title: l10n.notifPushSetupRejectedTitle(_stringArg(args, 'setupName')),
    body: l10n.notifPushDesktopVersionRejectedBody(_stringArg(args, 'reason')),
  ),
  'wallRejected' => (
    title: l10n.notifPushWallRejectedTitle,
    body: _stringArg(args, 'reason').trim().isEmpty
        ? fallbackBody
        : _stringArg(args, 'wallTitle').trim().isEmpty
        ? l10n.notifPushDesktopVersionRejectedBody(_stringArg(args, 'reason'))
        : l10n.notifPushWallRejectedBody(_stringArg(args, 'wallTitle'), _stringArg(args, 'reason')),
  ),
  'wallRestored' => (
    title: l10n.notifPushWallRestoredTitle,
    body: _stringArg(args, 'wallTitle').trim().isEmpty
        ? l10n.notifPushWallRestoredBodyUntitled
        : l10n.notifPushWallRestoredBody(_stringArg(args, 'wallTitle')),
  ),
  'commentHidden' => (
    title: l10n.notifPushCommentHiddenTitle,
    body: _stringArg(args, 'wallTitle').trim().isEmpty
        ? l10n.notifPushCommentHiddenBodyUntitled
        : l10n.notifPushCommentHiddenBody(_stringArg(args, 'wallTitle')),
  ),
  'wallsReleasedForArtist' => _wallsReleasedForArtist(args, l10n),
  'wallLiveForFollowers' => (
    title: l10n.notifPushWallLiveFollowersTitle(_stringArg(args, 'artistName')),
    body: l10n.notifPushWallLiveFollowersBody(_stringArg(args, 'wallTitle')),
  ),
  'wallApprovedForAdmin' => (
    title: l10n.notifPushWallApprovedAdminTitle,
    body: l10n.notifPushWallApprovedAdminBody(_stringArg(args, 'wallTitle'), _stringArg(args, 'artistName')),
  ),
  'newFollower' => (
    title: l10n.notifPushNewFollowerTitle,
    body: l10n.notifPushNewFollowerBody(_stringArg(args, 'followerName')),
  ),
  'wallRemixed' => (
    title: l10n.notifPushWallRemixedTitle,
    body: _stringArg(args, 'wallTitle').trim().isEmpty
        ? l10n.notifPushWallRemixedBodyUntitled(_stringArg(args, 'remixerName'))
        : l10n.notifPushWallRemixedBody(_stringArg(args, 'remixerName'), _stringArg(args, 'wallTitle')),
  ),
  'editorsChoicePicked' => (
    title: l10n.notifPushEditorsChoiceTitle,
    body: _stringArg(args, 'wallTitle').trim().isEmpty
        ? l10n.notifPushEditorsChoiceBodyUntitled
        : l10n.notifPushEditorsChoiceBody(_stringArg(args, 'wallTitle')),
  ),
  'creatorStatsWeekly' => (title: l10n.statsWeeklyTitle, body: l10n.statsWeeklyBody(_stringArg(args, 'week'))),
  'creatorFundPaid' => (
    title: l10n.notifPushCreatorFundPaidTitle(_intArg(args, 'coins')),
    body: l10n.notifPushCreatorFundPaidBody,
  ),
  'streakReminder' => (title: l10n.notifPushStreakReminderTitle, body: l10n.notifPushStreakReminderBody),
  'wotdForCreator' => (title: l10n.notifPushWotdCreatorTitle, body: l10n.notifPushWotdCreatorBody),
  'wotdForAudience' => (
    title: l10n.notifPushWotdAudienceTitle,
    body: _stringArg(args, 'wallTitle').trim().isEmpty
        ? l10n.notifPushWotdAudienceBodyUntitled
        : l10n.notifPushWotdAudienceBody(_stringArg(args, 'wallTitle')),
  ),
  'winBack7' => (title: l10n.notifPushWinBack7Title, body: l10n.notifPushWinBack7Body),
  'winBack14' => (title: l10n.notifPushWinBack14Title, body: l10n.notifPushWinBack14Body),
  'winBack30' => (title: l10n.notifPushWinBack30Title, body: l10n.notifPushWinBack30Body),
  'winBack60' => (title: l10n.notifPushWinBack60Title, body: l10n.notifPushWinBack60Body),
  'dropLive' => (title: l10n.notifPushDropLiveTitle, body: l10n.notifPushDropLiveBody(_intArg(args, 'wallCount'))),
  'placeWallReady' => (
    title: l10n.notifPushPlaceWallReadyTitle,
    body: l10n.notifPushPlaceWallReadyBody(_intArg(args, 'contributors')),
  ),
  'galleryDrop' => (
    title: l10n.notifPushDropLiveTitle,
    body: _stringArg(args, 'tags').trim().isEmpty
        ? l10n.notifPushDropLiveBody(_intArg(args, 'wallCount'))
        : _stringArg(args, 'tags'),
  ),
  'followDigest' => (
    title: _followDigestTitle(args, l10n),
    body: _stringArg(args, 'tags').trim().isEmpty ? l10n.notifPushFollowDigestBodyUntitled : _stringArg(args, 'tags'),
  ),
  'folderDigest' => (
    title: _intArg(args, 'folderCount') > 1
        ? l10n.notifPushFolderDigestTitleMore(_stringArg(args, 'folderName'), _intArg(args, 'folderCount') - 1)
        : l10n.notifPushFolderDigestTitleOne(_stringArg(args, 'folderName')),
    body: _stringArg(args, 'tags').trim().isEmpty ? l10n.notifPushFollowDigestBodyUntitled : _stringArg(args, 'tags'),
  ),
  'topicDigest' => (
    title: _topicDigestTitle(args, l10n),
    body: _stringArg(args, 'tags').trim().isEmpty ? l10n.notifPushTopicDigestBodyUntitled : _stringArg(args, 'tags'),
  ),
  'dropLastCall' => (
    title: l10n.notifPushDropLastCallTitle,
    body: l10n.notifPushDropLastCallBody(_stringArg(args, 'dropTitle'), _intArg(args, 'hoursLeft')),
  ),
  'drawWinner' => (title: l10n.notifPushDrawWinnerTitle, body: l10n.notifPushDrawWinnerBody),
  'wrappedReady' => (
    title: l10n.notifPushWrappedReadyTitle('${_intArg(args, 'year')}'),
    body: l10n.notifPushWrappedReadyBody,
  ),
  'challengeWinner' => (
    title: l10n.challengeWinnerNotificationTitle,
    body: l10n.challengeWinnerNotificationBody(_stringArg(args, 'theme')),
  ),
  'wallRequestFilled' => (
    title: l10n.notifPushWallRequestFilledTitle,
    body: l10n.notifPushWallRequestFilledBody(_stringArg(args, 'requestText')),
  ),
  'tipReceived' => (
    title: _stringArg(args, 'wallTitle').trim().isEmpty
        ? l10n.notifPushTipReceivedTitleUntitled(_stringArg(args, 'senderName'), '${_intArg(args, 'amount')}')
        : l10n.notifPushTipReceivedTitle(
            _stringArg(args, 'senderName'),
            '${_intArg(args, 'amount')}',
            _stringArg(args, 'wallTitle'),
          ),
    body: l10n.notifPushTipReceivedBody,
  ),
  'tipsReceived' => (
    title: l10n.notifTipsReceivedTitle(_intArg(args, 'tipCount')),
    body: l10n.notifTipsReceivedBody(_intArg(args, 'coins')),
  ),
  'wallCommented' => (
    title: _stringArg(args, 'wallTitle').trim().isEmpty
        ? l10n.notifPushWallCommentedTitleUntitled(_stringArg(args, 'commenterName'))
        : l10n.notifPushWallCommentedTitle(_stringArg(args, 'commenterName'), _stringArg(args, 'wallTitle')),
    body: _stringArg(args, 'text'),
  ),
  'giftReceived' => (
    title: l10n.notifPushGiftReceivedTitle(_stringArg(args, 'senderName')),
    body: l10n.notifPushGiftReceivedBody,
  ),
  'reportNeedsReview' => (
    title: l10n.notifPushReportReviewTitle,
    body: l10n.notifPushReportReviewBody(
      _reportContentTypeLabel(_stringArg(args, 'contentType'), l10n),
      _reportReasonLabel(_stringArg(args, 'reason'), l10n),
    ),
  ),
  'newContentReport' => (
    title: l10n.notifPushNewContentReportTitle,
    body: l10n.notifPushNewContentReportBody(
      _reportContentTypeLabel(_stringArg(args, 'contentType'), l10n),
      _reportReasonLabel(_stringArg(args, 'reason'), l10n),
      _stringArg(args, 'targetId'),
    ),
  ),
  'wallSubmittedForReview' => (
    title: l10n.notifPushWallSubmittedTitle,
    body: l10n.notifPushWallSubmittedBody(_stringArg(args, 'artistName'), _stringArg(args, 'artistEmail')),
  ),
  _ => (title: fallbackTitle, body: fallbackBody),
};

({String title, String body}) _wallsReleasedForArtist(Map<String, Object?> args, AppLocalizations l10n) {
  final Object? rawCount = args['wallCount'];
  final int count = rawCount is num ? rawCount.toInt() : int.tryParse('$rawCount') ?? 1;
  final String wallTitle = _stringArg(args, 'wallTitle').trim();
  if (count > 1) {
    return (title: l10n.notifPushWallsReleasedArtistTitleMany, body: l10n.notifPushWallsReleasedArtistBodyMany(count));
  }
  return (
    title: l10n.notifPushWallsReleasedArtistTitle,
    body: wallTitle.isEmpty
        ? l10n.notifPushWallsReleasedArtistBodyUntitled
        : l10n.notifPushWallsReleasedArtistBody(wallTitle),
  );
}
