import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

/// Traffic buckets reported by [WireByteProbe].
enum WireByteCategory {
  thumb('thumb'),
  preview('preview'),
  full('full'),
  aiApi('ai_api'),
  wallhaven('wallhaven'),
  pexels('pexels'),
  shortLink('short_link'),
  callable('callable'),
  other('other');

  const WireByteCategory(this.wireName);

  final String wireName;
}

/// Immutable byte and request counters for a single [WireByteCategory].
class WireByteCategoryStats {
  const WireByteCategoryStats({
    this.txBytes = 0,
    this.rxBytes = 0,
    this.requestCount = 0,
    this.cacheHits = 0,
    this.cacheMisses = 0,
  });

  final int txBytes;
  final int rxBytes;
  final int requestCount;
  final int cacheHits;
  final int cacheMisses;

  int get totalBytes => txBytes + rxBytes;

  WireByteCategoryStats deltaSince(WireByteCategoryStats baseline) => WireByteCategoryStats(
    txBytes: txBytes - baseline.txBytes,
    rxBytes: rxBytes - baseline.rxBytes,
    requestCount: requestCount - baseline.requestCount,
    cacheHits: cacheHits - baseline.cacheHits,
    cacheMisses: cacheMisses - baseline.cacheMisses,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'tx_bytes': txBytes,
    'rx_bytes': rxBytes,
    'total_bytes': totalBytes,
    'requests': requestCount,
    'cache_hits': cacheHits,
    'cache_misses': cacheMisses,
  };
}

/// Immutable point-in-time or phase-delta summary across all [WireByteCategory] buckets.
class WireByteSnapshot {
  WireByteSnapshot({
    required this.phase,
    required this.timestamp,
    required Map<WireByteCategory, WireByteCategoryStats> categories,
  }) : categories = Map<WireByteCategory, WireByteCategoryStats>.unmodifiable(categories);

  final String phase;
  final DateTime timestamp;
  final Map<WireByteCategory, WireByteCategoryStats> categories;

  WireByteCategoryStats statsFor(WireByteCategory category) => categories[category] ?? const WireByteCategoryStats();

  int get totalTxBytes => categories.values.fold<int>(0, (int sum, WireByteCategoryStats s) => sum + s.txBytes);
  int get totalRxBytes => categories.values.fold<int>(0, (int sum, WireByteCategoryStats s) => sum + s.rxBytes);
  int get totalBytes => totalTxBytes + totalRxBytes;
  int get totalRequests => categories.values.fold<int>(0, (int sum, WireByteCategoryStats s) => sum + s.requestCount);
  int get totalCacheHits => categories.values.fold<int>(0, (int sum, WireByteCategoryStats s) => sum + s.cacheHits);
  int get totalCacheMisses => categories.values.fold<int>(0, (int sum, WireByteCategoryStats s) => sum + s.cacheMisses);

  WireByteSnapshot deltaSince(WireByteSnapshot baseline, {required String phase}) {
    final Map<WireByteCategory, WireByteCategoryStats> delta = <WireByteCategory, WireByteCategoryStats>{};
    for (final WireByteCategory category in WireByteCategory.values) {
      delta[category] = statsFor(category).deltaSince(baseline.statsFor(category));
    }
    return WireByteSnapshot(phase: phase, timestamp: timestamp, categories: delta);
  }

  Map<String, Object?> toJson({String kind = 'wire_summary'}) {
    final Map<String, Object?> byCategory = <String, Object?>{};
    for (final WireByteCategory category in WireByteCategory.values) {
      byCategory[category.wireName] = statsFor(category).toJson();
    }
    return <String, Object?>{
      'kind': kind,
      'phase': phase,
      'ts': timestamp.toUtc().toIso8601String(),
      'tx_bytes': totalTxBytes,
      'rx_bytes': totalRxBytes,
      'total_bytes': totalBytes,
      'requests': totalRequests,
      'cache_hits': totalCacheHits,
      'cache_misses': totalCacheMisses,
      'categories': byCategory,
    };
  }

  String toNdjsonLine({String kind = 'wire_summary'}) => jsonEncode(toJson(kind: kind));
}

class _MutableCategoryCounter {
  int txBytes = 0;
  int rxBytes = 0;
  int requestCount = 0;
  int cacheHits = 0;
  int cacheMisses = 0;

