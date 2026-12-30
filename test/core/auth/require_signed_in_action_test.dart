import 'dart:async';

import 'package:Prism/auth/nameless_session.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/profile_user_fixture.dart';

class _Auth extends Fake implements FirebaseAuth {}

void main() {
  final signIn = signedInActionSignIn;
  setUp(() => app_state.prismUser = app_constants.createGuestPrismUser());
  tearDown(() {
    NamelessSession.reset();
    signedInActionSignIn = signIn;
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  Future<BuildContext> mount(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      ),
    );
    return context;
  }

  testWidgets('a signed-in action does not open sign-in', (tester) async {
    final context = await mount(tester);
    app_state.prismUser = profileUser();
    signedInActionSignIn = (_) => throw StateError('Unexpected sign-in');
    expect(await requireSignedInAction(context), isTrue);
  });

  for (final bool premium in <bool>[false, true]) {
    for (final bool sheetResult in <bool>[false, true]) {
      for (final bool loggedIn in <bool>[false, true]) {
        testWidgets('guest premium=$premium sheet=$sheetResult session=$loggedIn requires both proofs', (tester) async {
          final context = await mount(tester);
          app_state.prismUser.premium = premium;
          var prompts = 0;
          signedInActionSignIn = (_) async {
            prompts++;
            app_state.prismUser = profileUser(loggedIn: loggedIn, premium: premium);
            return sheetResult;
          };
          expect(await requireSignedInAction(context), sheetResult && loggedIn);
          expect(prompts, 1);
        });
      }
    }
  }

  testWidgets('unmounting while sign-in is pending cannot authorize an action', (tester) async {
    final context = await mount(tester);
    final reply = Completer<bool>();
    signedInActionSignIn = (_) => reply.future;
    final action = requireSignedInAction(context);
    await tester.pumpWidget(const SizedBox());
    app_state.prismUser = profileUser();
    reply.complete(true);
    expect(await action, isFalse);
  });

  testWidgets('a nameless session is enough for private actions, not for what other people see', (tester) async {
    final context = await mount(tester);
    app_state.prismUser = profileUser()..nameless = true;
    var prompts = 0;
    signedInActionSignIn = (_) async {
      prompts++;
      return true;
    };
    expect(await requireSignedInAction(context), isTrue);
    expect(prompts, 0);
    expect(await requireAccountAction(context), isFalse, reason: 'Still nameless after the sheet');
    expect(prompts, 1);

    signedInActionSignIn = (_) async {
      app_state.prismUser = profileUser();
      return true;
    };
    expect(await requireAccountAction(context), isTrue);
  });

  testWidgets('two taps while the nameless session is being made open one sign-in sheet', (tester) async {
    final context = await mount(tester);
    final attempt = Completer<bool>();
    NamelessSession.authOverride = _Auth();
    NamelessSession.startForTesting = () => attempt.future;
    var prompts = 0;
    signedInActionSignIn = (_) async {
      prompts++;
      return false;
    };

    final first = requireSignedInAction(context);
    final second = requireSignedInAction(context);
    attempt.complete(false);

    expect(await Future.wait(<Future<bool>>[first, second]), <bool>[false, false]);
    expect(prompts, 1);
  });
}
