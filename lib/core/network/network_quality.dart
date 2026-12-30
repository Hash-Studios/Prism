import 'package:flutter/foundation.dart';

/// Passive connection quality tier inferred from real HTTP transfers without sending probe bytes.
enum NetworkQuality { offline, constrained, normal }

/// Passive zero-probe-byte EWMA throughput and RTT estimator updated from real network transfers.
///
/// Classifies the active connection as [NetworkQuality.offline], [NetworkQuality.constrained] (e.g. 3G / high-RTT /
/// low-throughput links), or [NetworkQuality.normal] so callers can skip optional speculative work like warm-up
/// probes on slow networks.
class NetworkQualityMonitor {
  NetworkQualityMonitor({
    double alpha = defaultAlpha,
    double constrainedBytesPerSec = defaultConstrainedBytesPerSec,
    double constrainedRttMs = defaultConstrainedRttMs,
    int minThroughputSampleBytes = defaultMinThroughputSampleBytes,
  }) : assert(alpha > 0 && alpha <= 1, 'EWMA alpha must be in (0, 1].'),
       _alpha = alpha,
       _constrainedBytesPerSec = constrainedBytesPerSec,
       _constrainedRttMs = constrainedRttMs,
       _minThroughputSampleBytes = minThroughputSampleBytes;

  static const double defaultAlpha = 0.3;

  /// 128 KB/s (~1 Mbps): typical 3G / congested cellular ceiling.
  static const double defaultConstrainedBytesPerSec = 128 * 1024;

  /// 800 ms TTFB/RTT indicates a high-latency or congested link.
  static const double defaultConstrainedRttMs = 800;

  /// Ignore tiny responses when estimating throughput so framing overhead does not skew bandwidth.
  static const int defaultMinThroughputSampleBytes = 4096;

  static final NetworkQualityMonitor instance = NetworkQualityMonitor();

  final double _alpha;
  final double _constrainedBytesPerSec;
  final double _constrainedRttMs;
  final int _minThroughputSampleBytes;

  double? _ewmaBytesPerSec;
  double? _ewmaRttMs;
  bool _offline = false;

  /// Current inferred [NetworkQuality]. Defaults optimistically to [NetworkQuality.normal] before samples arrive.
  NetworkQuality get current {
    if (_offline) return NetworkQuality.offline;
    final double? bps = _ewmaBytesPerSec;
    if (bps != null && bps < _constrainedBytesPerSec) return NetworkQuality.constrained;
    final double? rtt = _ewmaRttMs;
    if (rtt != null && rtt >= _constrainedRttMs) return NetworkQuality.constrained;
    return NetworkQuality.normal;
  }

  /// Current EWMA throughput estimate in bytes/sec, or `null` if no qualifying transfer has completed yet.
  @visibleForTesting
  double? get estimatedBytesPerSec => _ewmaBytesPerSec;

  /// Current EWMA header RTT estimate in milliseconds, or `null` if no response has arrived yet.
  @visibleForTesting
  double? get estimatedRttMs => _ewmaRttMs;

  /// Records a completed HTTP transfer's payload size and timing.
  void recordTransfer({required int bytes, required Duration elapsed, Duration? rtt}) {
    _offline = false;
    if (rtt != null) {
      _updateRtt(rtt);
    }
    if (bytes >= _minThroughputSampleBytes && elapsed.inMicroseconds > 0) {
      final double sampleBps = bytes * 1000000.0 / elapsed.inMicroseconds;
      final double? previous = _ewmaBytesPerSec;
      _ewmaBytesPerSec = previous == null ? sampleBps : (_alpha * sampleBps) + ((1 - _alpha) * previous);
    }
  }

  /// Records an HTTP response's header latency (time to first byte).
  void recordRtt(Duration rtt) {
    _offline = false;
    _updateRtt(rtt);
  }

  /// Marks the monitor offline (e.g. when OS connectivity drops or a probe fails).
  void reportOffline() {
    _offline = true;
  }

  /// Marks the monitor online without altering existing EWMA throughput/RTT history.
  void reportOnline() {
    _offline = false;
  }

  void _updateRtt(Duration rtt) {
    if (rtt.inMicroseconds <= 0) return;
    final double sampleMs = rtt.inMicroseconds / 1000.0;
    final double? previous = _ewmaRttMs;
    _ewmaRttMs = previous == null ? sampleMs : (_alpha * sampleMs) + ((1 - _alpha) * previous);
  }

  @visibleForTesting
  void reset() {
    _ewmaBytesPerSec = null;
    _ewmaRttMs = null;
    _offline = false;
  }
}