  WireByteCategoryStats freeze() => WireByteCategoryStats(
    txBytes: txBytes,
    rxBytes: rxBytes,
    requestCount: requestCount,
    cacheHits: cacheHits,
    cacheMisses: cacheMisses,
  );
}

/// Debug/profile-only recorder for HTTP, socket, and Cloud Functions wire bytes.
///
/// In release builds ([kReleaseMode]), every entry point is a strict no-op with zero allocations or overrides.
class WireByteProbe {
  WireByteProbe._();

  /// Compile-time opt-in via `--dart-define=PRISM_WIRE_PROBE=true`. Ignored in release builds.
  static const bool envEnabled = bool.fromEnvironment('PRISM_WIRE_PROBE');

  static const String logPrefix = 'PRISM_WIRE';
  static const int _maxEventLogEntries = 5000;

  static final Map<WireByteCategory, _MutableCategoryCounter> _counters = <WireByteCategory, _MutableCategoryCounter>{
    for (final WireByteCategory c in WireByteCategory.values) c: _MutableCategoryCounter(),
  };

  static final List<Map<String, Object?>> _events = <Map<String, Object?>>[];
  static final List<WireByteSnapshot> _phaseDeltas = <WireByteSnapshot>[];

  static bool _enabled = false;
  static bool _installed = false;
  static bool _printEvents = false;
  static WireByteSnapshot? _phaseBaseline;
  static HttpOverrides? _previousOverrides;
  static void Function(String name, int reqBytes, int respBytes, int elapsedMs, bool ok)? _previousCallableSink;

  /// True only in non-release builds while the probe is enabled.
  static bool get isEnabled => !kReleaseMode && _enabled;

  /// True when [install] has wrapped [HttpOverrides.global] and [HttpsCallable.wireByteSink].
  static bool get isInstalled => !kReleaseMode && _installed;

  /// Enables or disables recording in debug/profile builds. Strict no-op in release builds.
  static void setEnabled(bool enabled) {
    if (kReleaseMode) return;
    _enabled = enabled;
  }

  /// Controls whether recorded events are echoed with [logPrefix] to [debugPrint].
  static void setPrintEvents(bool enabled) {
    if (kReleaseMode) return;
    _printEvents = enabled;
  }

  /// Installs [WireByteHttpOverrides] and attaches [HttpsCallable.wireByteSink].
  ///
  /// When [force] is false, installation requires `--dart-define=PRISM_WIRE_PROBE=true`.
  /// Always a no-op in release builds.
  static void install({bool force = false, bool printEvents = false}) {
    if (kReleaseMode) return;
    if (!force && !envEnabled) return;
    if (_installed) {
      _enabled = true;
      _printEvents = printEvents;
      return;
    }
    _enabled = true;
    _installed = true;
    _printEvents = printEvents;
    _phaseBaseline = snapshot(phase: 'startup');
    _previousOverrides = HttpOverrides.current;
    HttpOverrides.global = WireByteHttpOverrides(previous: _previousOverrides);
    _previousCallableSink = HttpsCallable.wireByteSink;
    HttpsCallable.wireByteSink = _handleCallableWireBytes;
  }

  /// Restores the previous [HttpOverrides] and [HttpsCallable.wireByteSink].
  static void uninstall() {
    if (kReleaseMode || !_installed) return;
    HttpOverrides.global = _previousOverrides;
    HttpsCallable.wireByteSink = _previousCallableSink;
    _previousOverrides = null;
    _previousCallableSink = null;
    _installed = false;
    _enabled = false;
    _printEvents = false;
  }

  /// Clears all accumulated counters, phase deltas, and recorded events.
  static void reset() {
    if (kReleaseMode) return;
    for (final _MutableCategoryCounter counter in _counters.values) {
      counter.txBytes = 0;
      counter.rxBytes = 0;
      counter.requestCount = 0;
      counter.cacheHits = 0;
      counter.cacheMisses = 0;
    }
    _events.clear();
    _phaseDeltas.clear();
    _phaseBaseline = _enabled ? snapshot(phase: 'reset') : null;
  }

