// Device QA entry point for Settings, Report a problem and account deletion: the real app with a fake signed-in user.
// DeleteAccountService is replaced, so no account can be deleted, and Firestore is replaced after sign-in.
// Run: fvm flutter build ios --debug --simulator -t test/qa_render/settings_help_device_main.dart
// ignore_for_file: depend_on_referenced_packages
import 'dart:async';

import 'package:Prism/core/account/delete_account_service.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/session/data/report_problem_service.dart' show ReportTrigger;
import 'package:Prism/features/session/views/widgets/report_problem_sheet.dart';
import 'package:Prism/main.dart' as prism;
import 'package:auto_route/auto_route.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../support/fake_firestore_client.dart';

const String _uid = 'qa-user';
const Duration _serverAnswersAfter = Duration(seconds: 50);
const String _wall =
    'https://img.prismwalls.com/previews/17178b61fa1febf9269a5ebab8fbffd627e0ba2211edc7262516d990e60f089a.img';

class _Auth extends FirebaseAuthPlatform {
  UserPlatform? user;

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;
  @override
  FirebaseAuthPlatform setInitialValues({InternalUserDetails? currentUser, String? languageCode}) => this;
  @override
  UserPlatform? get currentUser => user;
  @override
  Stream<UserPlatform?> authStateChanges() => Stream<UserPlatform?>.value(user);
  @override
  Stream<UserPlatform?> idTokenChanges() => Stream<UserPlatform?>.value(user);
  @override
  Stream<UserPlatform?> userChanges() => Stream<UserPlatform?>.value(user);
  @override
  Future<void> signOut() async => user = null;
}

class _User extends UserPlatform {
  _User(FirebaseAuthPlatform auth)
    : super(
        auth,
        _MultiFactor(auth),
        InternalUserDetails(
          userInfo: InternalUserInfo(uid: _uid, isAnonymous: false, isEmailVerified: true),
          providerData: const <Map<Object?, Object?>?>[],
        ),
      );
}

class _MultiFactor extends MultiFactorPlatform {
  _MultiFactor(super.auth);
}

final _Auth _auth = _Auth();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FirebaseAuthPlatform.instance = _auth;
  _fakeDeletion(StateError('QA: the server refused'));
  unawaited(prism.main());
  Timer.periodic(const Duration(seconds: 1), (Timer timer) {
    final BuildContext? context = PaywallOrchestrator.instance.navigatorContext?.call();
    final OverlayState? overlay = context == null ? null : Navigator.of(context).overlay;
    if (overlay == null) return;
    timer.cancel();
    overlay.insert(OverlayEntry(builder: (_) => const _Menu()));
  });
}

BuildContext get _root => PaywallOrchestrator.instance.navigatorContext!()!;

/// A null [error] is a deletion that works.
void _fakeDeletion(Object? error) {
  DeleteAccountService.instance = DeleteAccountService(
    reauthenticate: () async {},
    deleteOnServer: () async {
      await Future<void>.delayed(_serverAnswersAfter);
      if (error != null) throw error;
    },
    signOut: () async {
      _auth.user = null;
      app_state.prismUser = createGuestPrismUser();
      return true;
    },
    clearLocalData: (_) async {},
  );
}

void _signIn() {
  if (_auth.user != null) return;
  getIt.unregister<FirestoreClient>();
  getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient());
  _auth.user = _User(_auth);
  app_state.prismUser = createGuestPrismUser()
    ..id = _uid
    ..name = 'Mira'
    ..username = 'mira'
    ..email = 'mira@example.com'
    ..loggedIn = true;
  _root.read<FavouriteWallsBloc>().add(
    FavouriteWallsEvent.synced(
      userId: _uid,
      items: <FavouriteWallEntity>[
        for (int i = 1; i <= 3; i++)
          PrismFavouriteWall(
            id: 'qa-$i',
            wallpaper: PrismWallpaper(
              core: WallpaperCore(
                id: 'qa-$i',
                source: WallpaperSource.prism,
                fullUrl: _wall,
                thumbnailUrl: _wall,
                authorName: 'Mira',
              ),
            ),
          ),
      ],
    ),
  );
}

void _openSettings({Object? deletionError}) {
  _signIn();
  _fakeDeletion(deletionError);
  unawaited(_root.router.root.push(const SettingsRoute()));
}

/// Hides when a case is picked. A long press on the top centre of the screen shows it again.
class _Menu extends StatefulWidget {
  const _Menu();

  @override
  State<_Menu> createState() => _MenuState();
}

class _MenuState extends State<_Menu> {
  bool _open = true;

  Widget _button(String label, VoidCallback run) => FilledButton(
    onPressed: () {
      setState(() => _open = false);
      run();
    },
    child: Text(label),
  );

  @override
  Widget build(BuildContext context) => _open
      ? Positioned(
          top: 120,
          left: 40,
          right: 40,
          child: Material(
            color: Colors.transparent,
            child: Column(
              children: <Widget>[
                _button(
                  'QA settings, delete fails',
                  () => _openSettings(deletionError: StateError('QA: the server refused')),
                ),
                _button(
                  'QA settings, answer lost',
                  () => _openSettings(
                    deletionError: FirebaseFunctionsException(code: 'unavailable', message: 'QA: offline'),
                  ),
                ),
                _button('QA settings, delete works', _openSettings),
                _button(
                  'QA report',
                  () => unawaited(showReportProblemSheet(_root, source: 'qa', trigger: ReportTrigger.settings)),
                ),
              ],
            ),
          ),
        )
      : Positioned(
          top: 0,
          left: 140,
          right: 140,
          height: 50,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onLongPress: () => setState(() => _open = true)),
        );
}
