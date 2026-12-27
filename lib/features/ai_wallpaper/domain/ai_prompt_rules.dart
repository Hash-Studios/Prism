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

final RegExp _tags = RegExp('<[^>]*>');
final RegExp _marks = RegExp(r'[\p{M}\p{Cf}]', unicode: true);
final RegExp _separators = RegExp(r'[^\p{L}\p{N}\p{So}\p{Sc}]+', unicode: true);

/// `normalizeDuoText` in the worker, without NFKD, which Dart lacks. NFKD turns some symbols into letters ("Nike™" is
/// "niketm" there), so a symbol is not a word break here. Then this can miss a phrase but never adds one.
String _words(String text) => ' ${text.toLowerCase().replaceAll(_marks, '').replaceAll(_separators, ' ').trim()} ';

/// True when the worker would refuse [prompt], so the app can say so before any coins move. The worker checks again.
bool isAiPromptBlocked(String prompt, {required bool isDuo}) {
  // The worker drops tags before it checks.
  final String text = prompt.replaceAll(_tags, ' ');
  if (_blockedTerms.hasMatch(text)) return true;
  if (!isDuo) return false;
  final String words = _words(text);
  return DuoRevealSpec.bannedPhrases.any((String phrase) => words.contains(_words(phrase)));
}