  /// Classifies a Prism or third-party HTTP [uri] into a [WireByteCategory].
  static WireByteCategory classifyUri(Uri uri) {
    final String host = uri.host.toLowerCase();
    final String path = uri.path.toLowerCase();
    final List<String> segments = uri.pathSegments.map((String s) => s.toLowerCase()).toList(growable: false);
    final String lastSegment = segments.isEmpty ? '' : segments.last;

    if ((host == 'prismwalls.com' || host.endsWith('.prismwalls.com')) &&
        (path.startsWith('/api/links') || path.startsWith('/l/'))) {
      return WireByteCategory.shortLink;
    }

    if (host == 'th.wallhaven.cc' ||
        lastSegment.startsWith('thumb_') ||
        lastSegment.startsWith('thumb-') ||
        segments.contains('thumb') ||
        segments.contains('thumbs')) {
      return WireByteCategory.thumb;
    }

    if (path == '/wallpaperpreview' ||
        path.startsWith('/wallpaperpreview/') ||
        segments.contains('preview') ||
        segments.contains('previews') ||
        lastSegment.startsWith('preview_') ||
        lastSegment.startsWith('preview-') ||
        host.endsWith('.r2.dev')) {
      return WireByteCategory.preview;
    }

    if (((host == 'prismwalls.com' || host.endsWith('.prismwalls.com')) && path.startsWith('/api/ai')) ||
        host == 'fal.run' ||
        host.endsWith('.fal.run') ||
        host == 'fal.ai' ||
        host.endsWith('.fal.ai') ||
        host == 'generativelanguage.googleapis.com') {
      return WireByteCategory.aiApi;
    }

    if (host == 'wallhaven.cc' || host.endsWith('.wallhaven.cc')) {
      return WireByteCategory.wallhaven;
    }

    if (host == 'pexels.com' || host.endsWith('.pexels.com')) {
      return WireByteCategory.pexels;
    }

    if (host.endsWith('.cloudfunctions.net') || host.endsWith('.a.run.app')) {
      return WireByteCategory.callable;
    }

    if (host == 'raw.githubusercontent.com' ||
        host.endsWith('.r2.cloudflarestorage.com') ||
        host == 'firebasestorage.googleapis.com' ||
        segments.contains('full') ||
        segments.contains('original') ||
        segments.contains('originals') ||
        _looksLikeImagePath(lastSegment)) {
      return WireByteCategory.full;
    }

    return WireByteCategory.other;
  }

  static bool _looksLikeImagePath(String fileName) =>
      fileName.endsWith('.jpg') ||
      fileName.endsWith('.jpeg') ||
      fileName.endsWith('.png') ||
      fileName.endsWith('.webp') ||
      fileName.endsWith('.avif') ||
      fileName.endsWith('.heic') ||
      fileName.endsWith('.img');

  /// Records a completed or aborted HTTP transaction.
  static void recordHttp({
    required Uri uri,
    required int txBytes,
    required int rxBytes,
    int txBodyBytes = 0,
    int rxBodyBytes = 0,
    int? statusCode,
    String? method,
    int? elapsedMs,
    bool? cacheHit,
    bool cacheMiss = false,
  }) {
    if (!isEnabled) return;
    final WireByteCategory category = classifyUri(uri);
    final _MutableCategoryCounter counter = _counters[category]!;
    final int safeTx = txBytes < 0 ? 0 : txBytes;
    final int safeRx = rxBytes < 0 ? 0 : rxBytes;
    final bool isHit = cacheHit ?? (statusCode == HttpStatus.notModified);
    counter.txBytes += safeTx;
    counter.rxBytes += safeRx;
    counter.requestCount += 1;
    if (isHit) {
      counter.cacheHits += 1;
    } else if (cacheMiss) {
      counter.cacheMisses += 1;
    }
    _appendEvent(<String, Object?>{
      'kind': 'wire_request',
      'ts': DateTime.now().toUtc().toIso8601String(),
      'category': category.wireName,
      'host': uri.host,
      'path': uri.path,
      if (method != null) 'method': method,
      if (statusCode != null) 'status': statusCode,
      'tx_bytes': safeTx,
      'rx_bytes': safeRx,
      'tx_body_bytes': txBodyBytes < 0 ? 0 : txBodyBytes,
      'rx_body_bytes': rxBodyBytes < 0 ? 0 : rxBodyBytes,
      if (elapsedMs != null) 'elapsed_ms': elapsedMs,
      'cache_hit': isHit,
      'cache_miss': !isHit && cacheMiss,
    });
  }

