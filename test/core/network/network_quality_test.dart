import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/network/network_quality.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  tearDown(() async {
    NetworkQualityMonitor.instance.reset();
    PrismHttpClient.resetForTesting();
    await getIt.reset();
  });

  group('NetworkQualityMonitor', () {
    test('defaults to normal before any transfer samples arrive', () {
      final NetworkQualityMonitor monitor = NetworkQualityMonitor();
      expect(monitor.current, NetworkQuality.normal);
      expect(monitor.estimatedBytesPerSec, isNull);
      expect(monitor.estimatedRttMs, isNull);
    });

    test('classifies slow 3G throughput as constrained and recovers via EWMA on fast transfers', () {
      final NetworkQualityMonitor monitor = NetworkQualityMonitor(alpha: 0.5);

      // 50 KB in 1s -> 50 KB/s (< 128 KB/s threshold) -> constrained.
      monitor.recordTransfer(bytes: 50 * 1024, elapsed: const Duration(seconds: 1));
      expect(monitor.current, NetworkQuality.constrained);
      expect(monitor.estimatedBytesPerSec, closeTo(50 * 1024, 1));

      // 1 MB in 1s -> EWMA becomes 0.5*1024KB + 0.5*50KB = 537 KB/s -> normal.
      monitor.recordTransfer(bytes: 1024 * 1024, elapsed: const Duration(seconds: 1));
      expect(monitor.current, NetworkQuality.normal);
      expect(monitor.estimatedBytesPerSec, closeTo(537 * 1024, 1));
    });

    test('classifies high RTT as constrained even when payload is too small for throughput', () {
      final NetworkQualityMonitor monitor = NetworkQualityMonitor();

      monitor.recordTransfer(
        bytes: 512,
        elapsed: const Duration(milliseconds: 950),
        rtt: const Duration(milliseconds: 950),
      );
      expect(monitor.estimatedBytesPerSec, isNull);
      expect(monitor.estimatedRttMs, closeTo(950, 0.1));
      expect(monitor.current, NetworkQuality.constrained);

      // Fast responses pull EWMA RTT back below 800 ms.
      for (int i = 0; i < 4; i++) {
        monitor.recordRtt(const Duration(milliseconds: 100));
      }
      expect(monitor.current, NetworkQuality.normal);
    });

    test('reportOffline overrides EWMA until reportOnline or a real transfer succeeds', () {
      final NetworkQualityMonitor monitor = NetworkQualityMonitor();
      monitor.recordTransfer(bytes: 512 * 1024, elapsed: const Duration(milliseconds: 500));
      expect(monitor.current, NetworkQuality.normal);

      monitor.reportOffline();
      expect(monitor.current, NetworkQuality.offline);

      monitor.reportOnline();
      expect(monitor.current, NetworkQuality.normal);

      monitor.reportOffline();
      monitor.recordRtt(const Duration(milliseconds: 120));
      expect(monitor.current, NetworkQuality.normal);
    });

    test(
      'PrismHttpClient.instance passively refreshes NetworkQualityMonitor and ConnectivityService online state',
      () async {
        int probes = 0;
        final InternetConnectivityService connectivity = InternetConnectivityService.forTesting(
          observeLifecycle: false,
          httpClient: MockClient((_) async {
            probes++;
            return http.Response('', 200);
          }),
        );
        addTearDown(connectivity.dispose);
        getIt.registerSingleton<ConnectivityService>(connectivity);
        connectivity.reportOffline();
        expect(connectivity.isKnownOffline, isTrue);

        PrismHttpClient.clientForTesting = MockClient(
          (_) async => http.Response.bytes(List<int>.filled(8192, 0xAB), 200),
        );

        final http.Response response = await PrismHttpClient.instance.get(Uri.https('example.test', '/data'));
        expect(response.statusCode, 200);
        expect(connectivity.isKnownOffline, isFalse);
        expect(await connectivity.hasConnection(), isTrue);
        expect(probes, 0, reason: 'passive online proof should skip redundant HEAD probes');
        expect(NetworkQualityMonitor.instance.estimatedBytesPerSec, isNotNull);
      },
    );
  });
}
