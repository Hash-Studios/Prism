import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/user_search/data/search_filters.dart';
import 'package:Prism/features/user_search/views/widgets/search_filter_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import '../../support/in_memory_local_store.dart';

void main() {
  tearDown(() => HomeFit.debugOverride = null);

  test('a search link never carries the local Home Screen sort', () {
    expect(parseSearchLink(<String, String>{'q': 'sky', 'sort': 'homeFit'}), isNull);
    expect(parseSearchLink(<String, String>{'q': 'sky', 'sort': 'latest'})?.sort, SearchSort.latest);
  });

  test('the Home Screen sort asks Wallhaven for no sorting', () {
    expect(const SearchFilters(sort: SearchSort.homeFit).wallhavenSorting, isNull);
  });

  testWidgets('a sheet opened before Forget cannot apply the local sort', (tester) async {
    HomeFit.debugOverride = true;
    final settings = SettingsLocalDataSource(InMemoryLocalStore());
    GetIt.I.registerSingleton<SettingsLocalDataSource>(settings);
    addTearDown(() => GetIt.I.unregister<SettingsLocalDataSource>());
    await settings.set(HomeFit.maskKey, 'iosPhone:${'i' * 24}');
    SearchFilters? applied;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              applied = await showSearchFilterSheet(context, const SearchFilters(sort: SearchSort.homeFit));
            },
            child: const Text('filters'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('filters'));
    await tester.pumpAndSettle();
    expect(find.text('Fits my Home Screen'), findsOneWidget);
    await HomeFit.forget(settings);
    await tester.pumpAndSettle();
    expect(find.text('Fits my Home Screen'), findsNothing);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(applied?.sort, SearchSort.relevance);
  });

  testWidgets('a stale Home Screen sort is dropped when the sort is no longer offered', (tester) async {
    HomeFit.debugOverride = false;
    SearchFilters? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await showSearchFilterSheet(context, const SearchFilters(sort: SearchSort.homeFit)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(result?.sort, SearchSort.relevance);
  });
}