  /// Records a Cloud Functions callable invocation's UTF-8 JSON request and response byte counts.
  static void recordCallable({
    required String name,
    required int reqBytes,
    required int respBytes,
    int elapsedMs = 0,
    bool ok = true,
  }) {
    if (!isEnabled) return;
    final _MutableCategoryCounter counter = _counters[WireByteCategory.callable]!;
    final int safeReq = reqBytes < 0 ? 0 : reqBytes;
    final int safeResp = respBytes < 0 ? 0 : respBytes;
    counter.txBytes += safeReq;
    counter.rxBytes += safeResp;
    counter.requestCount += 1;
    _appendEvent(<String, Object?>{
      'kind': 'wire_callable',
      'ts': DateTime.now().toUtc().toIso8601String(),
      'category': WireByteCategory.callable.wireName,
      'name': name,
      'tx_bytes': safeReq,
      'rx_bytes': safeResp,
      'elapsed_ms': elapsedMs,
      'ok': ok,
    });
  }

  /// Records a cache hit or miss attributed to [category] (e.g. disk image cache lookups).
  static void recordCacheEvent({required WireByteCategory category, required bool hit}) {
    if (!isEnabled) return;
    final _MutableCategoryCounter counter = _counters[category]!;
    if (hit) {
      counter.cacheHits += 1;
    } else {
      counter.cacheMisses += 1;
    }
  }

  /// Records raw socket byte traffic (e.g. upgraded or detached sockets).
  static void recordSocketBytes({required int txBytes, required int rxBytes, String? host, int? port}) {
    if (!isEnabled) return;
    final Uri uri = host == null || host.isEmpty
        ? Uri(scheme: 'tcp', host: 'socket')
        : Uri(scheme: 'https', host: host, port: port ?? 443);
    final WireByteCategory category = classifyUri(uri);
    final _MutableCategoryCounter counter = _counters[category]!;
    final int safeTx = txBytes < 0 ? 0 : txBytes;
    final int safeRx = rxBytes < 0 ? 0 : rxBytes;
    counter.txBytes += safeTx;
    counter.rxBytes += safeRx;
    if (safeTx > 0 || safeRx > 0) {
      _appendEvent(<String, Object?>{
        'kind': 'wire_socket',
        'ts': DateTime.now().toUtc().toIso8601String(),
        'category': category.wireName,
        if (host != null && host.isNotEmpty) 'host': host,
        if (port != null) 'port': port,
        'tx_bytes': safeTx,
        'rx_bytes': safeRx,
      });
    }
  }

  /// Returns an immutable snapshot of accumulated counters.
  static WireByteSnapshot snapshot({String phase = 'total'}) {
    if (kReleaseMode) {
      return WireByteSnapshot(
        phase: phase,
        timestamp: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        categories: const <WireByteCategory, WireByteCategoryStats>{},
      );
    }
    return WireByteSnapshot(
      phase: phase,
      timestamp: DateTime.now().toUtc(),
      categories: <WireByteCategory, WireByteCategoryStats>{
        for (final MapEntry<WireByteCategory, _MutableCategoryCounter> entry in _counters.entries)
          entry.key: entry.value.freeze(),
      },
    );
  }

  /// Computes and stores the byte delta since the previous phase boundary.
  static WireByteSnapshot completePhase(String completedPhase, {String? nextPhase}) {
    if (!isEnabled) {
      return WireByteSnapshot(
        phase: completedPhase,
        timestamp: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        categories: const <WireByteCategory, WireByteCategoryStats>{},
      );
    }
    final WireByteSnapshot current = snapshot(phase: nextPhase ?? completedPhase);
    final WireByteSnapshot baseline =
        _phaseBaseline ??
        WireByteSnapshot(
          phase: completedPhase,
          timestamp: current.timestamp,
          categories: const <WireByteCategory, WireByteCategoryStats>{},
        );
    final WireByteSnapshot delta = current.deltaSince(baseline, phase: completedPhase);
    _phaseBaseline = current;
    _phaseDeltas.add(delta);
    _appendEvent(delta.toJson(kind: 'wire_phase'));
    return delta;
  }

  /// Unmodifiable list of completed phase deltas.
  static List<WireByteSnapshot> get phaseDeltas =>
      kReleaseMode ? const <WireByteSnapshot>[] : List<WireByteSnapshot>.unmodifiable(_phaseDeltas);

