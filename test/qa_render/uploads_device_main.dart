// Device QA entry point: the Create sheet, the upload flow, Your uploads and the weekly challenge on fake data.
// A small server inside the app answers the callables, so no Firebase project, account or real upload is used.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/debug/creator_stats_emulator.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/upload_quota.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/creator_walls/creator_walls.dart';
import 'package:Prism/features/navigation/views/widgets/upload_bottom_panel.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_limits.dart';
import 'package:Prism/features/weekly_challenges/biz/weekly_challenges_cubit.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/features/weekly_challenges/domain/repositories/weekly_challenges_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:auto_route/auto_route.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:path_provider/path_provider.dart';

import '../support/fake_app_analytics.dart';
import '../support/fake_firestore_client.dart';
import '../support/in_memory_local_store.dart';

const List<String> _previews = <String>[
  '4f2935aee606c4a151ce2a5cd20570e729bfbf38b0b40fbeea65bb1b193c1730',
  '17178b61fa1febf9269a5ebab8fbffd627e0ba2211edc7262516d990e60f089a',
];

String _previewUrl(int index) => 'https://img.prismwalls.com/previews/${_previews[index % _previews.length]}.img';

/// Answers the callables the upload screens use, with the server's own rules for the weekly slot.
class _Callables {
  int weeklyUsed = 0;
  int resubmissionsUsed = 0;
  bool canSell = false;
  int _files = 0;

  Future<void> start() async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 5055);
    server.listen((HttpRequest request) async {
      final Object? body = jsonDecode(await utf8.decoder.bind(request).join());
      final Map<String, Object?> data = Map<String, Object?>.from((body! as Map)['data'] as Map? ?? const {});
      final String name = request.uri.pathSegments.last;
      final Object? result = _answer(name, data);
      request.response
        ..statusCode = result == null ? HttpStatus.tooManyRequests : HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode(
            result == null
                ? {
                    'error': {
                      'status': 'RESOURCE_EXHAUSTED',
                      'message': name == 'githubPutFile'
                          ? 'Free weekly wallpaper upload limit reached.'
                          : 'resubmission-limit',
                    },
                  }
                : {'result': result},
          ),
        );
      await request.response.close();
    });
  }

  Object? _answer(String name, Map<String, Object?> data) {
    final String path = data['path']?.toString() ?? '';
    switch (name) {
      case 'githubPutFile':
        if (path.startsWith('thumb_')) {
          if (weeklyUsed >= UploadQuota.freeUploadsPerWeek) return null;
          weeklyUsed++;
        }
        return {
          'content': {'path': path, 'sha': 'sha${_files++}', 'download_url': _previewUrl(_files)},
          'sourceKind': 'github',
        };
      case 'githubDeleteFile':
        if (path.startsWith('thumb_') && weeklyUsed > 0) weeklyUsed--;
        return {'deleted': true};
      case 'submitWallResubmission':
        if (resubmissionsUsed >= maxResubmissions) return null;
        final String wallDocId = 'wall_resub_qa$resubmissionsUsed';
        final Map<String, dynamic> wall = _wall(1, wallDocId)
          ..['title'] = (data['metadata']! as Map<Object?, Object?>)['title'];
        _firestore.add(FirebaseCollections.walls, wallDocId, wall);
        return {
          'wallDocId': wallDocId,
          'logicalId': wallDocId,
          'attempt': ++resubmissionsUsed,
          'operationId': data['operationId'],
        };
      case 'setWallPrice':
        return {'success': false, 'reason': 'creator_wall_seller_no_approved_wall', 'price': 0};
      case 'getUploadLimits':
        return {
          'weeklyUsed': weeklyUsed,
          'resubmissionsUsed': data['rejectedDocId'] == null ? null : resubmissionsUsed,
          'canSell': data['seller'] == true ? canSell : null,
        };
      default:
        return <String, Object?>{};
    }
  }
}

class _Client extends FakeFirestoreClient {
  final StreamController<void> _changed = StreamController<void>.broadcast();

  @override
  Stream<List<T>> watchQuery<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) async* {
    List<T> rows() => <T>[
      for (final entry in (docs[spec.collection] ?? const <String, Map<String, dynamic>>{}).entries)
        map(entry.value, entry.key),
    ];
    yield rows();
    await for (final _ in _changed.stream) {
      yield rows();
    }
  }

  void add(String collection, String id, Map<String, dynamic> data) {
    (docs[collection] ??= <String, Map<String, dynamic>>{})[id] = data;
    _changed.add(null);
  }

  @override
  Future<void> deleteDoc(String collection, String id, {required String sourceTag}) async {
    docs[collection]?.remove(id);
    _changed.add(null);
  }
}

class _Picker extends ImagePickerPlatform {
  _Picker(this.files);

  final List<File> files;

  @override
  Future<List<XFile>> getMultiImageWithOptions({MultiImagePickerOptions options = const MultiImagePickerOptions()}) =>
      _copies(options.limit ?? files.length);

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => (await _copies(1)).first;

  Future<List<XFile>> _copies(int count) async {
    final Directory folder = await (await getTemporaryDirectory()).createTemp('picked');
    return <XFile>[
      for (final (int i, File file) in files.take(count).indexed)
        XFile((await file.copy('${folder.path}/photo_$i.jpg')).path),
    ];
  }
}

class _Challenges implements WeeklyChallengesRepository {
  int entries = 0;

  @override
  Future<List<WeeklyChallenge>> list({required bool past, bool forceRefresh = false}) async =>
      past ? const <WeeklyChallenge>[] : <WeeklyChallenge>[_challenge];

  @override
  Future<ChallengeDetail> get(String challengeId, ChallengeSort sort, {bool forceRefresh = false}) async =>
      ChallengeDetail(challenge: _challenge, entries: const <ChallengeEntry>[], myEntryCount: entries);

