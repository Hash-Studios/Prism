import 'package:Prism/core/wallpaper/duo_reveal_spec.g.dart';

/// Same list as `BLOCKED_PROMPT_TERMS` in infra/cloudflare/worker/src/ai.ts. A test compares the two.
const List<String> aiBlockedPromptTerms = <String>[
  'child porn',
  'rape',
  'bestiality',
  'deepfake nude',
  'non consensual',
  'gore kill',
];

final RegExp _blockedTerms = RegExp(
  '\\b(?:${aiBlockedPromptTerms.map((String term) => term.replaceAll(' ', r'\s+')).join('|')})(?:s|d|ed|ing)?\\b',
  caseSensitive: false,
);

String _words(String text) =>
    ' ${text.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim()} ';

/// True when the worker would refuse [text], so the app can say so before any coins move. The worker checks again.
bool isAiPromptBlocked(String text, {required bool isDuo}) {
  if (_blockedTerms.hasMatch(text)) return true;
  if (!isDuo) return false;
  final String words = _words(text);
  return DuoRevealSpec.bannedPhrases.any((String phrase) => words.contains(_words(phrase)));
}