  /// Exports recorded events and an optional final summary line as NDJSON.
  static String exportNdjson({bool includeSummary = true}) {
    if (kReleaseMode) return '';
    final StringBuffer buffer = StringBuffer();
    for (final Map<String, Object?> event in _events) {
      buffer.writeln(jsonEncode(event));
    }
    if (includeSummary) {
      buffer.writeln(snapshot().toNdjsonLine());
    }
    return buffer.toString();
  }

  static void _handleCallableWireBytes(String name, int reqBytes, int respBytes, int elapsedMs, bool ok) {
    final void Function(String, int, int, int, bool)? previous = _previousCallableSink;
    if (previous != null) {
      try {
        previous(name, reqBytes, respBytes, elapsedMs, ok);
      } catch (_) {
        // Diagnostics cannot break downstream sinks.
      }
    }
    recordCallable(name: name, reqBytes: reqBytes, respBytes: respBytes, elapsedMs: elapsedMs, ok: ok);
  }

  static void _appendEvent(Map<String, Object?> event) {
    if (_events.length >= _maxEventLogEntries) {
      _events.removeAt(0);
    }
    _events.add(event);
    if (_printEvents) {
      debugPrint('$logPrefix ${jsonEncode(event)}');
    }
  }
}

/// Composable [HttpOverrides] wrapper that delegates to [previous] and wraps [HttpClient]
/// requests, responses, and detached sockets to count actual wire bytes without modifying HTTP semantics.
class WireByteHttpOverrides extends HttpOverrides {
  WireByteHttpOverrides({HttpOverrides? previous}) : _previous = previous;

  final HttpOverrides? _previous;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final HttpClient inner = _previous?.createHttpClient(context) ?? super.createHttpClient(context);
    if (kReleaseMode) return inner;
    return _WireByteHttpClient(inner);
  }

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) =>
      _previous?.findProxyFromEnvironment(url, environment) ?? super.findProxyFromEnvironment(url, environment);
}

class _WireByteHttpClient implements HttpClient {
  _WireByteHttpClient(this._inner);

  final HttpClient _inner;

  Future<HttpClientRequest> _wrap(Future<HttpClientRequest> future) async => _WireByteHttpClientRequest(await future);

  @override
  bool get autoUncompress => _inner.autoUncompress;

  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;

  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;

  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;

  @override
  Duration get idleTimeout => _inner.idleTimeout;

  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;

  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;

  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;

  @override
  String? get userAgent => _inner.userAgent;

  @override
  set userAgent(String? value) => _inner.userAgent = value;

  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials credentials) =>
      _inner.addCredentials(url, realm, credentials);

  @override
  void addProxyCredentials(String host, int port, String realm, HttpClientCredentials credentials) =>
      _inner.addProxyCredentials(host, port, realm, credentials);

  @override
  set authenticate(Future<bool> Function(Uri url, String scheme, String? realm)? f) => _inner.authenticate = f;

  @override
  set authenticateProxy(Future<bool> Function(String host, int port, String scheme, String? realm)? f) =>
      _inner.authenticateProxy = f;

  @override
  set badCertificateCallback(bool Function(X509Certificate cert, String host, int port)? callback) =>
      _inner.badCertificateCallback = callback;

  @override
  set connectionFactory(Future<ConnectionTask<Socket>> Function(Uri url, String? proxyHost, int? proxyPort)? f) =>
      _inner.connectionFactory = f;

  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;

  @override
  set keyLog(void Function(String line)? callback) => _inner.keyLog = callback;

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  Future<HttpClientRequest> delete(String host, int port, String path) => _wrap(_inner.delete(host, port, path));

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => _wrap(_inner.deleteUrl(url));

  @override
  Future<HttpClientRequest> get(String host, int port, String path) => _wrap(_inner.get(host, port, path));

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _wrap(_inner.getUrl(url));

  @override
  Future<HttpClientRequest> head(String host, int port, String path) => _wrap(_inner.head(host, port, path));

  @override
  Future<HttpClientRequest> headUrl(Uri url) => _wrap(_inner.headUrl(url));

  @override
  Future<HttpClientRequest> open(String method, String host, int port, String path) =>
      _wrap(_inner.open(method, host, port, path));

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => _wrap(_inner.openUrl(method, url));

  @override
  Future<HttpClientRequest> patch(String host, int port, String path) => _wrap(_inner.patch(host, port, path));

  @override
  Future<HttpClientRequest> patchUrl(Uri url) => _wrap(_inner.patchUrl(url));

  @override
  Future<HttpClientRequest> post(String host, int port, String path) => _wrap(_inner.post(host, port, path));

  @override
  Future<HttpClientRequest> postUrl(Uri url) => _wrap(_inner.postUrl(url));

  @override
  Future<HttpClientRequest> put(String host, int port, String path) => _wrap(_inner.put(host, port, path));

  @override
  Future<HttpClientRequest> putUrl(Uri url) => _wrap(_inner.putUrl(url));
}

