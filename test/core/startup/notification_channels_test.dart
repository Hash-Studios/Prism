import 'dart:io';

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/local_store.dart';
import 'package:Prism/core/startup/notification_channels.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MemoryLocalStore implements LocalStore {
  final Map<String, Object?> _values = <String, Object?>{};

  @override
  bool get isReady => true;

  @override
  Future<void> init() async {}

  @override
  Object? get(String key) => _values[key];

  @override
  Future<void> set(String key, Object? value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<List<String>> keys() async => _values.keys.toList(growable: false);

  @override
  Future<void> clearPrefix(String prefix) async => _values.removeWhere((String k, Object? _) => k.startsWith(prefix));

  @override
  Future<void> clearAll() async => _values.clear();
}

class _MockPlugin extends Mock implements FlutterLocalNotificationsPlugin {}

class _MockAndroidPlugin extends Mock implements AndroidFlutterLocalNotificationsPlugin {}

class _FakeChannelGroup extends Fake implements AndroidNotificationChannelGroup {}

class _FakeChannel extends Fake implements AndroidNotificationChannel {}

void main() async {
  final AppLocalizations l10n = await AppLocalizations.delegate.load(const Locale('en'));
  final List<NotificationChannelSpec> specs = notificationChannelSpecs(l10n);
  final Map<String, NotificationChannelSpec> byId = <String, NotificationChannelSpec>{
    for (final NotificationChannelSpec spec in specs) spec.id: spec,
  };

  test('every channel id in the backend has a channel', () {
    final RegExp pattern = RegExp(r'''(?:channelId:|CHANNEL_ID =)\s*["'](\w+)["']''');
    final Set<String> serverIds = <String>{
      for (final FileSystemEntity file in Directory('functions/src').listSync())
        if (file is File && file.path.endsWith('.ts'))
          for (final RegExpMatch match in pattern.allMatches(file.readAsStringSync())) match.group(1)!,
    };

    expect(serverIds, containsAll(<String>['moderation', 'followers', 'posts', 'wall_of_the_day', 'streak_reminder']));
    expect(byId.keys, containsAll(serverIds));
  });

  test('the drops channel exists and allows a heads-up banner', () {
    expect(byId['drops']?.name, 'Weekly Drops');
    expect(byId['drops']?.description, 'When a new Drop is live and before it ends.');
    expect(byId['drops']?.importance, Importance.high);
  });

  test('the moderation channel exists', () {
    expect(byId['moderation']?.name, 'Moderation');
  });

  test('channels whose pushes are sent with high priority allow a heads-up banner', () {
    for (final String id in <String>['followers', 'wall_of_the_day', 'streak_reminder', 'moderation']) {
      expect(byId[id]?.importance, Importance.high, reason: id);
    }
  });

  test('channel ids are unique and downloads stay quiet', () {
    expect(byId.length, specs.length);
    expect(byId['downloads']?.playSound, isFalse);
  });

  group('createNotificationChannels caching', () {
    setUpAll(() {
      registerFallbackValue(_FakeChannelGroup());
      registerFallbackValue(_FakeChannel());
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });

    test('skips all 12 Binder IPCs on repeat launch with unchanged version and locale, re-runs on change', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final SettingsLocalDataSource settings = SettingsLocalDataSource(_MemoryLocalStore());
      final _MockPlugin plugin = _MockPlugin();
      final _MockAndroidPlugin android = _MockAndroidPlugin();
      when(
        () => plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>(),
      ).thenReturn(android);
      when(() => android.createNotificationChannelGroup(any())).thenAnswer((_) async {});
      when(() => android.createNotificationChannel(any())).thenAnswer((_) async {});

      // Cold first launch: creates group + 11 channels (12 IPCs).
      await createNotificationChannels(plugin, l10n, settings: settings, appVersion: '3.14.0');
      verify(() => android.createNotificationChannelGroup(any())).called(1);
      verify(() => android.createNotificationChannel(any())).called(specs.length);

      // Repeat launch with same version & locale: 0 IPCs!
      await createNotificationChannels(plugin, l10n, settings: settings, appVersion: '3.14.0');
      verifyNever(() => android.createNotificationChannelGroup(any()));
      verifyNever(() => android.createNotificationChannel(any()));

      // App version upgrade: re-creates channels once.
      await createNotificationChannels(plugin, l10n, settings: settings, appVersion: '3.15.0');
      verify(() => android.createNotificationChannelGroup(any())).called(1);
      verify(() => android.createNotificationChannel(any())).called(specs.length);

      // Locale change: re-creates channels once.
      final AppLocalizations deL10n = await AppLocalizations.delegate.load(const Locale('de'));
      await createNotificationChannels(plugin, deL10n, settings: settings, appVersion: '3.15.0');
      verify(() => android.createNotificationChannelGroup(any())).called(1);
      verify(() => android.createNotificationChannel(any())).called(specs.length);
    });
  });
}
