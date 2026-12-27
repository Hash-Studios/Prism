import 'package:Prism/features/in_app_notifications/domain/entities/in_app_notification_entity.dart';
import 'package:Prism/features/in_app_notifications/domain/notification_copy.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../in_app_notification_fixture.dart';

void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  test('structured notification copy localizes known server message kinds', () {
    final InAppNotificationEntity item = notification(
      'follow',
      title: 'Legacy title',
      body: 'Legacy body',
    ).copyWith(copyKind: 'newFollower', copyArgs: const <String, Object?>{'followerName': 'Asha'});

    expect(localizedNotificationCopy(item, l10n), (
      title: 'You have a new follower! 🎉',
      body: 'Asha is now following you.',
    ));
  });

  test('creator news shows the reason, and falls back to the stored copy without one', () async {
    ({String title, String body}) copy(String kind, Map<String, Object?> args, AppLocalizations l10n) =>
        localizedNotificationCopyData(kind, args, fallbackTitle: 'stored', fallbackBody: 'stored body', l10n: l10n);
    const Map<String, Object?> rejected = {'wallTitle': 'Blue hour', 'reason': 'Low resolution'};

    expect(copy('wallRejected', rejected, l10n), (
      title: 'Wallpaper rejected',
      body: '"Blue hour" was not approved. Reason: Low resolution',
    ));
    expect(copy('wallRejected', {'wallTitle': '', 'reason': 'Low resolution'}, l10n).body, 'Reason: Low resolution');
    expect(copy('wallRejected', {'wallTitle': 'Blue hour', 'reason': ''}, l10n).body, 'stored body');
    expect(copy('wallRestored', {'wallTitle': 'Blue hour'}, l10n).title, 'Your wallpaper is back');
    expect(copy('commentHidden', {'wallTitle': ''}, l10n).body, 'Other people can no longer see your comment.');

    final AppLocalizations de = await AppLocalizations.delegate.load(const Locale('de'));
    expect(copy('wallRejected', rejected, de).title, 'Hintergrundbild abgelehnt');
  });

  test('challenge winner uses the matched backend kind and theme argument', () {
    expect(
      localizedNotificationCopyData(
        'challengeWinner',
        {'theme': 'Quiet oceans'},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (title: 'Your wallpaper won', body: 'Your entry won the weekly challenge: Quiet oceans.'),
    );
  });

  test('unknown and historical notifications keep stored copy', () {
    final InAppNotificationEntity item = notification(
      'legacy',
      title: 'Old announcement',
      body: 'Written before structured copy was added.',
    );

    expect(localizedNotificationCopy(item, l10n), (
      title: 'Old announcement',
      body: 'Written before structured copy was added.',
    ));
  });

  test('report notification copy localizes known and unknown wire labels', () {
    expect(
      localizedNotificationCopyData(
        'reportNeedsReview',
        const <String, Object?>{'contentType': 'user', 'reason': 'spam'},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (
        title: l10n.notifPushReportReviewTitle,
        body: l10n.notifPushReportReviewBody(l10n.coreContentReportUser, l10n.coreReportReasonSpam),
      ),
    );
    expect(
      localizedNotificationCopyData(
        'reportNeedsReview',
        const <String, Object?>{'contentType': 'unrecognized', 'reason': 'unrecognized'},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (
        title: l10n.notifPushReportReviewTitle,
        body: l10n.notifPushReportReviewBody(l10n.notifReportUnknownContentType, l10n.coreReportReasonOther),
      ),
    );
    expect(
      localizedNotificationCopyData(
        'newContentReport',
        const <String, Object?>{'contentType': 'setup', 'reason': 'harassment', 'targetId': 'wall-17'},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (
        title: l10n.notifPushNewContentReportTitle,
        body: l10n.notifPushNewContentReportBody(
          l10n.coreContentReportWallpaper,
          l10n.coreReportReasonHarassment,
          'wall-17',
        ),
      ),
    );
    expect(
      localizedNotificationCopyData(
        'newContentReport',
        const <String, Object?>{'contentType': 'unknown', 'reason': 'unknown', 'targetId': 'user-8'},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (
        title: l10n.notifPushNewContentReportTitle,
        body: l10n.notifPushNewContentReportBody(
          l10n.notifReportUnknownContentType,
          l10n.coreReportReasonOther,
          'user-8',
        ),
      ),
    );
  });

  test('an empty or whitespace wall title uses the untitled approval copy', () {
    for (final String wallTitle in <String>['', '   ']) {
      expect(
        localizedNotificationCopyData(
          'wallApprovedForArtist',
          <String, Object?>{'wallTitle': wallTitle},
          fallbackTitle: '',
          fallbackBody: '',
          l10n: l10n,
        ),
        (title: l10n.notifPushWallApprovedArtistTitle, body: l10n.notifPushWallApprovedArtistBodyUntitled),
      );
    }
  });

  test('a tip names the sender, the amount and the wall', () {
    expect(
      localizedNotificationCopyData(
        'tipReceived',
        const <String, Object?>{'senderName': 'Ava', 'amount': 25, 'wallTitle': 'Neon rain'},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (title: 'Ava tipped you 25 coins for Neon rain', body: 'See your tips in your creator stats.'),
    );
  });

  test('a tip without a wall title omits the wall', () {
    expect(
      localizedNotificationCopyData(
        'tipReceived',
        const <String, Object?>{'senderName': 'Ava', 'amount': 25, 'wallTitle': ''},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (title: 'Ava tipped you 25 coins', body: 'See your tips in your creator stats.'),
    );
  });

  test('a tip amount given as an int is shown as digits', () {
    final copy = localizedNotificationCopyData(
      'tipReceived',
      const <String, Object?>{'senderName': 'Ava', 'amount': 25, 'wallTitle': ''},
      fallbackTitle: '',
      fallbackBody: '',
      l10n: l10n,
    );
    expect(copy.title, contains('25'));
  });

  test('a daily tip digest counts the tips and the coins', () {
    expect(
      localizedNotificationCopyData(
        'tipsReceived',
        const <String, Object?>{'tipCount': 3, 'coins': 60},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (title: 'You got 3 tips today', body: '60 coins in all. See them in your creator stats.'),
    );
  });

  test('a filled wall request shows the request text as the body', () {
    expect(
      localizedNotificationCopyData(
        'wallRequestFilled',
        const <String, Object?>{'requestText': 'dark minimal mountains'},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (title: 'Your request is here', body: 'dark minimal mountains'),
    );
  });

  test('a wrapped-ready notification names the year', () {
    expect(
      localizedNotificationCopyData(
        'wrappedReady',
        const <String, Object?>{'year': 2026},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (title: 'Your 2026 in Prism is here', body: 'See the walls you saved, your colours and your creators.'),
    );
  });

  test('an empty or whitespace WOTD title uses the untitled audience copy', () {
    for (final String wallTitle in <String>['', '   ']) {
      expect(
        localizedNotificationCopyData(
          'wotdForAudience',
          <String, Object?>{'wallTitle': wallTitle},
          fallbackTitle: '',
          fallbackBody: '',
          l10n: l10n,
        ),
        (title: l10n.notifPushWotdAudienceTitle, body: l10n.notifPushWotdAudienceBodyUntitled),
      );
    }
  });

  test('a wall remix names the remixer and the wall', () {
    final InAppNotificationEntity item = notification(
      'wall_remixed',
      title: 'Legacy title',
      body: 'Legacy body',
    ).copyWith(copyKind: 'wallRemixed', copyArgs: const <String, Object?>{'remixerName': 'Asha', 'wallTitle': 'Koi'});

    expect(localizedNotificationCopy(item, l10n), (title: l10n.notifPushWallRemixedTitle, body: 'Asha remixed Koi.'));
  });

  test('a wall remix with an empty wall title uses the untitled copy', () {
    final InAppNotificationEntity item = notification(
      'wall_remixed',
      title: 'Legacy title',
      body: 'Legacy body',
    ).copyWith(copyKind: 'wallRemixed', copyArgs: const <String, Object?>{'remixerName': 'Asha', 'wallTitle': '  '});

    expect(localizedNotificationCopy(item, l10n), (
      title: l10n.notifPushWallRemixedTitle,
      body: 'Asha remixed your wallpaper.',
    ));
  });

  test('an Editors Choice pick names the wall in the inbox copy', () {
    final InAppNotificationEntity item = notification(
      'editors_choice',
      title: 'Legacy title',
      body: 'Legacy body',
    ).copyWith(copyKind: 'editorsChoicePicked', copyArgs: const <String, Object?>{'wallTitle': 'Dusk'});

    expect(localizedNotificationCopy(item, l10n), (
      title: "Your wallpaper is an Editors' Choice",
      body: 'Our editors picked Dusk. Everyone can find it on Home.',
    ));
  });

  test('an Editors Choice pick with no wall title uses the untitled copy', () {
    final InAppNotificationEntity item = notification(
      'editors_choice',
      title: 'Legacy title',
      body: 'Legacy body',
    ).copyWith(copyKind: 'editorsChoicePicked', copyArgs: const <String, Object?>{'wallTitle': '  '});

    expect(localizedNotificationCopy(item, l10n), (
      title: "Your wallpaper is an Editors' Choice",
      body: 'Our editors picked your wallpaper. Everyone can find it on Home.',
    ));
  });

  test('a comment push names the commenter and the wall, and shows the comment', () {
    String title(String wallTitle) => localizedNotificationCopyData(
      'wallCommented',
      <String, Object?>{'commenterName': 'Ava', 'wallTitle': wallTitle, 'text': 'Love the colours'},
      fallbackTitle: '',
      fallbackBody: '',
      l10n: l10n,
    ).title;
    expect(title('Neon rain'), 'Ava commented on Neon rain');
    expect(title(' '), 'Ava commented on your wall');
    expect(
      localizedNotificationCopyData(
        'wallCommented',
        const <String, Object?>{'commenterName': 'Ava', 'wallTitle': '', 'text': 'Love the colours'},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ).body,
      'Love the colours',
    );
  });

  test('a desktop version approval names the wall', () {
    expect(
      localizedNotificationCopyData(
        'desktopVersionApproved',
        const <String, Object?>{'wallTitle': 'Neon rain'},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (title: 'Your desktop version is live', body: '"Neon rain" now has a desktop version.'),
    );
  });

  test('a desktop version approval with a blank wall title uses the untitled copy', () {
    expect(
      localizedNotificationCopyData(
        'desktopVersionApproved',
        const <String, Object?>{'wallTitle': '   '},
        fallbackTitle: '',
        fallbackBody: '',
        l10n: l10n,
      ),
      (title: 'Your desktop version is live', body: 'Your wallpaper now has a desktop version.'),
    );
  });

  test('a desktop version rejection shows the admin reason', () {
    expect(
      localizedNotificationCopyData(
        'desktopVersionRejected',
        const <String, Object?>{'wallTitle': 'Neon rain', 'reason': 'Image is blurry'},
        fallbackTitle: '',
        fallbackBody: 'Stored body',
        l10n: l10n,
      ),
      (title: 'Desktop version not approved', body: 'Reason: Image is blurry'),
    );
  });

  test('a desktop version rejection with a blank reason keeps the fallback body', () {
    expect(
      localizedNotificationCopyData(
        'desktopVersionRejected',
        const <String, Object?>{'reason': '  '},
        fallbackTitle: '',
        fallbackBody: 'Stored body',
        l10n: l10n,
      ),
      (title: 'Desktop version not approved', body: 'Stored body'),
    );
  });
}