class _WireByteHttpClientRequest implements HttpClientRequest {
  _WireByteHttpClientRequest(this._inner) : _stopwatch = Stopwatch()..start();

  final HttpClientRequest _inner;
  final Stopwatch _stopwatch;
  int _txBodyBytes = 0;

  int _estimateRequestHeaderBytes() {
    final String path = uri.path.isEmpty ? '/' : uri.path;
    final String target = uri.hasQuery ? '$path?${uri.query}' : path;
    // "$method $target HTTP/1.1\r\n" + trailing "\r\n"
    int total = method.length + 1 + target.length + 11 + 2;
    headers.forEach((String name, List<String> values) {
      for (final String value in values) {
        // "$name: $value\r\n"
        total += name.length + 2 + value.length + 2;
      }
    });
    return total;
  }

  @override
  bool get bufferOutput => _inner.bufferOutput;

  @override
  set bufferOutput(bool value) => _inner.bufferOutput = value;

  @override
  int get contentLength => _inner.contentLength;

  @override
  set contentLength(int value) => _inner.contentLength = value;

  @override
  Encoding get encoding => _inner.encoding;

  @override
  set encoding(Encoding value) => _inner.encoding = value;

  @override
  bool get followRedirects => _inner.followRedirects;

  @override
  set followRedirects(bool value) => _inner.followRedirects = value;

  @override
  int get maxRedirects => _inner.maxRedirects;

  @override
  set maxRedirects(int value) => _inner.maxRedirects = value;

  @override
  bool get persistentConnection => _inner.persistentConnection;

  @override
  set persistentConnection(bool value) => _inner.persistentConnection = value;

  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;

  @override
  List<Cookie> get cookies => _inner.cookies;

  @override
  HttpHeaders get headers => _inner.headers;

  @override
  String get method => _inner.method;

  @override
  Uri get uri => _inner.uri;

  @override
  Future<HttpClientResponse> get done => _inner.done;

  @override
  void abort([Object? exception, StackTrace? stackTrace]) => _inner.abort(exception, stackTrace);

  @override
  void add(List<int> data) {
    _txBodyBytes += data.length;
    _inner.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) => _inner.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) => _inner.addStream(
    stream.map((List<int> chunk) {
      _txBodyBytes += chunk.length;
      return chunk;
    }),
  );

  @override
  Future<HttpClientResponse> close() async {
    final int txHeaderBytes = _estimateRequestHeaderBytes();
    final int txTotalBytes = txHeaderBytes + _txBodyBytes;
    final HttpClientResponse response = await _inner.close();
    return _WireByteHttpClientResponse(
      response,
      uri: uri,
      method: method,
      txTotalBytes: txTotalBytes,
      txBodyBytes: _txBodyBytes,
      stopwatch: _stopwatch,
    );
  }

  @override
  Future<void> flush() => _inner.flush();

  @override
  void write(Object? object) {
    final String text = '$object';
    _txBodyBytes += encoding.encode(text).length;
    _inner.write(object);
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {
    final List<Object?> items = objects.toList(growable: false);
    if (items.isNotEmpty) {
      final String joined = items.map((Object? item) => '$item').join(separator);
      _txBodyBytes += encoding.encode(joined).length;
    }
    _inner.writeAll(items, separator);
  }

  @override
  void writeCharCode(int charCode) {
    _txBodyBytes += encoding.encode(String.fromCharCode(charCode)).length;
    _inner.writeCharCode(charCode);
  }

  @override
  void writeln([Object? object = '']) {
    final String text = '$object\n';
    _txBodyBytes += encoding.encode(text).length;
    _inner.writeln(object);
  }
}

