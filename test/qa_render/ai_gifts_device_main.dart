// Device QA entry point: photo wallpaper, blocked AI prompt, gift, tip and redeem screens on fake data. Firebase is
// faked in Dart, so there is no account, no charge and no AI job. It uses no API that this change added, so it also
// runs on the code from before it.
// Run: fvm flutter build ios --debug --simulator -t test/qa_render/ai_gifts_device_main.dart
// ignore_for_file: depend_on_referenced_packages, invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/live_activity_channel.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ai_wallpaper/data/repositories/ai_generation_repository_impl.dart';
import 'package:Prism/features/ai_wallpaper/data/repositories/photo_wallpaper_repository.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_generation_record.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/photo_job.dart';
import 'package:Prism/features/ai_wallpaper/views/pages/ai_wallpaper_tab_page.dart';
import 'package:Prism/features/ai_wallpaper/views/pages/photo_wallpaper_page.dart';
import 'package:Prism/features/creator_tips/views/widgets/tip_sheet.dart';
import 'package:Prism/features/promo_codes/data/promo_code_repository.dart';
import 'package:Prism/features/promo_codes/domain/entities/promo_code.dart';
import 'package:Prism/features/promo_codes/views/redeem_code_sheet.dart';
import 'package:Prism/features/public_profile/views/widgets/gift_pass_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' show Fake;

import '../support/fake_app_analytics.dart';
import '../support/in_memory_local_store.dart';

/// A public Prism Studio wall, and the same wall after the server's real `finishImage`, which adds the watermark.
const String _photoUrl =
    'https://raw.githubusercontent.com/Hash-Studios/Prism/qa/screenshots/qa-2026-12-24/ai-gifts/source.jpg';
const String _resultUrl =
    'https://raw.githubusercontent.com/Hash-Studios/Prism/qa/screenshots/qa-2026-12-24/ai-gifts/result.jpg';

final GlobalKey<NavigatorState> _navigator = GlobalKey<NavigatorState>();

class _Core extends FirebasePlatform {
  final FirebaseAppPlatform _app = FirebaseAppPlatform(
    defaultFirebaseAppName,
    const FirebaseOptions(apiKey: 'qa', appId: 'qa', messagingSenderId: 'qa', projectId: 'qa'),
  );

  @override
  List<FirebaseAppPlatform> get apps => <FirebaseAppPlatform>[_app];
  @override
  FirebaseAppPlatform app([String name = defaultFirebaseAppName]) => _app;
  @override
  Future<FirebaseAppPlatform> initializeApp({String? name, FirebaseOptions? options}) async => _app;
}

/// An account that is two days old.
class _Auth extends FirebaseAuthPlatform {
  final int _createdMs = DateTime.now().subtract(const Duration(days: 2)).millisecondsSinceEpoch;

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;
  @override
  FirebaseAuthPlatform setInitialValues({InternalUserDetails? currentUser, String? languageCode}) => this;
  @override
  UserPlatform? get currentUser => _User(
    this,
    _MultiFactor(this),
    InternalUserDetails(
      userInfo: InternalUserInfo(
        uid: 'qa-user',
        isAnonymous: false,
        isEmailVerified: true,
        creationTimestamp: _createdMs,
      ),
      providerData: const <Map<Object?, Object?>?>[],
    ),
  );
  @override
  Stream<UserPlatform?> authStateChanges() => Stream<UserPlatform?>.value(currentUser);
  @override
  Stream<UserPlatform?> idTokenChanges() => Stream<UserPlatform?>.value(currentUser);
  @override
  Stream<UserPlatform?> userChanges() => Stream<UserPlatform?>.value(currentUser);
}

class _User extends UserPlatform {
  _User(super.auth, super.multiFactor, super.user);
}

class _MultiFactor extends MultiFactorPlatform {
  _MultiFactor(super.auth);
}

/// Takes 10 coins and gives them back, like the server.
class _Functions extends FirebaseFunctionsPlatform {
  _Functions() : super(null, 'qa');

  @override
  FirebaseFunctionsPlatform delegateFor({FirebaseApp? app, required String region}) => this;
  @override
  HttpsCallablePlatform httpsCallable(String? origin, String name, HttpsCallableOptions options) =>
      _Callable(this, origin, name, options, null);
}

class _Callable extends HttpsCallablePlatform {
  _Callable(super.functions, super.origin, super.name, super.options, super.uri);

