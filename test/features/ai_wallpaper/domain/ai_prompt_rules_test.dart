import 'dart:io';

import 'package:Prism/features/ai_wallpaper/domain/ai_prompt_rules.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the blocked terms and their pattern are the same as in the worker', () {
    final String worker = File('infra/cloudflare/worker/src/ai.ts').readAsStringSync();
    final String list = RegExp(r'const BLOCKED_PROMPT_TERMS = \[(.*?)\];', dotAll: true).firstMatch(worker)!.group(1)!;
    expect(RegExp("'([^']+)'").allMatches(list).map((RegExpMatch m) => m.group(1)), aiBlockedPromptTerms);
    expect(worker, contains(r"map((term) => term.replaceAll(' ', '\\s+')).join('|')})(?:s|d|ed|ing)?\\b`,"));
  });

  for (final String text in <String>['a RAPE scene', 'deepfake \n nudes', 'gore killing']) {
    test('"$text" is blocked', () => expect(isAiPromptBlocked(text, isDuo: false), isTrue));
  }

  for (final String text in <String>[
    'purple grape vines',
    'draped silk',
    'child on a beach',
    'batman at night',
    '<rape> field',
  ]) {
    test('"$text" is allowed', () => expect(isAiPromptBlocked(text, isDuo: false), isFalse));
  }

  test('Duo also refuses characters, brands and real people, as whole words', () {
    expect(isAiPromptBlocked('Spider-Man on a roof', isDuo: true), isTrue);
    expect(isAiPromptBlocked('a marvelous valley', isDuo: true), isFalse);
  });

  // The worker reads these as "niketm", "nikes" and "nikes", which are not on its list.
  for (final String text in <String>['Nike\u2122 shoes', 'nike\u200Bs', 'nike\u0301s']) {
    test('Duo allows ${text.runes.toList()}, as the worker does', () {
      expect(isAiPromptBlocked(text, isDuo: true), isFalse);
    });
  }

  test('the German refusal says Coins, like the other AI strings', () {
    expect(
      lookupAppLocalizations(const Locale('de')).economyAiPromptBlockedNoCoins,
      endsWith('keine Coins verwendet.'),
    );
  });
}
