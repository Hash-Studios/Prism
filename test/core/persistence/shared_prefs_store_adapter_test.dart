import 'package:Prism/core/persistence/store_adapters/shared_prefs_store_adapter.dart';
import 'package:Prism/core/persistence/store_value_codec.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/shared_preferences');
  late SharedPrefsStoreAdapter store;
  late Map<String, Object> disk;
  late bool writesSucceed;

  setUp(() async {
    SharedPreferences.resetStatic();
    disk = <String, Object>{'flutter.saved': StoreValueCodec.encode('old')};
    writesSucceed = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getAll') return Map<String, Object>.from(disk);
      if (!writesSucceed) return false;
      if (call.method == 'clear') {
        disk.clear();
        return true;
      }
      final args = Map<String, Object?>.from(call.arguments as Map);
      if (call.method == 'setString') disk[args['key']! as String] = args['value']!;
      if (call.method == 'remove') disk.remove(args['key']);
      return true;
    });
    store = SharedPrefsStoreAdapter();
    await store.init();
  });

  tearDown(() {
    SharedPreferences.resetStatic();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('a rejected platform write throws and restores the persisted value', () async {
    await expectLater(store.set('saved', 'new'), throwsStateError);
    expect(store.get('saved'), 'old');
    final reopened = SharedPrefsStoreAdapter();
    SharedPreferences.resetStatic();
    await reopened.init();
    expect(reopened.get('saved'), 'old');
  });

  test('a rejected removal does not report success or hide saved data', () async {
    await expectLater(store.delete('saved'), throwsStateError);
    expect(store.get('saved'), 'old');
    await expectLater(store.clearPrefix('sav'), throwsStateError);
    expect(store.get('saved'), 'old');
    await expectLater(store.clearAll(), throwsStateError);
    expect(store.get('saved'), 'old');
  });

  test('a failed write does not prevent a later successful write', () async {
    await expectLater(store.set('saved', 'new'), throwsStateError);
    writesSucceed = true;
    await store.set('saved', 'confirmed');
    expect(store.get('saved'), 'confirmed');
    SharedPreferences.resetStatic();
    final reopened = SharedPrefsStoreAdapter();
    await reopened.init();
    expect(reopened.get('saved'), 'confirmed');
    await store.delete('saved');
    expect(store.get('saved'), isNull);
  });

  test('a value saved without the codec reads back as it is', () async {
    disk.addAll(<String, Object>{'flutter.legacyFlag': true, 'flutter.legacyCount': 3});
    SharedPreferences.resetStatic();
    final reopened = SharedPrefsStoreAdapter();
    await reopened.init();
    expect(reopened.get('legacyFlag'), isTrue);
    expect(reopened.get('legacyCount'), 3);
    expect(reopened.get('saved'), 'old');
  });

  test('caches decoded primitives, nulls, missing keys, and isolates mutable collections', () async {
    writesSucceed = true;
    final List<String> inputList = <String>['a', 'b'];
    final Map<String, Object?> inputMap = <String, Object?>{
      'nested': <String, Object?>{'count': 1},
    };
    await store.set('str', 'hello');
    await store.set('flag', true);
    await store.set('num', 42);
    await store.set('dbl', 3.5);
    await store.set('nil', null);
    await store.set('list', inputList);
    await store.set('map', inputMap);

    // Mutating caller inputs after set() must not affect cached values.
    inputList.add('mutated');
    (inputMap['nested']! as Map<String, Object?>)['count'] = 999;

    expect(store.get('str'), 'hello');
    expect(store.get('flag'), isTrue);
    expect(store.get('num'), 42);
    expect(store.get('dbl'), 3.5);
    expect(store.get('nil'), isNull);
    expect(store.get('missing'), isNull);
    expect(store.get('missing'), isNull);

    // Mutating returned collections must not corrupt subsequent cached get() calls.
    final List<Object?> readList = store.get('list')! as List<Object?>;
    expect(readList, <Object?>['a', 'b']);
    readList.add('caller-mutation');
    expect(store.get('list'), <Object?>['a', 'b']);

    final Map<String, Object?> readMap = store.get('map')! as Map<String, Object?>;
    expect((readMap['nested']! as Map<String, Object?>)['count'], 1);
    (readMap['nested']! as Map<String, Object?>)['count'] = 777;
    expect(((store.get('map')! as Map<String, Object?>)['nested']! as Map<String, Object?>)['count'], 1);
  });

  test('clearPrefix deletes all matching keys in parallel and keeps cache in sync', () async {
    writesSucceed = true;
    await store.set('pref.a', '1');
    await store.set('pref.b', '2');
    await store.set('pref.c', '3');
    await store.set('keep.x', 'stay');

    expect(store.get('pref.a'), '1');
    expect(store.get('keep.x'), 'stay');

    await store.clearPrefix('pref.');

    expect(store.get('pref.a'), isNull);
    expect(store.get('pref.b'), isNull);
    expect(store.get('pref.c'), isNull);
    expect(store.get('keep.x'), 'stay');

    await store.clearAll();
    expect(store.get('keep.x'), isNull);
  });

  test('reflects external SharedPreferences writes, removals, and additions without stale cache', () async {
    writesSucceed = true;
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    // Prime a cached miss and a cached value.
    expect(store.get('external_new'), isNull);
    await store.set('shared_key', 'v1');
    expect(store.get('shared_key'), 'v1');

    // Another writer updates SharedPreferences directly.
    await prefs.setString('external_new', StoreValueCodec.encode('created'));
    await prefs.setString('shared_key', StoreValueCodec.encode('v2'));
    expect(store.get('external_new'), 'created');
    expect(store.get('shared_key'), 'v2');

    // Another writer removes the key directly.
    await prefs.remove('shared_key');
    expect(store.get('shared_key'), isNull);
  });
}