  @override
  Future<dynamic> call([Object? parameters]) async {
    final bool refund = name == 'awardCoins';
    return <String, Object>{
      'success': true,
      'changed': true,
      'previousBalance': refund ? 890 : 900,
      'currentBalance': refund ? 900 : 890,
      'delta': refund ? 10 : -10,
      'transactionId': 'qa-charge',
    };
  }
}

class _Online implements ConnectivityService {
  @override
  Future<bool> hasConnection() async => true;
  @override
  Stream<bool> get onConnectionChange => const Stream<bool>.empty();
}

/// Refuses every prompt, like the worker does for a blocked one.
class _AiRepository extends Fake implements AiGenerationRepositoryImpl {
  @override
  Future<List<AiGenerationRecord>> fetchHistory({required String userId, int limit = 50}) async =>
      const <AiGenerationRecord>[];
  @override
  Future<List<AiGenerationRecord>> fetchLocalHistory({required String userId, int limit = 50}) async =>
      const <AiGenerationRecord>[];
  @override
  Future<String?> loadPrompt({required String userId}) async => 'a deepfake nude portrait';
  @override
  Future<void> savePrompt({required String userId, required String prompt}) async {}
  @override
  Future<AiGenerationRecord> generate({
    required String prompt,
    required AiStylePreset stylePreset,
    required AiQualityTier qualityTier,
    required String targetSize,
    required AiChargeMode chargeMode,
    required int coinsSpent,
    int? seed,
    String? format,
    String? foldedPrompt,
    String? revealedPrompt,
    String? chargeTxId,
    String? remixOf,
  }) async => throw AiGenerationApiException(message: 'qa', code: 'unsafe_prompt', statusCode: 422);
}

Future<Uint8List> _download(String url) async {
  final HttpClientResponse response = await (await HttpClient().getUrl(Uri.parse(url))).close();
  final BytesBuilder bytes = BytesBuilder();
  await response.forEach(bytes.add);
  return bytes.takeBytes();
}

PhotoWallpaperRepository _photoRepository() => PhotoWallpaperRepository(
  () => _download(_photoUrl),
  (_) async => const PhotoSize(540, 1170),
  (Uint8List bytes, _) async => bytes,
  (_) async => <String, Object?>{
    'jobId': 'qa-job',
    'state': 'succeeded',
    'imageUrl': _resultUrl,
    'width': 1206,
    'height': 2622,
    'watermarked': true,
  },
  (_) async => <String, Object?>{'state': 'unknown'},
  () async => null,
  (_) async {},
);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FirebasePlatform.instance = _Core();
  FirebaseAuthPlatform.instance = _Auth();
  FirebaseFunctionsPlatform.instance = _Functions();
  LiveActivityChannel.isSupportedPlatform = () => false;
  AnalyticsRuntime.instance = FakeAppAnalytics();
  getIt.registerSingleton<ConnectivityService>(_Online());
  getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
  app_state.prismUser = app_constants.createGuestPrismUser()
    ..id = 'qa-user'
    ..name = 'Mira'
    ..coins = 900
    ..premium = false
    ..loggedIn = true;
  CoinsService.instance.balanceNotifier.value = 900;
  toasts.overlayResolver = () => _navigator.currentState?.overlay;
  runApp(
    MaterialApp(
      navigatorKey: _navigator,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      theme: kLightTheme,
      darkTheme: kDarkTheme,
      home: const _Menu(),
    ),
  );
}

class _Menu extends StatelessWidget {
  const _Menu();

  void _page(Widget page) =>
      unawaited(_navigator.currentState!.push(MaterialPageRoute<void>(builder: (BuildContext _) => page)));

  @override
  Widget build(BuildContext context) {
    final Map<String, VoidCallback> states = <String, VoidCallback>{
      'QA photo': () => _page(PhotoWallpaperPage(repository: _photoRepository())),
      'QA AI': () => _page(AiWallpaperTabPage(repository: _AiRepository())),
      'QA gift': () => showPrismSheet<void>(
        context,
        builder: (_) => const GiftPassSheet(recipientUid: 'qa-ana', recipientName: 'Ana'),
      ),
      'QA tip': () => showTipSheet(context, creatorUid: 'qa-ana', creatorName: 'Ana', source: 'profile'),
      'QA code': () => showRedeemCodeSheet(
        context,
        source: RedeemSheetSource.settings,
        initialCode: '7KQ2MPXR4D',
        repository: PromoCodeRepository(call: (_, _) async => <String, Object?>{'ok': false, 'reason': 'rate_limited'}),
      ),
    };
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final MapEntry<String, VoidCallback> state in states.entries)
              TextButton(onPressed: state.value, child: Text(state.key)),
          ],
        ),
      ),
    );
  }
}