  @override
  Future<({bool voted, int voteCount})> setVote(String challengeId, String entryId, {required bool vote}) async =>
      (voted: vote, voteCount: 0);
}

final WeeklyChallenge _challenge = WeeklyChallenge(
  id: 'qa',
  theme: 'Quiet horizons',
  state: ChallengeState.open,
  opensAt: DateTime.utc(2020),
  closesAt: DateTime.utc(2027),
);

final _Callables _server = _Callables();
final _Client _firestore = _Client();
final _Challenges _challenges = _Challenges();

class _Router extends RootStackRouter {
  @override
  RouteType get defaultRouteType => AppRouter().defaultRouteType;

  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo('QaMenu', builder: (_) => const _Menu()),
    ),
    AutoRoute(path: '/challenges/:challengeId', page: WeeklyChallengeRoute.page),
    AutoRoute(path: '/edit-wall', page: EditWallRoute.page),
    AutoRoute(path: '/upload-wall', page: UploadWallRoute.page),
    AutoRoute(path: '/review', page: ReviewRoute.page),
  ];
}

Future<void> _setUsed(int used) async {
  _server.weeklyUsed = used;
  if (getIt.isRegistered<SettingsLocalDataSource>()) await getIt.unregister<SettingsLocalDataSource>();
  getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
  for (int i = 0; i < used; i++) {
    await UploadQuota.incrementWeeklyUploads();
  }
}

Map<String, dynamic> _wall(int preview, String name) => <String, dynamic>{
  'id': name,
  'email': app_state.prismUser.email,
  'title': 'Red dunes',
  'desc': '',
  'category': 'Nature',
  'tags': <String>['desert'],
  'createdAt': DateTime.now(),
  'wallpaper_url': _previewUrl(preview),
  'wallpaper_thumb': _previewUrl(preview),
  'wallpaper_path': '$name.jpg',
  'wallpaper_sha': 'a$name',
  'thumb_path': 'thumb_$name.jpg',
  'thumb_sha': 'b$name',
  'size': '3.20MB',
  'resolution': '1440x3200',
  'review': false,
};

void _seedUploads() {
  _firestore.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{'p1': _wall(0, 'p1')};
  _firestore.docs[FirebaseCollections.rejectedWalls] = <String, Map<String, dynamic>>{
    'r1': <String, dynamic>{..._wall(1, 'r1'), 'rejectionReason': 'Low resolution'},
  };
}

Future<File> _download(int index, Directory folder) async {
  final HttpClientResponse response = await (await HttpClient().getUrl(Uri.parse(_previewUrl(index)))).close();
  final File file = File('${folder.path}/qa_source_$index.jpg');
  await response.pipe(file.openWrite());
  return file;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AnalyticsRuntime.instance = FakeAppAnalytics();
  await Firebase.initializeApp(options: CreatorStatsEmulator.options(defaultTargetPlatform));
  await _server.start();
  appFunctions.useFunctionsEmulator('127.0.0.1', 5055, automaticHostMapping: false);
  app_state.prismUser = app_constants.createGuestPrismUser()
    ..id = 'qa-user'
    ..name = 'Mira'
    ..email = 'mira@example.com'
    ..loggedIn = true;
  EconomyConfig.current = EconomyConfig.fromMap(<String, dynamic>{
    'flags': <String, dynamic>{'creatorWallsEnabled': true},
  });
  CreatorWallsFlag.debugEnabled = true;
  getIt
    ..registerSingleton<FirestoreClient>(_firestore)
    ..registerFactory<WeeklyChallengesCubit>(() => WeeklyChallengesCubit(_challenges));
  await _setUsed(0);
  final Directory folder = await getTemporaryDirectory();
  final List<File> sources = <File>[for (int i = 0; i < 3; i++) await _download(i, folder)];
  ImagePickerPlatform.instance = _Picker(sources);
  final _Router router = _Router();
  runApp(
    MaterialApp.router(
      routerConfig: router.config(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      theme: kLightTheme,
      darkTheme: kDarkTheme,
    ),
  );
}

class _Menu extends StatelessWidget {
  const _Menu();

  Future<void> _create(BuildContext context, int used) async {
    await _setUsed(used);
    if (context.mounted) await showPrismSheet<void>(context, builder: (_) => const UploadBottomPanel());
  }

  Future<void> _challenge(BuildContext context, {required int used, required int entries}) async {
    await _setUsed(used);
    _challenges.entries = entries;
    if (context.mounted) unawaited(context.router.push(WeeklyChallengeRoute(challengeId: 'qa')));
  }

  Future<void> _uploads(BuildContext context, {required int used, required int resubmissions}) async {
    await _setUsed(used);
    _seedUploads();
    _server.resubmissionsUsed = resubmissions;
    if (context.mounted) unawaited(context.router.push(ReviewRoute()));
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, VoidCallback> actions = <String, VoidCallback>{
      'QA create 0 used': () => _create(context, 0),
      'QA create 3 used': () => _create(context, 3),
      'QA create now': () => showPrismSheet<void>(context, builder: (_) => const UploadBottomPanel()),
      'QA challenge limit': () => _challenge(context, used: 3, entries: 0),
      'QA challenge 1 entry': () => _challenge(context, used: 1, entries: 1),
      'QA uploads 1 try used': () => _uploads(context, used: 2, resubmissions: 1),
      'QA uploads 3 tries used': () => _uploads(context, used: 3, resubmissions: 3),
    };
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final MapEntry<String, VoidCallback> action in actions.entries)
              TextButton(onPressed: action.value, child: Text(action.key)),
          ],
        ),
      ),
    );
  }
}
