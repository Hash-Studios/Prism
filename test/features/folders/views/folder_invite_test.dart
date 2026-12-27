import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_invite.dart';
import 'package:Prism/features/folders/domain/repositories/shared_folders_repository.dart';
import 'package:Prism/features/folders/views/folder_invite.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_app_analytics.dart';

class _Repository extends Fake implements SharedFoldersRepository {
  // Made inside the test, so that the fake clock of the test drives it.
  late final Completer<Result<FolderInvite>> invite = Completer<Result<FolderInvite>>();

  @override
  Future<Result<FolderInvite>> createInvite(String folderId) => invite.future;
}

void main() {
  const MethodChannel shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
  late _Repository repository;
  late List<MethodCall> shares;

  void signIn(String id) => app_state.prismUser = app_constants.createGuestPrismUser()
    ..id = id
    ..loggedIn = true;

  setUp(() {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    repository = _Repository();
    getIt.registerSingleton<SharedFoldersRepository>(repository);
    shares = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(shareChannel, (
      call,
    ) async {
      shares.add(call);
      return 'shared';
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(shareChannel, null);
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
    AnalyticsRuntime.reset();
  });

  for (final (String what, void Function() change, int sheets) in <(String, void Function(), int)>[
    ('opens the share sheet for the person who made it', () {}, 1),
    ('is not shared after the session ended', () => app_state.prismUser = app_constants.createGuestPrismUser(), 0),
    (
      'is not shared by another account',
      () => app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'someone-else'
        ..loggedIn = true,
      0,
    ),
  ]) {
    testWidgets('a folder invite $what', (tester) async {
      signIn('owner');
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SizedBox()),
        ),
      );
      final DateTime at = DateTime.utc(2026, 12, 27);
      bool finished = false;
      final Future<void> done = inviteToFolder(
        tester.element(find.byType(Scaffold)),
        FolderEntity(
          id: 'work',
          ownerId: 'owner',
          name: 'Work',
          createdAt: at,
          updatedAt: at,
          itemCount: 1,
          covers: const <String>[],
        ),
        source: 'test',
      );
      unawaited(done.then((_) => finished = true));
      change();
      repository.invite.complete(Result.success(FolderInvite(code: 'ABCDEFGHJK', folderId: 'work', expiresAt: at)));
      // The short link has 6 s before the plain link is shared.
      for (int i = 0; i < 10 && !finished; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(finished, isTrue);

      expect(shares, hasLength(sheets));
    });
  }
}