class _WireByteHttpClientResponse extends Stream<List<int>> implements HttpClientResponse {
  _WireByteHttpClientResponse(
    this._inner, {
    required Uri uri,
    required String method,
    required int txTotalBytes,
    required int txBodyBytes,
    required Stopwatch stopwatch,
  }) : _uri = uri,
       _method = method,
       _txTotalBytes = txTotalBytes,
       _txBodyBytes = txBodyBytes,
       _stopwatch = stopwatch {
    if (_method == 'HEAD' || _inner.statusCode == HttpStatus.noContent || _inner.statusCode == HttpStatus.notModified) {
      // Callers frequently skip draining empty-body responses (HEAD/204/304).
      _recordOnce();
    }
  }

  final HttpClientResponse _inner;
  final Uri _uri;
  final String _method;
  final int _txTotalBytes;
  final int _txBodyBytes;
  final Stopwatch _stopwatch;

  int _rxStreamBytes = 0;
  bool _recorded = false;

  int _estimateResponseHeaderBytes() {
    // "HTTP/1.1 $statusCode $reasonPhrase\r\n" + trailing "\r\n"
    int total = 9 + statusCode.toString().length + 1 + reasonPhrase.length + 2 + 2;
    headers.forEach((String name, List<String> values) {
      for (final String value in values) {
        total += name.length + 2 + value.length + 2;
      }
    });
    return total;
  }

  void _recordOnce({bool completedNormally = true}) {
    if (_recorded) return;
    _recorded = true;
    final String? contentEncoding = headers.value(HttpHeaders.contentEncodingHeader);
    final bool isCompressed =
        contentEncoding != null && contentEncoding.isNotEmpty && contentEncoding.toLowerCase() != 'identity';
    final int rxBodyBytes = (completedNormally && isCompressed && contentLength >= 0) ? contentLength : _rxStreamBytes;
    final int rxTotalBytes = _estimateResponseHeaderBytes() + rxBodyBytes;
    WireByteProbe.recordHttp(
      uri: _uri,
      method: _method,
      statusCode: statusCode,
      txBytes: _txTotalBytes,
      rxBytes: rxTotalBytes,
      txBodyBytes: _txBodyBytes,
      rxBodyBytes: rxBodyBytes,
      elapsedMs: _stopwatch.elapsedMilliseconds,
    );
  }

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _WireByteStreamSubscription(
    _inner.listen(
      (List<int> chunk) {
        _rxStreamBytes += chunk.length;
        onData?.call(chunk);
      },
      onError: (Object error, StackTrace stackTrace) {
        _recordOnce(completedNormally: false);
        _forwardStreamError(onError, error, stackTrace);
      },
      onDone: () {
        _recordOnce();
        onDone?.call();
      },
      cancelOnError: cancelOnError,
    ),
    onChunk: (List<int> chunk) => _rxStreamBytes += chunk.length,
    onComplete: () => _recordOnce(),
    onAbort: () => _recordOnce(completedNormally: false),
  );

