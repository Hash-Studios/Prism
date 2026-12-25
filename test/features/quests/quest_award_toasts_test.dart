import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/features/quests/views/widgets/quest_award_toasts.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const MethodChannel channel = MethodChannel('PonnamKarthik/fluttertoast');
  final ValueNotifier<List<QuestAward>> awards = CoinsService.instance.questAwardsNotifier;

  tearDown(CoinsService.instance.consumeQuestAwards);

  testWidgets('each award shows once, on any screen, and stays for the Rewards page', (tester) async {
    final List<String> toasts = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'showToast') toasts.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    awards.value = const <QuestAward>[QuestAward(id: 'old', coins: 9, xp: 9)];
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: QuestAwardToasts(child: Text('Home')),
      ),
    );
    await tester.pump();
    expect(toasts, isEmpty, reason: 'an award from before the dashboard opened is not news');

    final AppLocalizationsEn l10n = AppLocalizationsEn();
    awards.value = <QuestAward>[
      ...awards.value,
      const QuestAward(id: 'wotd_view', coins: 4, xp: 17),
      const QuestAward(id: 'weekly_set_5', coins: 18, xp: 81),
    ];
    await tester.pump();
    await tester.pump();
    expect(toasts, <String>[l10n.economyQuestDoneMessage(22, 98)]);
    expect(awards.value, hasLength(3));

    CoinsService.instance.consumeQuestAwards();
    await tester.pump();
    expect(toasts, hasLength(1));

    awards.value = const <QuestAward>[QuestAward(id: 'trending_view', coins: 0, xp: 43)];
    await tester.pump();
    await tester.pump();
    expect(toasts.last, 'Quest done: +43 XP');
    expect(toasts, hasLength(2));
    await tester.pump(const Duration(seconds: 2));
  });
}
