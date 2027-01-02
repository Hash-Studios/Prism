bool isValidNetworkUrl(String? rawUrl) {
  if (rawUrl == null || rawUrl.isEmpty) return false;
  final int len = rawUrl.length;
  var start = 0;
  var end = len;
  while (start < end && rawUrl.codeUnitAt(start) <= 0x20) {
    start++;
  }
  while (end > start && rawUrl.codeUnitAt(end - 1) <= 0x20) {
    end--;
  }
  final int trimmedLen = end - start;
  if (trimmedLen < 8) return false;
  // Check http:// or https:// prefix without allocating a trimmed String on misses.
  if ((rawUrl.codeUnitAt(start) | 0x20) != 0x68 || // h
      (rawUrl.codeUnitAt(start + 1) | 0x20) != 0x74 || // t
      (rawUrl.codeUnitAt(start + 2) | 0x20) != 0x74 || // t
      (rawUrl.codeUnitAt(start + 3) | 0x20) != 0x70) {
    // p
    return false;
  }
  final int hostStart;
  final int c4 = rawUrl.codeUnitAt(start + 4);
  if (c4 == 0x3a && rawUrl.codeUnitAt(start + 5) == 0x2f && rawUrl.codeUnitAt(start + 6) == 0x2f) {
    hostStart = start + 7;
  } else if ((c4 | 0x20) == 0x73 &&
      trimmedLen >= 9 &&
      rawUrl.codeUnitAt(start + 5) == 0x3a &&
      rawUrl.codeUnitAt(start + 6) == 0x2f &&
      rawUrl.codeUnitAt(start + 7) == 0x2f) {
    hostStart = start + 8;
  } else {
    return false;
  }
  // Fast-path standard ASCII host + path/query URLs without Uri.tryParse allocation.
  var i = hostStart;
  var hasHostChar = false;
  var fastOk = true;
  while (i < end) {
    final int c = rawUrl.codeUnitAt(i);
    if (c == 0x2f || c == 0x3f || c == 0x23) break; // '/', '?', '#'
    final bool isHostByte =
        (c >= 0x61 && c <= 0x7a) || // a-z
        (c >= 0x41 && c <= 0x5a) || // A-Z
        (c >= 0x30 && c <= 0x39) || // 0-9
        c == 0x2d || // -
        c == 0x2e; // .
    if (!isHostByte) {
      fastOk = false;
      break;
    }
    hasHostChar = true;
    i++;
  }
  if (fastOk && hasHostChar) {
    // Validate remaining path/query/fragment characters contain no whitespace, control chars, or ambiguous syntax.
    while (i < end) {
      final int c = rawUrl.codeUnitAt(i);
      if (c <= 0x20 ||
          c >= 0x7f ||
          c == 0x25 ||
          c == 0x5b ||
          c == 0x5d ||
          c == 0x5c ||
          c == 0x22 ||
          c == 0x3c ||
          c == 0x3e ||
          c == 0x7b ||
          c == 0x7d ||
          c == 0x7c ||
          c == 0x5e ||
          c == 0x60) {
        fastOk = false;
        break;
      }
      i++;
    }
    if (fastOk) return true;
  }
  final String candidate = start == 0 && end == len ? rawUrl : rawUrl.substring(start, end);
  final Uri? uri = Uri.tryParse(candidate);
  if (uri == null) {
    return false;
  }
  final String scheme = uri.scheme.toLowerCase();
  return (scheme == 'http' || scheme == 'https') && uri.host.isNotEmpty;
}

/// File name for a downloaded wallpaper: the last path segment of [link] without its extension.
/// The native side adds the extension, so keeping `.jpeg` here gave `name.jpeg.jpg`.
String downloadBaseName(String link) {
  final Uri? uri = Uri.tryParse(link);
  final String last = uri != null && uri.pathSegments.isNotEmpty ? uri.pathSegments.last : link.split('/').last;
  final int dot = last.lastIndexOf('.');
  return dot > 0 ? last.substring(0, dot) : last;
}