  static void _forwardStreamError(Function? handler, Object error, StackTrace stackTrace) {
    if (handler == null) return;
    if (handler is void Function(Object, StackTrace)) {
      handler(error, stackTrace);
    } else if (handler is void Function(Object)) {
      handler(error);
    } else {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  @override
  X509Certificate? get certificate => _inner.certificate;

  @override
  HttpClientResponseCompressionState get compressionState => _inner.compressionState;

  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;

  @override
  int get contentLength => _inner.contentLength;

  @override
  List<Cookie> get cookies => _inner.cookies;

  @override
  Future<Socket> detachSocket() async {
    _recordOnce();
    final Socket socket = await _inner.detachSocket();
    return _WireByteSocket(socket, host: _uri.host, port: _uri.hasPort ? _uri.port : null);
  }

  @override
  HttpHeaders get headers => _inner.headers;

  @override
  bool get isRedirect => _inner.isRedirect;

  @override
  bool get persistentConnection => _inner.persistentConnection;

  @override
  String get reasonPhrase => _inner.reasonPhrase;

  @override
  Future<HttpClientResponse> redirect([String? method, Uri? url, bool? followLoops]) async {
    _recordOnce();
    final HttpClientResponse redirected = await _inner.redirect(method, url, followLoops);
    return _WireByteHttpClientResponse(
      redirected,
      uri: url ?? _uri,
      method: method ?? _method,
      txTotalBytes: 0,
      txBodyBytes: 0,
      stopwatch: _stopwatch,
    );
  }

  @override
  List<RedirectInfo> get redirects => _inner.redirects;

  @override
  int get statusCode => _inner.statusCode;
}

class _WireByteStreamSubscription implements StreamSubscription<List<int>> {
  _WireByteStreamSubscription(
    this._inner, {
    required void Function(List<int>) onChunk,
    required VoidCallback onComplete,
    required VoidCallback onAbort,
  }) : _onChunk = onChunk,
       _onComplete = onComplete,
       _onAbort = onAbort;

  final StreamSubscription<List<int>> _inner;
  final void Function(List<int>) _onChunk;
  final VoidCallback _onComplete;
  final VoidCallback _onAbort;

  @override
  Future<E> asFuture<E>([E? futureValue]) => _inner.asFuture<E>(futureValue);

  @override
  Future<void> cancel() {
    _onAbort();
    return _inner.cancel();
  }

  @override
  bool get isPaused => _inner.isPaused;

  @override
  void onData(void Function(List<int> data)? handleData) {
    _inner.onData((List<int> chunk) {
      _onChunk(chunk);
      handleData?.call(chunk);
    });
  }

  @override
  void onDone(void Function()? handleDone) {
    _inner.onDone(() {
      _onComplete();
      handleDone?.call();
    });
  }

  @override
  void onError(Function? handleError) {
    _inner.onError((Object error, StackTrace stackTrace) {
      _onAbort();
      _WireByteHttpClientResponse._forwardStreamError(handleError, error, stackTrace);
    });
  }

  @override
  void pause([Future<void>? resumeSignal]) => _inner.pause(resumeSignal);

  @override
  void resume() => _inner.resume();
}

class _WireByteSocket extends Stream<Uint8List> implements Socket {
  _WireByteSocket(this._inner, {String? host, int? port}) : _host = host, _targetPort = port;

  final Socket _inner;
  final String? _host;
  final int? _targetPort;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _inner.listen(
    (Uint8List chunk) {
      WireByteProbe.recordSocketBytes(txBytes: 0, rxBytes: chunk.length, host: _host, port: _targetPort);
      onData?.call(chunk);
    },
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  InternetAddress get address => _inner.address;

  @override
  int get port => _inner.port;

  @override
  InternetAddress get remoteAddress => _inner.remoteAddress;

  @override
  int get remotePort => _inner.remotePort;

  @override
  Encoding get encoding => _inner.encoding;

  @override
  set encoding(Encoding value) => _inner.encoding = value;

  @override
  Future<void> get done => _inner.done;

  @override
  void add(List<int> data) {
    WireByteProbe.recordSocketBytes(txBytes: data.length, rxBytes: 0, host: _host, port: _targetPort);
    _inner.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) => _inner.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) => _inner.addStream(
    stream.map((List<int> chunk) {
      WireByteProbe.recordSocketBytes(txBytes: chunk.length, rxBytes: 0, host: _host, port: _targetPort);
      return chunk;
    }),
  );

  @override
  Future<void> close() => _inner.close();

  @override
  void destroy() => _inner.destroy();

  @override
  Future<void> flush() => _inner.flush();

  @override
  Uint8List getRawOption(RawSocketOption option) => _inner.getRawOption(option);

  @override
  bool setOption(SocketOption option, bool enabled) => _inner.setOption(option, enabled);

  @override
  void setRawOption(RawSocketOption option) => _inner.setRawOption(option);

  @override
  void write(Object? object) {
    final int len = encoding.encode('$object').length;
    WireByteProbe.recordSocketBytes(txBytes: len, rxBytes: 0, host: _host, port: _targetPort);
    _inner.write(object);
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {
    final List<Object?> items = objects.toList(growable: false);
    if (items.isNotEmpty) {
      final int len = encoding.encode(items.map((Object? item) => '$item').join(separator)).length;
      WireByteProbe.recordSocketBytes(txBytes: len, rxBytes: 0, host: _host, port: _targetPort);
    }
    _inner.writeAll(items, separator);
  }

  @override
  void writeCharCode(int charCode) {
    final int len = encoding.encode(String.fromCharCode(charCode)).length;
    WireByteProbe.recordSocketBytes(txBytes: len, rxBytes: 0, host: _host, port: _targetPort);
    _inner.writeCharCode(charCode);
  }

  @override
  void writeln([Object? object = '']) {
    final int len = encoding.encode('$object\n').length;
    WireByteProbe.recordSocketBytes(txBytes: len, rxBytes: 0, host: _host, port: _targetPort);
    _inner.writeln(object);
  }
}
