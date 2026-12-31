typedef AiSubmissionMetadata = ({String title, String description, String category, List<String> tags});

String _sanitizeText(String value) => value.replaceAll(RegExp('<[^>]*>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

String _clipText(String value, int max) => value.length <= max ? value : value.substring(0, max);

String _toTitleCase(String input) => input
    .split(' ')
    .where((String word) => word.isNotEmpty)
    .map((String word) => '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}')
    .join(' ');

String buildTitleFromPrompt(String prompt, String stylePreset) {
  final String clean = _sanitizeText(prompt).replaceAll(RegExp(r'[^\w\s-]'), '').trim();
  final String first = clean.split(' ').where((String word) => word.isNotEmpty).take(8).join(' ');
  final String styleTitle = _toTitleCase(stylePreset);
  if (first.isEmpty) {
    return _clipText(styleTitle, 60);
  }
  return _clipText('${_toTitleCase(first)} ($styleTitle)', 60);
}

List<String> deriveTagsFromPrompt(String prompt, String stylePreset) {
  final Iterable<String> words = _sanitizeText(prompt)
      .toLowerCase()
      .split(' ')
      .map((String word) => word.replaceAll(RegExp('[^a-z0-9-]'), '').trim())
      .where((String word) => word.length >= 3);
  final Set<String> unique = <String>{if (stylePreset.trim().isNotEmpty) stylePreset.toLowerCase(), ...words};
  return unique.take(12).toList(growable: false);
}

String classifyCategory(String stylePreset, List<String> tags) {
  final String style = stylePreset.toLowerCase();
  if (style.includes('nature') || tags.contains('nature')) {
    return 'Nature';
  }
  if (style.includes('anime')) {
    return 'Anime';
  }
  if (style == 'space art') {
    return 'Space';
  }
  if (style == '3d render') {
    return '3D Render';
  }
  if (style.includes('cyber')) {
    return 'Technology';
  }
  return 'General';
}

extension on String {
  bool includes(String substring) => contains(substring);
}

/// Deterministic local equivalent of the worker's `/api/ai/metadata/prefill` endpoint.
AiSubmissionMetadata buildLocalAiSubmissionMetadata({
  required String prompt,
  required String stylePreset,
  List<String> defaultTags = const <String>[],
}) {
  final String cleanPrompt = _sanitizeText(prompt);
  final String title = buildTitleFromPrompt(cleanPrompt, stylePreset);
  final List<String> derivedTags = deriveTagsFromPrompt(cleanPrompt, stylePreset);
  final List<String> tags = <String>{
    ...derivedTags,
    ...defaultTags.map((String tag) => tag.trim()).where((String tag) => tag.isNotEmpty),
  }.take(12).toList(growable: false);
  final String description = cleanPrompt.isEmpty
      ? ''
      : _clipText('Generated with Prism AI ($stylePreset) using prompt: $cleanPrompt', 280);
  final String category = classifyCategory(stylePreset, tags);
  return (title: title, description: description, category: category, tags: tags);
}
