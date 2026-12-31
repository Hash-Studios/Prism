import 'package:Prism/core/cache/prism_image_file_service.dart';
import 'package:Prism/env/env.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

class LegacyThumbnailFileService extends PrismImageFileService {
  LegacyThumbnailFileService({super.httpClient, String? owner, String? repo})
    : _ownerLower = (owner ?? Env.normalize(Env.ghUsername)).toLowerCase(),
      _repo = repo ?? Env.normalize(Env.ghRepoWalls);

  static const String _rawGithubPrefix = 'https://raw.githubusercontent.com/';
  static final RegExp _rawGithubUrlRe = RegExp(r'^https://raw\.githubusercontent\.com/([^?#]+)$');
  static final RegExp _refSegmentRe = RegExp(r'^[A-Za-z0-9._-]{1,255}$');
  static final RegExp _forbiddenSegmentCharsRe = RegExp(r'[/\\%?#\x00-\x1f\x7f]');
  static final RegExp _invalidPercentEncodingRe = RegExp('%(?![0-9A-Fa-f]{2})');

  final String _ownerLower;
  final String _repo;

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) {
    final String? proxy = _proxyUrl(url);
    if (proxy == null) {
      return super.get(url, headers: headers);
    }
    return super.get(proxy, headers: _proxyHeaders(headers));
  }

  /// Strips source credentials while preserving `If-None-Match` so the legacy-thumbs Worker can return 304.
  static Map<String, String>? _proxyHeaders(Map<String, String>? headers) {
    if (headers == null || headers.isEmpty) return null;
    for (final MapEntry<String, String> entry in headers.entries) {
      if (entry.key.toLowerCase() == 'if-none-match' && entry.value.trim().isNotEmpty) {
        return <String, String>{'If-None-Match': entry.value};
      }
    }
    return null;
  }

  /// Resolves a legacy GitHub raw thumbnail URL to the Prism proxy URL, or returns null when unchanged.
  @visibleForTesting
  String? resolveProxyUrl(String url) => _proxyUrl(url);

  String? _proxyUrl(String url) {
    if (_ownerLower.isEmpty || _repo.isEmpty) return null;
    if (!url.startsWith(_rawGithubPrefix)) return null;
    final RegExpMatch? match = _rawGithubUrlRe.firstMatch(url);
    if (match == null) return null;
    final String rawPath = match.group(1)!;
    if (_invalidPercentEncodingRe.hasMatch(rawPath)) return null;
    final List<String> encoded = rawPath.split('/');
    try {
      final List<String> parts = encoded.map(Uri.decodeComponent).toList();
      if (parts.length < 4 ||
          parts[0].toLowerCase() != _ownerLower ||
          parts[1] != _repo ||
          !_refSegmentRe.hasMatch(parts[2]) ||
          parts.any((part) => part.isEmpty || part == '.' || part == '..' || _forbiddenSegmentCharsRe.hasMatch(part)) ||
          !parts.last.startsWith('thumb_') ||
          parts.last == 'thumb_') {
        return null;
      }
      final String path = encoded.skip(2).join('/');
      if (path.length > 1024) return null;
      return 'https://prismwalls.com/api/legacy-thumbs/$path';
    } on FormatException {
      return null;
    }
  }
}
