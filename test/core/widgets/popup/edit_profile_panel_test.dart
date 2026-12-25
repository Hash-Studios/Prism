import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/account/username_service.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/widgets/popup/edit_profile_panel.dart';
import 'package:Prism/features/public_profile/views/widgets/edit_profile_header.dart';
import 'package:Prism/features/session/domain/entities/session_entity.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import '../../../support/coins_test_backend.dart';
import '../../../support/fake_app_analytics.dart';
import '../../../support/fake_firestore_client.dart';
import '../../../support/pending_image_picker.dart';
import '../../../support/profile_user_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  late FakeFirestoreClient firestore;
  late List<Map<String, Object?>> claims;
  late Future<Object?> Function(Map<String, Object?>) claimResponse;

  setUp(() async {
    await getIt.reset();
    firestore = FakeFirestoreClient();
    getIt.registerSingleton<FirestoreClient>(firestore);
    claims = <Map<String, Object?>>[];
    claimResponse = (data) async => <String, Object?>{'username': data['username']};
    UsernameService.instance = UsernameService(
      request: (data) {
        claims.add(data);
        return claimResponse(data);
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      toastChannel,
      (_) async => true,
    );
    app_state.prismUser = profileUser(
      id: 'me',
      username: 'creator_01',
      bio: 'Hello',
      profilePhoto: '',
      links: const <String, String>{'custom link': 'https://example.com'},
    )..name = 'Me Myself';
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
    await getIt.reset();
    UsernameService.instance = UsernameService();
    app_state.prismUser = profileUser(id: '', loggedIn: false);
  });

  Future<void> pumpPanel(WidgetTester tester, {TextDirection textDirection = TextDirection.ltr}) async {
    // A tall surface keeps every field on screen.
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => Directionality(textDirection: textDirection, child: child!),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EditProfilePanel())),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  bool saveEnabled(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed != null;

  testWidgets('shows the current profile in fields, with Save disabled until something changes', (tester) async {
    await pumpPanel(tester);

    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Me Myself'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'creator_01'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Hello'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'https://example.com'), findsOneWidget);
    expect(find.text('Use 3 or more letters, numbers or underscores (_).'), findsOneWidget);
    expect(find.text('Edit cover'), findsOneWidget);
    expect(find.byTooltip('Remove cover photo'), findsNothing);
    expect(saveEnabled(tester), isFalse);
    // Save is the header's trailing action, on the title row, not a bar under the form.
    expect(
      tester.getCenter(find.widgetWithText(FilledButton, 'Save')).dy,
      closeTo(tester.getCenter(find.text('Edit profile')).dy, 2),
    );
  });

  testWidgets('change cover photo has a hit target of at least 44 pixels', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpPanel(tester);

      expect(tester.getRect(find.bySemanticsLabel('Change cover photo')).height, greaterThanOrEqualTo(44));
    } finally {
      semantics.dispose();
    }
  });

  group('photo picker', () {
    late ImagePickerPlatform previousPicker;
    late PendingImagePicker picker;

    setUp(() {
      previousPicker = ImagePickerPlatform.instance;
      picker = PendingImagePicker();
      ImagePickerPlatform.instance = picker;
    });

    tearDown(() => ImagePickerPlatform.instance = previousPicker);

    testWidgets('a second tap while the gallery is open does not open it again', (tester) async {
      await pumpPanel(tester);

      await tester.tap(find.byKey(EditProfileHeader.changeCoverKey));
      await tester.pump();
      await tester.tap(find.byKey(EditProfileHeader.changeCoverKey));
      await tester.pump();

      expect(picker.calls, 1);
      picker.finish(const <String>[]);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(EditProfileHeader.changeCoverKey));
      await tester.pump();
      expect(picker.calls, 2);
      picker.finish(const <String>[]);
    });

    testWidgets('a gallery another screen holds open is not an error', (tester) async {
      await pumpPanel(tester);
      unawaited(picker.getImageFromSource(source: ImageSource.gallery));

      await tester.tap(find.byKey(EditProfileHeader.changeCoverKey));
      await tester.pumpAndSettle();

      expect(picker.calls, 2);
      expect(saveEnabled(tester), isFalse);
    });
  });

  testWidgets('editing the name enables Save', (tester) async {
    await pumpPanel(tester);

    await tester.enterText(find.widgetWithText(TextField, 'Me Myself'), 'Me Again');
    await tester.pump();

    expect(saveEnabled(tester), isTrue);
  });

  testWidgets('dirty name still asks before leaving when username is invalid', (tester) async {
    await pumpPanel(tester);

    await tester.enterText(find.widgetWithText(TextField, 'Me Myself'), 'Me Again');
    await tester.enterText(find.widgetWithText(TextField, 'creator_01'), 'ab');
    await tester.pumpAndSettle();

    expect(saveEnabled(tester), isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Discard changes?'), findsOneWidget);
    expect(find.text('Edit profile'), findsOneWidget);

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Edit profile'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  group('username', () {
    Finder usernameField() => find.widgetWithText(TextField, 'creator_01');

    testWidgets('two characters show an inline error and cannot be saved', (tester) async {
      await pumpPanel(tester);

      await tester.enterText(usernameField(), 'ab');
      await tester.pump();

      expect(find.text('Use at least 3 characters.'), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
    });

    testWidgets('three characters are accepted and saved once they are free', (tester) async {
      firestore.onQuery = (_) => const <FakeDocRow>[];
      await pumpPanel(tester);

      await tester.enterText(usernameField(), 'abc');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      expect(find.text('Use at least 3 characters.'), findsNothing);
      expect(find.text('That username is taken.'), findsNothing);
      expect(saveEnabled(tester), isTrue);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(firestore.writes, isEmpty, reason: 'Canonical usernames are written only by the server.');
      expect(app_state.prismUser.username, 'abc');
      expect(claims, <Map<String, Object?>>[
        <String, Object?>{'username': 'abc'},
      ]);
    });

    testWidgets('a rejected server claim leaves the name unchanged and the editor open', (tester) async {
      claimResponse = (_) async => throw StateError('already-exists');
      await pumpPanel(tester);
      await tester.enterText(usernameField(), 'racing_name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(app_state.prismUser.username, 'creator_01');
      expect(firestore.writes, isEmpty);
      expect(find.text('Edit profile'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the form is locked while a save runs, and works again after a failure', (tester) async {
      final Completer<Object?> pending = Completer<Object?>();
      claimResponse = (_) => pending.future;
      await pumpPanel(tester);
      await tester.enterText(usernameField(), 'claimed_name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      final Finder bio = find.widgetWithText(TextField, 'Hello');
      final EditableText field = tester.widget(find.descendant(of: bio, matching: find.byType(EditableText)));
      expect(tester.testTextInput.hasAnyClients, isFalse, reason: 'Saving takes the focus from the username field.');
      await tester.tap(bio, warnIfMissed: false);
      await tester.pump();
      expect(field.focusNode.hasFocus, isFalse);
      pending.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      await tester.tap(bio);
      await tester.pump();
      expect(field.focusNode.hasFocus, isTrue);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a save that fails after an account switch is not tracked', (tester) async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      AnalyticsRuntime.reset();
      AnalyticsRuntime.instance = analytics;
      addTearDown(AnalyticsRuntime.reset);
      final Completer<Object?> pending = Completer<Object?>();
      claimResponse = (_) => pending.future;
      await pumpPanel(tester);
      await tester.enterText(usernameField(), 'claimed_name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      app_state.prismUser = profileUser(id: 'other', username: 'other_name');
      pending.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(analytics.events.whereType<ProfileSavedEvent>(), isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a save that fails after the panel closed is still tracked', (tester) async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      AnalyticsRuntime.reset();
      AnalyticsRuntime.instance = analytics;
      addTearDown(AnalyticsRuntime.reset);
      final Completer<Object?> pending = Completer<Object?>();
      claimResponse = (_) => pending.future;
      await pumpPanel(tester);
      await tester.enterText(usernameField(), 'claimed_name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Edit profile'), findsNothing);
      pending.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      final ProfileSavedEvent event = analytics.events.whereType<ProfileSavedEvent>().single;
      expect(event.result, BinaryResultValue.failure);
      expect(event.fieldsChanged, 'username');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a save that lands after the panel closed is still tracked', (tester) async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      AnalyticsRuntime.reset();
      AnalyticsRuntime.instance = analytics;
      addTearDown(AnalyticsRuntime.reset);
      final _HeldUpdateFirestore held = _HeldUpdateFirestore()..onQuery = (_) => const <FakeDocRow>[];
      getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(held);
      await pumpPanel(tester);
      await tester.enterText(usernameField(), 'claimed_name');
      await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'New bio');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump();
      expect(held.started.isCompleted, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Edit profile'), findsNothing);
      held.gate.complete();
      await tester.pumpAndSettle();
      final ProfileSavedEvent event = analytics.events.whereType<ProfileSavedEvent>().single;
      expect(event.result, BinaryResultValue.success);
      expect(event.fieldsChanged, 'bio,username');
      expect(app_state.prismUser.bio, 'New bio');
      expect(app_state.prismUser.username, 'claimed_name');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a save that lands late keeps a newer edit from a reopened panel', (tester) async {
      final _HeldUpdateFirestore held = _HeldUpdateFirestore()..onQuery = (_) => const <FakeDocRow>[];
      getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(held);
      await pumpPanel(tester);
      await tester.enterText(usernameField(), 'claimed_name');
      await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'First bio');
      await tester.enterText(find.widgetWithText(TextField, 'Me Myself'), 'First Name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump();
      expect(held.started.isCompleted, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'First bio'), 'Newer bio');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      held.gate.complete();
      await tester.pumpAndSettle();
      expect(held.writes.map((write) => write.data?['bio']), <String>['First bio', 'Newer bio']);
      expect(app_state.prismUser.bio, 'Newer bio');
      expect(app_state.prismUser.name, 'First Name');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a slow save keeps a newer bio, also after a session refresh', (tester) async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      AnalyticsRuntime.reset();
      AnalyticsRuntime.instance = analytics;
      addTearDown(AnalyticsRuntime.reset);
      final _HeldUpdateFirestore held = _HeldUpdateFirestore()..onQuery = (_) => const <FakeDocRow>[];
      getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(held);
      await pumpPanel(tester);
      await tester.enterText(usernameField(), 'claimed_name');
      await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'New bio');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump();
      expect(held.started.isCompleted, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Edit profile'), findsNothing);
      // A session refresh replaces the user object, and a newer save changes the bio.
      app_state.prismUser = profileUser(id: 'me', username: 'claimed_name', bio: 'Newer bio')..name = 'Me Myself';
      held.gate.complete();
      await tester.pumpAndSettle();
      final ProfileSavedEvent event = analytics.events.whereType<ProfileSavedEvent>().single;
      expect(event.result, BinaryResultValue.success);
      expect(event.fieldsChanged, 'bio,username');
      expect(app_state.prismUser.bio, 'Newer bio');
      expect(app_state.prismUser.username, 'claimed_name');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a save that ends while the editor animates out does not close the screen below', (tester) async {
      final Completer<Object?> pending = Completer<Object?>();
      claimResponse = (_) => pending.future;
      await pumpPanel(tester);
      await tester.enterText(usernameField(), 'claimed_name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Edit profile'), findsOneWidget, reason: 'The exit animation still runs.');
      pending.complete(<String, Object?>{'username': 'claimed_name'});
      await tester.pumpAndSettle();
      expect(app_state.prismUser.username, 'claimed_name');
      expect(find.text('open'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a claim completed after account switch cannot mutate the new session', (tester) async {
      final Completer<Object?> pending = Completer<Object?>();
      claimResponse = (_) => pending.future;
      await pumpPanel(tester);
      await tester.enterText(usernameField(), 'claimed_name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      final previousUser = app_state.prismUser;
      app_state.prismUser = profileUser(id: 'other', username: 'other_name');
      pending.complete(<String, Object?>{'username': 'claimed_name'});
      await tester.pumpAndSettle();
      expect(app_state.prismUser.username, 'other_name');
      expect(previousUser.username, 'creator_01');
      expect(firestore.writes, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('an account switch during persistence stops the rest of the profile save', (tester) async {
      final original = app_state.prismUser;
      final session = _DelayedSession(original);
      getIt.registerSingleton<SessionRepository>(session);
      await pumpPanel(tester);
      await tester.enterText(usernameField(), 'claimed_name');
      await tester.enterText(find.widgetWithText(TextField, 'Me Myself'), 'Changed Name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(session.started.isCompleted, isTrue);
      session.currentUser = profileUser(id: 'other', username: 'other_name');
      session.gate.complete();
      await tester.pumpAndSettle();
      expect(firestore.writes, isEmpty);
      expect(original.name, 'Me Myself');
      expect(app_state.prismUser.username, 'other_name');
      expect(session.replacements, hasLength(1));
      expect(find.text('Edit profile'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a name another user holds shows an inline error', (tester) async {
      firestore.docs[FirebaseCollections.usernames] = <String, Map<String, dynamic>>{
        'taken_name': <String, dynamic>{'uid': 'someone-else'},
      };
      await pumpPanel(tester);

      await tester.enterText(usernameField(), 'taken_name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      expect(find.text('That username is taken.'), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
    });

    testWidgets('spaces and symbols show an inline error', (tester) async {
      await pumpPanel(tester);

      await tester.enterText(usernameField(), 'bad name!');
      await tester.pump();

      expect(find.text('Use letters, numbers and underscores only.'), findsOneWidget);
    });

    testWidgets('an all-caps name shows an inline error and no availability check runs', (tester) async {
      final _LookupRecordingFirestore recording = await _useRecordingFirestore();
      await pumpPanel(tester);

      await tester.enterText(usernameField(), 'SHOUTY');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      expect(find.text('Use at least one lowercase letter.'), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
      expect(recording.lookups, isEmpty);
    });

    testWidgets('a name with a lowercase letter is checked and shows no all-caps error', (tester) async {
      final _LookupRecordingFirestore recording = await _useRecordingFirestore();
      await pumpPanel(tester);

      await tester.enterText(usernameField(), 'Shouty');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      expect(find.text('Use at least one lowercase letter.'), findsNothing);
      expect(recording.lookups, <String>['shouty']);
      expect(saveEnabled(tester), isTrue);
    });
  });

  group('closing the editor during a save', () {
    late FakeAppAnalytics analytics;
    late PendingImagePicker picker;
    late Completer<void> gate;
    late List<String> started;
    late String heldStage;
    Object? uploadError;

    setUp(() async {
      analytics = FakeAppAnalytics();
      AnalyticsRuntime.reset();
      AnalyticsRuntime.instance = analytics;
      addTearDown(AnalyticsRuntime.reset);
      firestore.onQuery = (_) => const <FakeDocRow>[];
      started = <String>[];
      heldStage = 'upload';
      uploadError = null;

      final PrismUsersV2 user = app_state.prismUser;
      final CoinsTestBackend backend = CoinsTestBackend();
      await backend.install();
      app_state.prismUser = user;
      backend.onCall = (name, _) async {
        if (name != 'githubPutFile') return <String, dynamic>{};
        started.add('upload');
        if (heldStage == 'upload') await gate.future;
        if (uploadError case final Object error) throw error;
        return <String, dynamic>{
          'content': <String, dynamic>{'path': 'p', 'sha': 's', 'download_url': 'https://example.test/p.webp'},
        };
      };
      claimResponse = (data) async {
        started.add('claim');
        if (heldStage == 'claim') await gate.future;
        return <String, Object?>{'username': data['username']};
      };
      final FlutterImageCompressPlatform previousCompress = FlutterImageCompressPlatform.instance;
      FlutterImageCompressPlatform.instance = _HeldCompress(() async {
        started.add('compression');
        if (heldStage == 'compression') await gate.future;
      });
      addTearDown(() => FlutterImageCompressPlatform.instance = previousCompress);
      final ImagePickerPlatform previousPicker = ImagePickerPlatform.instance;
      ImagePickerPlatform.instance = picker = PendingImagePicker();
      addTearDown(() => ImagePickerPlatform.instance = previousPicker);
    });

    /// Edits every field, taps Save, waits until the save reaches [heldStage], then closes the editor.
    Future<void> saveAndClose(WidgetTester tester) async {
      // Made here and not in setUp, so it completes in the test's own zone.
      gate = Completer<void>();
      await pumpPanel(tester);
      for (final Finder target in <Finder>[
        find.byKey(EditProfileHeader.changeCoverKey),
        find.bySemanticsLabel('Change photo'),
      ]) {
        await tester.tapAt(tester.getTopLeft(target) + Offset(tester.getSize(target).width / 2, 10));
        await tester.pump();
        picker.finish(<String>['assets/images/prism.png']);
        await tester.pump();
      }
      await tester.enterText(find.widgetWithText(TextField, 'Me Myself'), 'New Name');
      await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'New bio');
      await tester.enterText(find.widgetWithText(TextField, 'https://example.com'), 'https://example.com/new');
      await tester.enterText(find.widgetWithText(TextField, 'creator_01'), 'claimed_name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump();
      expect(started.last, heldStage);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Edit profile'), findsNothing);
    }

    Future<void> finishSave(WidgetTester tester) async {
      gate.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    }

    for (final String stage in <String>['claim', 'compression', 'upload']) {
      testWidgets('in the $stage still saves every edit and tracks it once', (tester) async {
        heldStage = stage;
        await saveAndClose(tester);
        expect(firestore.writes, isEmpty);
        // A session refresh of the same account replaces the user object and does not stop the save.
        app_state.prismUser = profileUser(
          id: 'me',
          username: app_state.prismUser.username,
          bio: 'Hello',
          profilePhoto: '',
          links: const <String, String>{'custom link': 'https://example.com'},
        )..name = 'Me Myself';
        await finishSave(tester);

        expect(firestore.writes.single.data, <String, Object?>{
          'profilePhoto': 'https://example.test/p.webp',
          'coverPhoto': 'https://example.test/p.webp',
          'bio': 'New bio',
          'name': 'New Name',
          'links': <String, String>{'custom link': 'https://example.com/new'},
        });
        final PrismUsersV2 user = app_state.prismUser;
        expect(user.username, 'claimed_name');
        expect(user.profilePhoto, 'https://example.test/p.webp');
        expect(user.coverPhoto, 'https://example.test/p.webp');
        expect(user.bio, 'New bio');
        expect(user.name, 'New Name');
        expect(user.links, <String, String>{'custom link': 'https://example.com/new'});
        final ProfileSavedEvent event = analytics.events.whereType<ProfileSavedEvent>().single;
        expect(event.result, BinaryResultValue.success);
        expect(event.fieldsChanged, 'bio,cover,links,name,photo,username');
        expect(analytics.events.whereType<UsernameClaimResultEvent>().single.result, BinaryResultValue.success);
      });

      for (final bool signOut in <bool>[true, false]) {
        testWidgets(
          'in the $stage writes and tracks nothing more after ${signOut ? 'sign-out' : 'an account switch'}',
          (tester) async {
            heldStage = stage;
            await saveAndClose(tester);
            final int claimEvents = analytics.events.whereType<UsernameClaimResultEvent>().length;
            // A signed-out user can keep the old id for a moment, so the id alone is not enough.
            final PrismUsersV2 next = signOut
                ? profileUser(id: 'me', loggedIn: false, username: 'guest', bio: 'Guest bio')
                : profileUser(id: 'other', username: 'other_name', bio: 'Other bio');
            final Map<String, dynamic> before = next.toJson();
            app_state.prismUser = next;
            await finishSave(tester);

            expect(firestore.writes, isEmpty);
            expect(app_state.prismUser, same(next));
            expect(next.toJson(), before);
            expect(analytics.events.whereType<ProfileSavedEvent>(), isEmpty);
            expect(analytics.events.whereType<UsernameClaimResultEvent>(), hasLength(claimEvents));
            if (stage != 'upload') expect(started, isNot(contains('upload')));
          },
        );
      }
    }

    testWidgets('tracks a failed upload and does not throw', (tester) async {
      await saveAndClose(tester);
      uploadError = StateError('offline');
      await finishSave(tester);

      expect(firestore.writes, isEmpty);
      expect(app_state.prismUser.bio, 'Hello');
      expect(app_state.prismUser.profilePhoto, '');
      final ProfileSavedEvent event = analytics.events.whereType<ProfileSavedEvent>().single;
      expect(event.result, BinaryResultValue.failure);
      expect(event.fieldsChanged, 'bio,cover,links,name,photo,username');
      expect(event.errorCode, isNotEmpty);
    });

    testWidgets('keeps newer edits from a reopened editor and saves the rest', (tester) async {
      await saveAndClose(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'Newest bio');
      await tester.enterText(find.widgetWithText(TextField, 'https://example.com'), 'https://example.com/newest');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await finishSave(tester);

      expect(firestore.writes.first.data, <String, Object?>{
        'bio': 'Newest bio',
        'links': <String, String>{'custom link': 'https://example.com/newest'},
      });
      expect(firestore.writes.last.data, <String, Object?>{
        'profilePhoto': 'https://example.test/p.webp',
        'coverPhoto': 'https://example.test/p.webp',
        'name': 'New Name',
      });
      expect(app_state.prismUser.bio, 'Newest bio');
      expect(app_state.prismUser.name, 'New Name');
      expect(app_state.prismUser.links['custom link'], 'https://example.com/newest');
      expect(analytics.events.whereType<ProfileSavedEvent>().map((event) => event.fieldsChanged), <String>[
        'bio,links',
        'cover,name,photo,username',
      ]);
    });

    testWidgets('an editor opened before the save landed does not send its old links back', (tester) async {
      await saveAndClose(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await finishSave(tester);
      await tester.tap(find.bySemanticsLabel('Link type, Custom link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('GitHub'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'https://github.com/prism');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));

      expect(firestore.writes.last.data!['links'], <String, String>{
        'custom link': 'https://example.com/new',
        'github': 'https://github.com/prism',
      });
    });

    testWidgets('skips uploading a photo superseded by a newer removal during username claim', (tester) async {
      heldStage = 'claim';
      app_state.prismUser.profilePhoto = 'https://raw.githubusercontent.com/Hash-Studios/walls/main/me_1_me.jpg';
      await saveAndClose(tester);
      // Reopen and remove the profile photo while the first save is still in the username claim.
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      // Finish the first save: it must not upload the superseded profile photo, only the cover.
      await finishSave(tester);

      expect(started.where((stage) => stage == 'upload'), hasLength(1));
      expect(firestore.writes.last.data!.containsKey('profilePhoto'), isFalse);
      expect(firestore.writes.last.data!['coverPhoto'], 'https://example.test/p.webp');
      expect(firestore.writes.last.data!['bio'], 'New bio');
    });

    testWidgets('removing an invalid link after a background save updated another link leaves Save off', (
      tester,
    ) async {
      await saveAndClose(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await finishSave(tester);
      await tester.tap(find.bySemanticsLabel('Link type, Custom link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Telegram'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'https://example.com/bad');
      await tester.pump();
      await tester.tap(find.byTooltip('Remove link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();

      expect(saveEnabled(tester), isFalse);
    });

    testWidgets('retrying after a username claim succeeded and upload failed does not claim again', (tester) async {
      gate = Completer<void>();
      heldStage = 'none';
      uploadError = StateError('offline');
      await pumpPanel(tester);
      final Finder photoTarget = find.bySemanticsLabel('Change photo');
      await tester.tapAt(tester.getTopLeft(photoTarget) + Offset(tester.getSize(photoTarget).width / 2, 10));
      await tester.pump();
      picker.finish(<String>['assets/images/prism.png']);
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'creator_01'), 'claimed_once');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(app_state.prismUser.username, 'claimed_once');
      expect(claims, hasLength(1));
      expect(find.text('Edit profile'), findsOneWidget);
      expect(saveEnabled(tester), isTrue);

      uploadError = null;
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));

      expect(claims, hasLength(1), reason: 'Already claimed username should not be claimed a second time on retry.');
      expect(firestore.writes.single.data, <String, Object?>{'profilePhoto': 'https://example.test/p.webp'});
    });

    testWidgets('a covered save clears the picked photo and touched links when the editor returns', (tester) async {
      heldStage = 'claim';
      gate = Completer<void>();
      await pumpPanel(tester);
      final Finder photoTarget = find.bySemanticsLabel('Change photo');
      await tester.tapAt(tester.getTopLeft(photoTarget) + Offset(tester.getSize(photoTarget).width / 2, 10));
      await tester.pump();
      picker.finish(<String>['assets/images/prism.png']);
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'https://example.com'), 'https://example.com/new');
      await tester.enterText(find.widgetWithText(TextField, 'creator_01'), 'claimed_name');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();

      final NavigatorState navigator = tester.state(find.byType(Navigator).first);
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('cover')))));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      gate.complete();
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();

      // The uploaded custom photo is now saved, so Remove photo must be available again.
      expect(find.text('Remove photo'), findsOneWidget);

      // A later edit to another link must not resend the already-saved custom link and clobber external updates.
      app_state.prismUser.links = <String, String>{'custom link': 'https://example.com/external'};
      await tester.tap(find.bySemanticsLabel('Link type, Custom link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('GitHub'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'https://github.com/prism');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(firestore.writes.last.data!['links'], <String, String>{
        'custom link': 'https://example.com/external',
        'github': 'https://github.com/prism',
      });
      await tester.pump(const Duration(seconds: 5));
    });
  });

  testWidgets('the app and the server agree when a newer text save fails during a slow save', (tester) async {
    final Completer<void> slowWriteStarted = Completer<void>();
    final Completer<void> slowWriteGate = Completer<void>();
    int writeCount = 0;
    final _ScriptedUpdateFirestore scripted = _ScriptedUpdateFirestore((
      collection,
      id,
      data,
      sourceTag,
      superCall,
    ) async {
      final int call = ++writeCount;
      if (call == 1) {
        slowWriteStarted.complete();
        await slowWriteGate.future;
        await superCall();
      } else {
        throw StateError('newer save failed');
      }
    })..onQuery = (_) => const <FakeDocRow>[];
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(scripted);

    await pumpPanel(tester);
    await tester.enterText(find.widgetWithText(TextField, 'creator_01'), 'claimed_name');
    await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'First bio');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump();
    expect(slowWriteStarted.isCompleted, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'First bio'), 'Newer bio');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    slowWriteGate.complete();
    await tester.pumpAndSettle();
    expect(scripted.docs[FirebaseCollections.usersV2]!['me']!['bio'], 'First bio');
    expect(app_state.prismUser.bio, 'First bio');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a slow save in flight merges its link update with a newer save to another link kind', (tester) async {
    final Completer<void> slowWriteStarted = Completer<void>();
    final Completer<void> slowWriteGate = Completer<void>();
    int writeCount = 0;
    final _ScriptedUpdateFirestore scripted = _ScriptedUpdateFirestore((
      collection,
      id,
      data,
      sourceTag,
      superCall,
    ) async {
      final int call = ++writeCount;
      if (call == 1) {
        slowWriteStarted.complete();
        await slowWriteGate.future;
      }
      await superCall();
    })..onQuery = (_) => const <FakeDocRow>[];
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(scripted);

    await pumpPanel(tester);
    await tester.enterText(find.widgetWithText(TextField, 'creator_01'), 'claimed_name');
    await tester.enterText(find.widgetWithText(TextField, 'https://example.com'), 'https://example.com/new');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump();
    expect(slowWriteStarted.isCompleted, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Link type, Custom link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GitHub'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'https://github.com/prism');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    slowWriteGate.complete();
    await tester.pumpAndSettle();
    expect(app_state.prismUser.links, <String, String>{
      'custom link': 'https://example.com/new',
      'github': 'https://github.com/prism',
    });
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a failed older text save does not roll back a newer save with the same value', (tester) async {
    final Completer<void> firstGate = Completer<void>();
    int writeCount = 0;
    final _ScriptedUpdateFirestore scripted = _ScriptedUpdateFirestore((
      collection,
      id,
      data,
      sourceTag,
      superCall,
    ) async {
      final int call = ++writeCount;
      if (call == 1) {
        await firstGate.future;
        throw StateError('first write timed out');
      }
      await superCall();
    });
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(scripted);

    await pumpPanel(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'Same bio');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Same bio'), 'Middle bio');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Middle bio'), 'Same bio');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    firstGate.complete();
    await tester.pumpAndSettle();
    expect(app_state.prismUser.bio, 'Same bio');
    await tester.pump(const Duration(seconds: 5));
  });

  Future<void> editAndSave(WidgetTester tester, String from, String to) async {
    await tester.enterText(find.widgetWithText(TextField, from), to);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
  }

  testWidgets('two overlapping text saves that both fail restore the bio the server holds', (tester) async {
    final List<Completer<void>> gates = <Completer<void>>[];
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(
      _ScriptedUpdateFirestore((collection, id, data, sourceTag, superCall) {
        gates.add(Completer<void>());
        return gates.last.future;
      }),
    );
    await pumpPanel(tester);
    await editAndSave(tester, 'Hello', 'First bio');
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await editAndSave(tester, 'First bio', 'Second bio');
    await tester.pumpAndSettle();
    gates.first.completeError(StateError('offline'));
    await tester.pump();
    expect(app_state.prismUser.bio, 'Second bio');
    gates.last.completeError(StateError('offline'));
    await tester.pump();
    expect(app_state.prismUser.bio, 'Hello');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a failed text save is put back when a newer save of the field has not written yet', (tester) async {
    final Completer<void> write = Completer<void>();
    final Completer<Object?> claim = Completer<Object?>();
    claimResponse = (_) => claim.future;
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(
      _ScriptedUpdateFirestore((collection, id, data, sourceTag, superCall) => write.future),
    );
    await pumpPanel(tester);
    await editAndSave(tester, 'Hello', 'First bio');
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'First bio'), 'Second bio');
    await editAndSave(tester, 'creator_01', 'claimed_name');
    write.completeError(StateError('offline'));
    await tester.pump();
    expect(app_state.prismUser.bio, 'Hello');
    claim.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(app_state.prismUser.bio, 'Hello');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a failed newer username claim keeps the name an older claim got', (tester) async {
    final Completer<Object?> first = Completer<Object?>();
    claimResponse = (data) async =>
        data['username'] == 'first_name' ? await first.future : throw StateError('already-exists');
    await pumpPanel(tester);
    await editAndSave(tester, 'creator_01', 'first_name');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await editAndSave(tester, 'creator_01', 'second_name');
    await tester.pumpAndSettle();
    first.complete(<String, Object?>{'username': 'first_name'});
    await tester.pumpAndSettle();
    expect(app_state.prismUser.username, 'first_name');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a failed newer bio gives the field back to the save that still runs', (tester) async {
    final Completer<Object?> claim = Completer<Object?>();
    claimResponse = (_) => claim.future;
    bool fail = true;
    final _ScriptedUpdateFirestore scripted = _ScriptedUpdateFirestore((
      collection,
      id,
      data,
      sourceTag,
      superCall,
    ) async {
      if (fail) throw StateError('offline');
      await superCall();
    });
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(scripted);
    await pumpPanel(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'First bio');
    await editAndSave(tester, 'creator_01', 'claimed_name');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await editAndSave(tester, 'Hello', 'Newer bio');
    await tester.pumpAndSettle();
    expect(app_state.prismUser.bio, 'Hello');
    fail = false;
    claim.complete(<String, Object?>{'username': 'claimed_name'});
    await tester.pumpAndSettle();
    expect(scripted.writes.single.data, <String, Object?>{'bio': 'First bio'});
    expect(app_state.prismUser.bio, 'First bio');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('typing the old link back replaces a link that changed meanwhile', (tester) async {
    await pumpPanel(tester);
    app_state.prismUser.links = <String, String>{'custom link': 'https://example.com/other'};
    await tester.enterText(find.byType(TextField).last, 'https://example.com/x');
    await tester.enterText(find.byType(TextField).last, 'https://example.com');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(firestore.writes.single.data!['links'], <String, String>{'custom link': 'https://example.com'});
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a save that ends under another screen leaves both open and nothing to discard', (tester) async {
    final Completer<Object?> claim = Completer<Object?>();
    claimResponse = (_) => claim.future;
    await pumpPanel(tester);
    await editAndSave(tester, 'creator_01', 'claimed_name');
    final NavigatorState navigator = tester.state(find.byType(Navigator).first);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('cover')))));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    claim.complete(<String, Object?>{'username': 'claimed_name'});
    await tester.pumpAndSettle();
    expect(find.text('cover'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(saveEnabled(tester), isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('open'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('three overlapping saves: middle and newest fail while oldest succeeds keeps oldest bio', (tester) async {
    final List<Completer<void>> gates = <Completer<void>>[];
    final _ScriptedUpdateFirestore scripted = _ScriptedUpdateFirestore((
      collection,
      id,
      data,
      sourceTag,
      superCall,
    ) async {
      final Completer<void> gate = Completer<void>();
      gates.add(gate);
      await gate.future;
      await superCall();
    });
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(scripted);
    await pumpPanel(tester);
    await editAndSave(tester, 'Hello', 'First bio');
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await editAndSave(tester, 'First bio', 'Second bio');
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await editAndSave(tester, 'Second bio', 'Third bio');
    await tester.pumpAndSettle();

    gates[1].completeError(StateError('offline'));
    await tester.pump();
    gates[2].completeError(StateError('offline'));
    await tester.pump();
    gates[0].complete();
    await tester.pumpAndSettle();
    expect(scripted.docs[FirebaseCollections.usersV2]!['me']!['bio'], 'First bio');
    expect(app_state.prismUser.bio, 'First bio');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('three overlapping saves: newest fails, oldest succeeds, then middle fails keeps oldest bio', (
    tester,
  ) async {
    final List<Completer<void>> gates = <Completer<void>>[];
    final _ScriptedUpdateFirestore scripted = _ScriptedUpdateFirestore((
      collection,
      id,
      data,
      sourceTag,
      superCall,
    ) async {
      final Completer<void> gate = Completer<void>();
      gates.add(gate);
      await gate.future;
      await superCall();
    });
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(scripted);
    await pumpPanel(tester);
    await editAndSave(tester, 'Hello', 'First bio');
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await editAndSave(tester, 'First bio', 'Second bio');
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await editAndSave(tester, 'Second bio', 'Third bio');
    await tester.pumpAndSettle();

    gates[2].completeError(StateError('offline'));
    await tester.pump();
    gates[0].complete();
    await tester.pump();
    gates[1].completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(scripted.docs[FirebaseCollections.usersV2]!['me']!['bio'], 'First bio');
    expect(app_state.prismUser.bio, 'First bio');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('three overlapping saves: oldest and newest fail while middle succeeds keeps middle bio', (tester) async {
    final List<Completer<void>> gates = <Completer<void>>[];
    final _ScriptedUpdateFirestore scripted = _ScriptedUpdateFirestore((
      collection,
      id,
      data,
      sourceTag,
      superCall,
    ) async {
      final Completer<void> gate = Completer<void>();
      gates.add(gate);
      await gate.future;
      await superCall();
    });
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(scripted);
    await pumpPanel(tester);
    await editAndSave(tester, 'Hello', 'First bio');
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await editAndSave(tester, 'First bio', 'Second bio');
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await editAndSave(tester, 'Second bio', 'Third bio');
    await tester.pumpAndSettle();

    gates[0].completeError(StateError('offline'));
    await tester.pump();
    gates[2].completeError(StateError('offline'));
    await tester.pump();
    gates[1].complete();
    await tester.pumpAndSettle();
    expect(scripted.docs[FirebaseCollections.usersV2]!['me']!['bio'], 'Second bio');
    expect(app_state.prismUser.bio, 'Second bio');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a newer save aborted during sign-out releases its fields if the user signs back in', (tester) async {
    final Completer<Object?> firstClaim = Completer<Object?>();
    final Completer<Object?> secondClaim = Completer<Object?>();
    claimResponse = (data) => data['username'] == 'first_name' ? firstClaim.future : secondClaim.future;

    await pumpPanel(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'First bio');
    await editAndSave(tester, 'creator_01', 'first_name');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'Second bio');
    await editAndSave(tester, 'creator_01', 'second_name');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Sign out while the newer save resolves, so it aborts without writing bio.
    app_state.prismUser = profileUser(id: 'me', loggedIn: false, username: 'guest', bio: 'Guest bio');
    secondClaim.complete(<String, Object?>{'username': 'second_name'});
    await tester.pumpAndSettle();

    // Sign back into the same account; the older save continues and should still write its bio.
    app_state.prismUser = profileUser(id: 'me', username: 'creator_01', bio: 'Hello');
    firstClaim.complete(<String, Object?>{'username': 'first_name'});
    await tester.pumpAndSettle();
    expect(firestore.writes.single.data, <String, Object?>{'bio': 'First bio'});
    expect(app_state.prismUser.bio, 'First bio');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('overlapping text save and bio clear that both fail restore the server bio in either order', (
    tester,
  ) async {
    final List<Completer<void>> gates = <Completer<void>>[];
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(
      _ScriptedUpdateFirestore((collection, id, data, sourceTag, superCall) {
        gates.add(Completer<void>());
        return gates.last.future;
      }),
    );

    // Order 1: text save starts first, then clear bio starts; both fail.
    await pumpPanel(tester);
    await editAndSave(tester, 'Hello', 'First bio');
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove bio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pump();
    gates[0].completeError(StateError('offline'));
    await tester.pump();
    gates[1].completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(app_state.prismUser.bio, 'Hello');

    // Order 2: clear bio starts first, then text save starts; both fail.
    gates.clear();
    await tester.tap(find.byTooltip('Remove bio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, ''), 'Second bio');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    gates[0].completeError(StateError('offline'));
    await tester.pump();
    gates[1].completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(app_state.prismUser.bio, 'Hello');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('confirming a field removal after sign-out does not mutate, persist, or write', (tester) async {
    final PrismUsersV2 initial = app_state.prismUser;
    final _DelayedSession session = _DelayedSession(initial)..gate.complete();
    getIt.registerSingleton<SessionRepository>(session);
    await pumpPanel(tester);
    await tester.tap(find.byTooltip('Remove bio'));
    await tester.pumpAndSettle();
    final PrismUsersV2 signedOut = profileUser(id: 'me', loggedIn: false, username: 'guest', bio: 'Guest bio');
    session.currentUser = signedOut;
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(signedOut.bio, 'Guest bio');
    expect(firestore.writes, isEmpty);
    expect(session.replacements, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a failed bio clear does not clobber a newer save that also cleared the bio', (tester) async {
    final Completer<void> clearGate = Completer<void>();
    int calls = 0;
    final _ScriptedUpdateFirestore scripted = _ScriptedUpdateFirestore((
      collection,
      id,
      data,
      sourceTag,
      superCall,
    ) async {
      if (++calls == 1) {
        await clearGate.future;
        throw StateError('offline');
      }
      await superCall();
    });
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(scripted);
    await pumpPanel(tester);
    await tester.tap(find.byTooltip('Remove bio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, ''), 'Temp bio');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Temp bio'), '');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    clearGate.complete();
    await tester.pumpAndSettle();
    expect(app_state.prismUser.bio, '');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a failed bio clear after closing the editor rolls back without touching disposed controllers', (
    tester,
  ) async {
    final Completer<void> clearGate = Completer<void>();
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(
      _ScriptedUpdateFirestore((collection, id, data, sourceTag, superCall) async {
        await clearGate.future;
        throw StateError('offline');
      }),
    );
    await pumpPanel(tester);
    await tester.tap(find.byTooltip('Remove bio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    clearGate.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(app_state.prismUser.bio, 'Hello');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a superseded username-only save tracks no duplicate ProfileSavedEvent', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.reset();
    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);
    final Completer<Object?> firstClaim = Completer<Object?>();
    claimResponse = (data) {
      if (data['username'] == 'first_name') return firstClaim.future;
      return Future<Object?>.value(<String, Object?>{'username': data['username']});
    };

    await pumpPanel(tester);
    await tester.enterText(find.widgetWithText(TextField, 'creator_01'), 'first_name');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'creator_01'), 'second_name');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    firstClaim.complete(<String, Object?>{'username': 'first_name'});
    await tester.pumpAndSettle();
    expect(app_state.prismUser.username, 'second_name');
    expect(analytics.events.whereType<ProfileSavedEvent>(), hasLength(1));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('saving another link does not resurrect a link removed outside the panel', (tester) async {
    await pumpPanel(tester);
    // Simulate another device or session refresh removing custom link while the panel is open.
    app_state.prismUser.links = <String, String>{};
    await tester.tap(find.bySemanticsLabel('Link type, Custom link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GitHub'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'https://github.com/prism');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));

    expect(firestore.writes.single.data!['links'], <String, String>{'github': 'https://github.com/prism'});
  });

  testWidgets('removing a link and typing the same URL again saves it', (tester) async {
    await pumpPanel(tester);
    await tester.tap(find.byTooltip('Remove link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(app_state.prismUser.links, isEmpty);

    await tester.enterText(find.byType(TextField).last, 'https://example.com');
    await tester.pump();
    expect(saveEnabled(tester), isTrue);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));

    expect(firestore.writes.last.data!['links'], <String, String>{'custom link': 'https://example.com'});
    expect(app_state.prismUser.links, <String, String>{'custom link': 'https://example.com'});
  });

  testWidgets('tapping Save after an account switch while the panel is open writes nothing to the new account', (
    tester,
  ) async {
    await pumpPanel(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'Stale account bio');
    await tester.pump();
    final PrismUsersV2 other = profileUser(id: 'other', username: 'other_name', bio: 'Other bio');
    app_state.prismUser = other;
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(firestore.writes, isEmpty);
    expect(other.bio, 'Other bio');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a failed text save rolls back the refreshed prismUser object after a session refresh', (tester) async {
    final Completer<void> writeGate = Completer<void>();
    final _ScriptedUpdateFirestore scripted = _ScriptedUpdateFirestore((
      collection,
      id,
      data,
      sourceTag,
      superCall,
    ) async {
      await writeGate.future;
      throw StateError('offline');
    });
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(scripted);

    await pumpPanel(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Me Myself'), 'Optimistic Name');
    await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'Optimistic bio');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    // A session refresh replaces prismUser for the same account with the persisted optimistic fields.
    final PrismUsersV2 refreshed = profileUser(
      id: 'me',
      username: 'creator_01',
      bio: 'Optimistic bio',
      links: const <String, String>{'custom link': 'https://example.com'},
    )..name = 'Optimistic Name';
    app_state.prismUser = refreshed;

    writeGate.complete();
    await tester.pumpAndSettle();
    expect(refreshed.name, 'Me Myself');
    expect(refreshed.bio, 'Hello');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a failed text save does not touch the new session or track analytics after sign-out', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.reset();
    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);
    final Completer<void> writeGate = Completer<void>();
    final _ScriptedUpdateFirestore scripted = _ScriptedUpdateFirestore((
      collection,
      id,
      data,
      sourceTag,
      superCall,
    ) async {
      await writeGate.future;
      throw StateError('offline');
    });
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(scripted);

    await pumpPanel(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'Optimistic bio');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final PrismUsersV2 signedOut = profileUser(id: 'me', loggedIn: false, username: 'guest', bio: 'Optimistic bio');
    app_state.prismUser = signedOut;

    writeGate.complete();
    await tester.pumpAndSettle();
    expect(signedOut.bio, 'Optimistic bio');
    expect(analytics.events.whereType<ProfileSavedEvent>(), isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('clearing the bio by hand enables Save and saves an empty bio', (tester) async {
    app_state.prismUser.bio = 'old bio';
    await pumpPanel(tester);

    await tester.enterText(find.widgetWithText(TextField, 'old bio'), '');
    await tester.pump();
    expect(saveEnabled(tester), isTrue);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));

    expect(firestore.writes.single.data, <String, Object?>{'bio': ''});
    expect(app_state.prismUser.bio, '');
  });

  group('links', () {
    Finder linkField() => find.widgetWithText(TextField, 'https://example.com');

    Future<void> selectCoffee(WidgetTester tester) async {
      await tester.tap(find.bySemanticsLabel('Link type, Custom link'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Buy Me a Coffee'));
      await tester.tap(find.text('Buy Me a Coffee'));
      await tester.pumpAndSettle();
    }

    for (final String host in <String>['buymeacoffee.com', 'buymeacoff.ee']) {
      testWidgets('a $host link enables Save and is persisted under the stable coffee key', (tester) async {
        await pumpPanel(tester);
        await selectCoffee(tester);

        await tester.enterText(find.widgetWithText(TextField, ''), 'https://$host/prism');
        await tester.pump();

        expect(find.text('Enter a valid Buy Me a Coffee link.'), findsNothing);
        expect(saveEnabled(tester), isTrue);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 2));
        expect((firestore.writes.single.data!['links'] as Map)['buymeacoffee'], 'https://$host/prism');
      });
    }

    testWidgets('a coffee domain in an unrelated URL shows an error and blocks Save', (tester) async {
      await pumpPanel(tester);
      await selectCoffee(tester);

      await tester.enterText(find.widgetWithText(TextField, ''), 'https://example.com/buymeacoff.ee');
      await tester.pump();

      expect(find.text('Enter a valid Buy Me a Coffee link.'), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
      expect(firestore.writes, isEmpty);
    });

    testWidgets('a link with an unsafe scheme shows an inline error and blocks saving', (tester) async {
      await pumpPanel(tester);

      await tester.enterText(linkField(), 'javascript:alert(1)');
      await tester.pump();

      expect(find.text('Enter a valid link.'), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
    });

    testWidgets('an https link clears the error and is saved as typed', (tester) async {
      await pumpPanel(tester);

      await tester.enterText(linkField(), 'javascript:alert(1)');
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'javascript:alert(1)'), 'https://example.com/me');
      await tester.pump();

      expect(find.text('Enter a valid link.'), findsNothing);
      expect(saveEnabled(tester), isTrue);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect((firestore.writes.single.data!['links'] as Map)['custom link'], 'https://example.com/me');
    });

    group('an invalid link of another kind (#896)', () {
      Finder field() => find.byType(TextField).last;

      Future<void> pickKind(WidgetTester tester, String from, String to) async {
        await tester.ensureVisible(find.bySemanticsLabel('Link type, $from'));
        await tester.tap(find.bySemanticsLabel('Link type, $from'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(to).last);
        await tester.tap(find.text(to).last);
        await tester.pumpAndSettle();
      }

      Future<void> typeInvalidTelegram(WidgetTester tester) async {
        await pickKind(tester, 'Custom link', 'Telegram');
        await tester.enterText(field(), 'https://example.com/me');
        await tester.pump();
        expect(find.text('Enter a valid Telegram link.'), findsOneWidget);
        expect(saveEnabled(tester), isFalse);
      }

      testWidgets('switching kind keeps Save off and names the invalid kind', (tester) async {
        await pumpPanel(tester);
        await typeInvalidTelegram(tester);

        await pickKind(tester, 'Telegram', 'GitHub');

        expect(saveEnabled(tester), isFalse);
        expect(find.text('Fix your Telegram link to save.'), findsOneWidget);
        // Pinned under Save, outside the form that scrolls away under the keyboard.
        final double hintTop = tester.getTopLeft(find.text('Fix your Telegram link to save.')).dy;
        expect(hintTop, greaterThan(tester.getBottomLeft(find.widgetWithText(FilledButton, 'Save')).dy));
        expect(hintTop, lessThan(tester.getTopLeft(find.byType(SingleChildScrollView)).dy));
        expect(
          tester.getTopRight(find.text('Fix your Telegram link to save.')).dx,
          greaterThan(tester.getTopLeft(find.widgetWithText(FilledButton, 'Save')).dx),
        );
      });

      for (final TextDirection direction in TextDirection.values) {
        testWidgets('hidden link hint stays at the header end in $direction with the keyboard open', (tester) async {
          await pumpPanel(tester, textDirection: direction);
          await typeInvalidTelegram(tester);
          expect(find.text('Fix your Telegram link to save.'), findsNothing);
          await pickKind(tester, 'Telegram', 'GitHub');

          tester.view.physicalSize = const Size(800, 900);
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpAndSettle();
          await tester.ensureVisible(field());
          await tester.pumpAndSettle();

          final Finder hint = find.text('Fix your Telegram link to save.');
          final Rect hintRect = tester.getRect(hint);
          final Rect saveRect = tester.getRect(find.widgetWithText(FilledButton, 'Save'));
          final Finder divider = find.byType(Divider);
          expect(hintRect.top, greaterThan(saveRect.bottom));
          expect(hintRect.bottom, lessThanOrEqualTo(tester.getTopLeft(divider).dy));
          expect(tester.getBottomLeft(find.byType(SingleChildScrollView)).dy, lessThanOrEqualTo(600));
          expect(
            direction == TextDirection.ltr ? hintRect.right : hintRect.left,
            direction == TextDirection.ltr ? greaterThan(saveRect.left) : lessThan(saveRect.right),
          );
          final semantics = tester.ensureSemantics();
          try {
            expect(
              tester.getSemantics(hint),
              matchesSemantics(label: 'Fix your Telegram link to save.', isLiveRegion: true),
            );
          } finally {
            semantics.dispose();
          }

          final ScrollableState scrollable = tester.state<ScrollableState>(
            find.descendant(of: find.byType(SingleChildScrollView), matching: find.byType(Scrollable)).first,
          );
          expect(scrollable.position.pixels, greaterThan(2));
          scrollable.position.jumpTo(scrollable.position.pixels - 20);
          await tester.pumpAndSettle();
          expect(tester.getRect(hint), hintRect);
          expect(
            tester.widget<AnimatedOpacity>(find.ancestor(of: divider, matching: find.byType(AnimatedOpacity))).opacity,
            1,
          );

          await pickKind(tester, 'GitHub', 'Telegram');
          expect(hint, findsNothing);
          expect(find.text('Enter a valid Telegram link.'), findsOneWidget);
          expect(tester.getTopLeft(divider).dy, lessThan(hintRect.bottom));
          expect(
            tester.widget<AnimatedOpacity>(find.ancestor(of: divider, matching: find.byType(AnimatedOpacity))).opacity,
            1,
          );
          await pickKind(tester, 'Telegram', 'GitHub');
          expect(hint, findsOneWidget);
          expect(tester.getBottomLeft(hint).dy, lessThanOrEqualTo(tester.getTopLeft(divider).dy));
          expect(
            tester.widget<AnimatedOpacity>(find.ancestor(of: divider, matching: find.byType(AnimatedOpacity))).opacity,
            1,
          );
          scrollable.position.jumpTo(0);
          await tester.pumpAndSettle();
          expect(
            tester.widget<AnimatedOpacity>(find.ancestor(of: divider, matching: find.byType(AnimatedOpacity))).opacity,
            0,
          );
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('invalid text is shown in the link kind sheet subtitle', (tester) async {
        await pumpPanel(tester);
        await typeInvalidTelegram(tester);
        await tester.tap(find.bySemanticsLabel('Link type, Telegram'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('GitHub').last);
        await tester.tap(find.text('GitHub').last);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Link type, GitHub'));
        await tester.pumpAndSettle();

        expect(find.text('https://example.com/me'), findsOneWidget);
      });

      testWidgets('invalid-only draft asks before leaving when the profile has no links', (tester) async {
        app_state.prismUser.links = <String, String>{};
        await pumpPanel(tester);
        await pickKind(tester, 'Custom link', 'Telegram');
        await tester.enterText(find.byType(TextField).last, 'https://example.com/me');
        await tester.pump();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('Discard changes?'), findsOneWidget);
      });

      testWidgets('removing an invalid hidden kind clears its hint and Save blocker', (tester) async {
        await pumpPanel(tester);
        await typeInvalidTelegram(tester);
        await pickKind(tester, 'Telegram', 'GitHub');
        await pickKind(tester, 'GitHub', 'Telegram');
        await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'Changed bio');
        await tester.pump();
        await tester.tap(find.byTooltip('Remove link'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();

        await pickKind(tester, 'Telegram', 'GitHub');
        expect(find.text('Fix your Telegram link to save.'), findsNothing);
        await pickKind(tester, 'GitHub', 'Telegram');
        expect(tester.widget<TextField>(find.byType(TextField).last).controller!.text, isEmpty);
        expect(saveEnabled(tester), isTrue);
      });

      testWidgets('removing an invalid draft restores the clean no-links Save state', (tester) async {
        app_state.prismUser.links = <String, String>{};
        await pumpPanel(tester);
        await pickKind(tester, 'Custom link', 'Telegram');
        await tester.enterText(find.byType(TextField).last, 'https://t.me/prism');
        await tester.pump();
        await tester.enterText(find.byType(TextField).last, 'https://example.com/me');
        await tester.pump();

        await tester.tap(find.byTooltip('Remove link'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();

        expect(saveEnabled(tester), isFalse);
        expect(find.text('Enter a valid Telegram link.'), findsNothing);
      });

      testWidgets('removing an invalid draft does not treat an unchanged saved link as an edit', (tester) async {
        await pumpPanel(tester);
        await typeInvalidTelegram(tester);

        await tester.tap(find.byTooltip('Remove link'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();

        expect(saveEnabled(tester), isFalse);
      });

      testWidgets('valid edits on multiple link kinds save together with profile fields', (tester) async {
        await pumpPanel(tester);
        await tester.enterText(find.widgetWithText(TextField, 'Me Myself'), 'New Name');
        await tester.enterText(find.widgetWithText(TextField, 'Hello'), 'New bio');
        await tester.enterText(find.widgetWithText(TextField, 'creator_01'), 'creator_02');
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        await pickKind(tester, 'Custom link', 'Telegram');
        await tester.enterText(find.byType(TextField).last, 'https://t.me/prism');
        await tester.pump();
        await pickKind(tester, 'Telegram', 'GitHub');
        await tester.enterText(find.byType(TextField).last, 'https://github.com/prism');
        await tester.pump();

        expect(saveEnabled(tester), isTrue);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 2));

        final Map writes = firestore.writes.single.data!;
        expect(writes['name'], 'New Name');
        expect(writes['bio'], 'New bio');
        expect(claims.single['username'], 'creator_02');
        expect((writes['links'] as Map)['telegram'], 'https://t.me/prism');
        expect((writes['links'] as Map)['github'], 'https://github.com/prism');
      });

      testWidgets('coming back shows the typed text and its error again', (tester) async {
        await pumpPanel(tester);
        await typeInvalidTelegram(tester);
        await pickKind(tester, 'Telegram', 'GitHub');

        await pickKind(tester, 'GitHub', 'Telegram');

        expect(tester.widget<TextField>(field()).controller!.text, 'https://example.com/me');
        expect(find.text('Enter a valid Telegram link.'), findsOneWidget);
        expect(find.text('Fix your Telegram link to save.'), findsNothing);
        expect(saveEnabled(tester), isFalse);
      });

      testWidgets('fixing the field turns Save on and saves the fixed link', (tester) async {
        await pumpPanel(tester);
        await typeInvalidTelegram(tester);
        await pickKind(tester, 'Telegram', 'GitHub');
        await pickKind(tester, 'GitHub', 'Telegram');

        await tester.enterText(field(), 'https://t.me/prism');
        await tester.pump();

        expect(find.text('Enter a valid Telegram link.'), findsNothing);
        expect(saveEnabled(tester), isTrue);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 2));
        expect((firestore.writes.single.data!['links'] as Map)['telegram'], 'https://t.me/prism');
      });

      testWidgets('emptying the field turns Save on and keeps the saved link, as an empty field does today', (
        tester,
      ) async {
        app_state.prismUser.links = <String, String>{
          'custom link': 'https://example.com',
          'telegram': 'https://t.me/old',
        };
        await pumpPanel(tester);
        await pickKind(tester, 'Custom link', 'Telegram');
        await tester.enterText(field(), 'https://example.com/me');
        await tester.pump();
        await pickKind(tester, 'Telegram', 'GitHub');
        expect(saveEnabled(tester), isFalse);
        await pickKind(tester, 'GitHub', 'Telegram');

        await tester.enterText(field(), '');
        await tester.pump();

        expect(find.text('Enter a valid Telegram link.'), findsNothing);
        expect(saveEnabled(tester), isTrue);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 2));
        expect((firestore.writes.single.data!['links'] as Map)['telegram'], 'https://t.me/old');
      });

      testWidgets('with two invalid kinds, fixing one keeps Save off', (tester) async {
        await pumpPanel(tester);
        await typeInvalidTelegram(tester);
        await pickKind(tester, 'Telegram', 'GitHub');
        await tester.enterText(field(), 'https://example.com/me');
        await tester.pump();
        expect(find.text('Enter a valid GitHub link.'), findsOneWidget);

        await tester.enterText(field(), 'https://github.com/prism');
        await tester.pump();

        expect(saveEnabled(tester), isFalse);
        expect(find.text('Fix your Telegram link to save.'), findsOneWidget);
      });
    });
  });

  testWidgets('bio and link can be removed, and each asks first', (tester) async {
    await pumpPanel(tester);

    expect(find.byTooltip('Remove bio'), findsOneWidget);
    expect(find.byTooltip('Remove link'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove bio'));
    await tester.pumpAndSettle();

    expect(find.text('Remove bio?'), findsOneWidget);
    expect(find.text("This can't be undone."), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Hello'), findsOneWidget);
  });

  group('Remove photo', () {
    const String googlePhoto = 'https://lh3.googleusercontent.com/a/me=s96-c';
    const String customPhoto = 'https://raw.githubusercontent.com/Hash-Studios/walls/main/me_1_me.jpg';

    tearDown(() => signedInAccountPhoto = () => null);

    for (final String photo in <String>[defaultProfilePhotoUrl, googlePhoto]) {
      testWidgets('is not offered for ${photo == googlePhoto ? 'the Google photo' : 'no photo'}', (tester) async {
        app_state.prismUser.profilePhoto = photo;
        await pumpPanel(tester);

        expect(find.text('Remove photo'), findsNothing);
      });
    }

    for (final String? accountPhoto in <String?>[googlePhoto, null]) {
      testWidgets('asks first, then puts back ${accountPhoto == null ? 'no photo' : 'the Google photo'}', (
        tester,
      ) async {
        signedInAccountPhoto = () => accountPhoto;
        app_state.prismUser.profilePhoto = customPhoto;
        await pumpPanel(tester);

        await tester.tap(find.text('Remove photo'));
        await tester.pumpAndSettle();
        expect(find.text('Remove profile photo?'), findsOneWidget);
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();

        final String expected = accountPhoto ?? defaultProfilePhotoUrl;
        expect(app_state.prismUser.profilePhoto, expected);
        expect(firestore.docs[FirebaseCollections.usersV2]!['me']!['profilePhoto'], expected);
        expect(find.text('Remove photo'), findsNothing);
      });
    }

    testWidgets('keeps the custom photo when the write fails', (tester) async {
      await getIt.reset();
      getIt.registerSingleton<FirestoreClient>(_FailingWriteFirestore());
      signedInAccountPhoto = () => googlePhoto;
      app_state.prismUser.profilePhoto = customPhoto;
      await pumpPanel(tester);

      await tester.tap(find.text('Remove photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(app_state.prismUser.profilePhoto, customPhoto);
      expect(find.text('Remove photo'), findsOneWidget);
      // The error toast runs a timer.
      await tester.pump(const Duration(seconds: 5));
    });
  });

  testWidgets('the link type opens a sheet that marks the current type', (tester) async {
    await pumpPanel(tester);

    await tester.tap(find.bySemanticsLabel('Link type, Custom link'));
    await tester.pumpAndSettle();

    expect(find.text('Link type'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);

    await tester.tap(find.text('GitHub'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Link type, GitHub'), findsOneWidget);
  });

  testWidgets('leaving with unsaved changes asks before discarding', (tester) async {
    await pumpPanel(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Me Myself'), 'Me Again');
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsNothing);
  });

  testWidgets('leaving without changes does not ask', (tester) async {
    await pumpPanel(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Edit profile'), findsNothing);
  });
}

Future<_LookupRecordingFirestore> _useRecordingFirestore() async {
  await getIt.reset();
  final _LookupRecordingFirestore recording = _LookupRecordingFirestore();
  getIt.registerSingleton<FirestoreClient>(recording);
  return recording;
}

class _LookupRecordingFirestore extends FakeFirestoreClient {
  final List<String> lookups = <String>[];

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
  }) {
    if (collection == FirebaseCollections.usernames) lookups.add(id);
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }
}

class _FailingWriteFirestore extends FakeFirestoreClient {
  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) =>
      Future<void>.error(StateError('offline'));
}

/// Holds the profile write until [gate] opens.
class _HeldUpdateFirestore extends FakeFirestoreClient {
  final Completer<void> started = Completer<void>();
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) async {
    if (!started.isCompleted) started.complete();
    await gate.future;
    await super.updateDoc(collection, id, data, sourceTag: sourceTag);
  }
}

class _ScriptedUpdateFirestore extends FakeFirestoreClient {
  _ScriptedUpdateFirestore(this.onUpdate);

  final Future<void> Function(
    String collection,
    String id,
    Map<String, dynamic> data,
    String sourceTag,
    Future<void> Function() superCall,
  )
  onUpdate;

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) =>
      onUpdate(collection, id, data, sourceTag, () => super.updateDoc(collection, id, data, sourceTag: sourceTag));
}

class _HeldCompress extends Fake implements FlutterImageCompressPlatform {
  _HeldCompress(this.onCompress);

  final Future<void> Function() onCompress;

  @override
  Future<Uint8List?> compressWithFile(
    String path, {
    int minWidth = 1920,
    int minHeight = 1080,
    int inSampleSize = 1,
    int quality = 95,
    int rotate = 0,
    bool autoCorrectionAngle = true,
    CompressFormat format = CompressFormat.jpeg,
    bool keepExif = false,
    int numberOfRetries = 5,
  }) async {
    await onCompress();
    return Uint8List.fromList(<int>[0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]);
  }
}

class _DelayedSession extends Fake implements SessionRepository {
  _DelayedSession(this.currentUser);

  @override
  PrismUsersV2 currentUser;
  final Completer<void> started = Completer<void>();
  final Completer<void> gate = Completer<void>();
  final List<PrismUsersV2> replacements = <PrismUsersV2>[];

  @override
  Future<Result<SessionEntity>> replaceCurrentUser(PrismUsersV2 user) async {
    replacements.add(user);
    if (!started.isCompleted) started.complete();
    await gate.future;
    return Result.success(SessionEntity.guest);
  }
}
