import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/features/folders/views/widgets/folder_members_sheet.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_entity.dart';
import 'package:Prism/features/public_profile/domain/repositories/public_profile_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPublicProfileRepository extends Mock implements PublicProfileRepository {}

const PublicProfileEntity _ana = PublicProfileEntity(
  id: 'ana',
  name: 'Ana',
  email: '',
  username: 'ana',
  profilePhoto: '',
  bio: '',
  links: <String, String>{},
  coverPhoto: '',
);

const PublicProfileEntity _bea = PublicProfileEntity(
  id: 'bea',
  name: 'Bea',
  email: '',
  username: 'bea',
  profilePhoto: '',
  bio: '',
  links: <String, String>{},
  coverPhoto: '',
);

Widget _host({String uid = 'ana'}) => MaterialApp(
  home: FolderMemberProfile(
    uid: uid,
    placeholder: const Text('Loading profile'),
    builder: (_, profile) => Text(profile?.name ?? 'Unavailable profile'),
  ),
);

void main() {
  late _MockPublicProfileRepository profiles;

  setUp(() {
    profiles = _MockPublicProfileRepository();
    getIt.registerSingleton<PublicProfileRepository>(profiles);
  });

  tearDown(() => getIt.reset());

  testWidgets('parent rebuilds keep the active profile fetch without re-fetching', (tester) async {
    when(() => profiles.fetchProfile('ana')).thenAnswer((_) async => _ana);

    await tester.pumpWidget(_host());
    await tester.pump();
    expect(find.text('Ana'), findsOneWidget);

    await tester.pumpWidget(_host());
    await tester.pump();

    expect(find.text('Ana'), findsOneWidget);
    verify(() => profiles.fetchProfile('ana')).called(1);
    verifyNever(() => profiles.watchProfile(any()));
  });

  testWidgets('changing uid clears the old profile until the new profile arrives', (tester) async {
    when(() => profiles.fetchProfile('ana')).thenAnswer((_) async => _ana);
    final Completer<PublicProfileEntity?> next = Completer<PublicProfileEntity?>();
    when(() => profiles.fetchProfile('bea')).thenAnswer((_) => next.future);

    await tester.pumpWidget(_host());
    await tester.pump();
    expect(find.text('Ana'), findsOneWidget);

    await tester.pumpWidget(_host(uid: 'bea'));

    expect(find.text('Ana'), findsNothing);
    expect(find.text('Loading profile'), findsOneWidget);
    next.complete(_bea);
    await tester.pump();
    await tester.pump();
    expect(find.text('Bea'), findsOneWidget);
    expect(find.text('Loading profile'), findsNothing);
  });

  testWidgets('a missing profile leaves the placeholder and renders the fallback', (tester) async {
    when(() => profiles.fetchProfile('ana')).thenAnswer((_) async => null);

    await tester.pumpWidget(_host());
    await tester.pump();

    expect(find.text('Unavailable profile'), findsOneWidget);
    expect(find.text('Loading profile'), findsNothing);
  });

  testWidgets('a profile error leaves the placeholder and renders the fallback', (tester) async {
    when(() => profiles.fetchProfile('ana')).thenAnswer((_) => Future<PublicProfileEntity?>.error(StateError('fail')));

    await tester.pumpWidget(_host());
    await tester.pump();

    expect(find.text('Unavailable profile'), findsOneWidget);
    expect(find.text('Loading profile'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pending profile falls back after the timeout, then renders the profile if it comes', (tester) async {
    final Completer<PublicProfileEntity?> slow = Completer<PublicProfileEntity?>();
    when(() => profiles.fetchProfile('ana')).thenAnswer((_) => slow.future);
    await tester.pumpWidget(_host());

    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Loading profile'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Loading profile'), findsNothing);
    expect(find.text('Unavailable profile'), findsOneWidget);

    slow.complete(_ana);
    await tester.pump();
    await tester.pump();
    expect(find.text('Ana'), findsOneWidget);
  });
}
