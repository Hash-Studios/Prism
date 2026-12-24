import 'dart:io';

import 'package:Prism/features/ai_wallpaper/domain/ai_prompt_rules.dart';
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

  for (final String text in <String>['purple grape vines', 'draped silk', 'child on a beach', 'batman at night']) {
    test('"$text" is allowed', () => expect(isAiPromptBlocked(text, isDuo: false), isFalse));
  }

  test('Duo also refuses characters, brands and real people, as whole words', () {
    expect(isAiPromptBlocked('Spider-Man on a roof', isDuo: true), isTrue);
    expect(isAiPromptBlocked('a marvelous valley', isDuo: true), isFalse);
  });
}
