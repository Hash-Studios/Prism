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
final RegExp _angleBrackets = RegExp('[<>]');

/// True when the worker would refuse [prompt], so the app can say so before any coins move. The worker checks again.
/// Non-Duo prompts drop tags first, as in `sanitizeText`; Duo prompts reject `<` and `>` in `parseDuoPrompt`.
bool isAiPromptBlocked(String prompt, {bool isDuo = false}) {
  if (isDuo && _angleBrackets.hasMatch(prompt)) return true;
  return _blockedTerms.hasMatch(prompt.replaceAll(_tags, ' '));
}
