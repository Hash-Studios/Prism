import 'dart:io';

import 'package:Prism/features/ai_wallpaper/domain/ai_prompt_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the blocked terms and their pattern are the same as in the worker', () {
    final String worker = File('infra/cloudflare/worker/src/ai.ts').readAsStringSync();
    final String list = RegExp(r'const BLOCKED_PROMPT_TERMS = \[(.*?)\];', dotAll: true).firstMatch(worker)!.group(1)!;
    expect(RegExp("'([^']+)'").allMatches(list).map((RegExpMatch m) => m.group(1)), aiBlockedPromptTerms);
    expect(worker, contains(r"map((term) => term.replaceAll(' ', '\\s+')).join('|')})(?:s|d|ed|ing)?\\b`,"));
    final String duo = File('infra/cloudflare/worker/src/ai_duo_prompt.ts').readAsStringSync();
    expect(duo, contains('!/[<>]/.test(text)'));
  });

  for (final String text in <String>['a RAPE scene', 'deepfake \n nudes', 'gore killing']) {
    test('"$text" is blocked', () => expect(isAiPromptBlocked(text), isTrue));
  }

  for (final String text in <String>[
    'purple grape vines',
    'draped silk',
    'child on a beach',
    'batman at night',
    'Spider-Man on a roof',
    '<rape> field',
    '<b>fox</b>',
  ]) {
    test('"$text" is allowed', () => expect(isAiPromptBlocked(text), isFalse));
  }

  for (final String text in <String>['<b>fox</b>', '<Pikachu>', '<rape> field', 'cat < dog', 'cat > dog']) {
    test('Duo blocks "$text" before coins move, as parseDuoPrompt does', () {
      expect(isAiPromptBlocked(text, isDuo: true), isTrue);
    });
  }

  for (final String text in <String>['Mickey Mouse', 'Spider-Man on a roof']) {
    test('Duo allows "$text"', () => expect(isAiPromptBlocked(text, isDuo: true), isFalse));
  }
}
