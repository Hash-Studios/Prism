// Device QA entry point: Your uploads and the inbox on fake data. No Firebase, no account, no network writes.
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/in_app_notifications/domain/entities/in_app_notification_entity.dart';
import 'package:Prism/features/in_app_notifications/domain/usecases/notifications_usecases.dart';
import 'package:Prism/features/in_app_notifications/views/pages/notification_screen.dart';
import 'package:Prism/features/wallpaper_upload/views/pages/review_screen.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:mocktail/mocktail.dart';

import '../features/in_app_notifications/in_app_notification_fixture.dart';
import '../support/fake_app_analytics.dart';
import '../support/fake_firestore_client.dart';

class _Router extends Mock implements StackRouter {}

class _Fetch extends Mock implements FetchNotificationsUseCase {}

class _Mark extends Mock implements MarkNotificationAsReadUseCase {}

class _Delete extends Mock implements DeleteNotificationUseCase {}

class _DeleteMany extends Mock implements DeleteNotificationsByIdsUseCase {}

class _Clear extends Mock implements ClearNotificationsUseCase {}

class _MarkAll extends Mock implements MarkAllNotificationsAsReadUseCase {}

class _Restore extends Mock implements RestoreNotificationsUseCase {}

class _Client extends FakeFirestoreClient {
  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    final bool rejected = spec.collection == FirebaseCollections.rejectedWalls;
    return Stream<List<T>>.value(<T>[
      map(<String, dynamic>{
        'createdAt': DateTime(2026, 12, rejected ? 18 : 21, 10, 5),
        'wallpaper_thumb':
            'https://img.prismwalls.com/previews/${rejected ? '4f2935aee606c4a151ce2a5cd20570e729bfbf38b0b40fbeea65bb1b193c1730' : '17178b61fa1febf9269a5ebab8fbffd627e0ba2211edc7262516d990e60f089a'}.img',
        'size': '3.20MB',
        'resolution': '1440x3200',
        'review': false,
        if (rejected) 'rejectionReason': 'Low resolution',
      }, rejected ? 'r1' : 'p1'),
    ]);
  }
}

InAppNotificationEntity _new(String id, String title, String body, String kind, Map<String, Object?> args, int hour) =>
    notification(
      id,
      title: title,
      body: body,
      createdAt: DateTime.now().subtract(Duration(minutes: hour)),
    ).copyWith(copyKind: kind, copyArgs: args);

List<InAppNotificationEntity> _inbox(bool fresh) => <InAppNotificationEntity>[
  if (fresh) ...<InAppNotificationEntity>[
    _new(
      'a',
      'Your wallpaper is back',
      'We took back our decision on "Red dunes". You do not need to do anything.',
      'wallRestored',
      <String, Object?>{'wallTitle': 'Red dunes'},
      1,
    ),
    _new(
      'b',
      'Wallpaper rejected',
      '"Blue hour" was not approved. Reason: Low resolution',
      'wallRejected',
      <String, Object?>{'wallTitle': 'Blue hour', 'reason': 'Low resolution'},
      2,
    ),
    _new(
      'c',
      'Your comment was hidden',
      'Other people can no longer see your comment on "Neon rain".',
      'commentHidden',
      <String, Object?>{'wallTitle': 'Neon rain'},
      3,
    ),
  ] else
    notification('l', title: 'Wallpaper Rejected', body: 'Low resolution', createdAt: DateTime.now()),
];

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  AnalyticsRuntime.instance = FakeAppAnalytics();
  app_state.prismUser = app_constants.createGuestPrismUser()
    ..id = 'qa-user'
    ..name = 'Mira'
    ..email = 'mira@example.com'
    ..loggedIn = true;
  registerFallbackValue(const FetchNotificationsParams(syncRemote: true));
  getIt.registerSingleton<FirestoreClient>(_Client());
  runApp(
    StackRouterScope(
      controller: _Router(),
      stateHash: 0,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        debugShowCheckedModeBanner: false,
        theme: kLightTheme,
        darkTheme: kDarkTheme,
        home: const _Menu(),
      ),
    ),
  );
}

class _Menu extends StatelessWidget {
  const _Menu();

  void _open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  void _openInbox(BuildContext context, {required bool fresh}) {
    final _Fetch fetch = _Fetch();
    when(() => fetch(any())).thenAnswer((_) async => Result.success(_inbox(fresh)));
    if (getIt.isRegistered<InAppNotificationsBloc>()) getIt.unregister<InAppNotificationsBloc>();
    getIt.registerSingleton<InAppNotificationsBloc>(
      InAppNotificationsBloc(fetch, _Mark(), _Delete(), _DeleteMany(), _Clear(), _MarkAll(), _Restore()),
    );
    _open(context, const NotificationScreen());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextButton(onPressed: () => _open(context, const ReviewScreen()), child: const Text('QA uploads')),
          TextButton(onPressed: () => _openInbox(context, fresh: false), child: const Text('QA inbox old')),
          TextButton(onPressed: () => _openInbox(context, fresh: true), child: const Text('QA inbox new')),
        ],
      ),
    ),
  );
}
