"""Unit tests for tool/perf/wire_proxy.py and tool/perf/wire_report.py."""

from __future__ import annotations

import http.client
import http.server
import io
import json
import socket
import socketserver
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from typing import List

from tool.perf import wire_proxy, wire_report


class _SilentHttpHandler(http.server.BaseHTTPRequestHandler):
    payload: bytes = b"X" * 16384

    def do_GET(self) -> None:  # noqa: N802
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(self.payload)))
        self.end_headers()
        try:
            self.wfile.write(self.payload)
        except OSError:
            pass

    def log_message(self, format: str, *args: object) -> None:  # noqa: A002
        return


class _ThreadingHttpServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


class WireProxyTests(unittest.TestCase):
    def test_profile_definitions_and_overrides(self) -> None:
        wifi = wire_proxy.resolve_profile("wifi")
        self.assertIsNone(wifi.bandwidth_kbps)
        self.assertEqual(wifi.rtt_ms, 0)
        self.assertFalse(wifi.offline)

        slow3g = wire_proxy.resolve_profile("slow3g")
        self.assertEqual(slow3g.bandwidth_kbps, 50.0)
        self.assertEqual(slow3g.rtt_ms, 1000)
        self.assertEqual(slow3g.bytes_per_second, 6250.0)
        self.assertFalse(slow3g.offline)

        offline = wire_proxy.resolve_profile("offline")
        self.assertTrue(offline.offline)
        self.assertEqual(offline.bytes_per_second, 0.0)

        custom = wire_proxy.resolve_profile("slow3g", bandwidth_kbps=100.0, rtt_ms=250)
        self.assertEqual(custom.bandwidth_kbps, 100.0)
        self.assertEqual(custom.rtt_ms, 250)

        with self.assertRaises(ValueError):
            wire_proxy.resolve_profile("dialup")

    def test_bandwidth_throttler_slow3g_math(self) -> None:
        now = [100.0]
        sleeps: List[float] = []

        def fake_clock() -> float:
            return now[0]

        def fake_sleep(seconds: float) -> None:
            sleeps.append(seconds)
            now[0] += seconds

        throttler = wire_proxy.BandwidthThrottler(
            wire_proxy.PROFILES["slow3g"],
            clock=fake_clock,
            sleeper=fake_sleep,
        )

        # 1000 ms RTT -> 1.0 s sleep.
        rtt_delay = throttler.apply_rtt()
        self.assertAlmostEqual(rtt_delay, 1.0, places=6)

        # 50 kbps == 6250 bytes/sec, so 6250 bytes takes 1.0 s.
        tx_delay = throttler.throttle_bytes(6250)
        self.assertAlmostEqual(tx_delay, 1.0, places=6)
        self.assertEqual(len(sleeps), 2)

        # Wifi profile applies zero throttling.
        wifi_throttler = wire_proxy.BandwidthThrottler(
            wire_proxy.PROFILES["wifi"],
            clock=fake_clock,
            sleeper=fake_sleep,
        )
        self.assertEqual(wifi_throttler.apply_rtt(), 0.0)
        self.assertEqual(wifi_throttler.throttle_bytes(65536), 0.0)

    def test_classify_request_matches_prism_categories(self) -> None:
        self.assertEqual(
            wire_proxy.classify_request("raw.githubusercontent.com", "/Hash-Studios/Prism/main/thumb_1.jpg"),
            "thumb",
        )
        self.assertEqual(
            wire_proxy.classify_request("us-central1-prism.cloudfunctions.net", "/wallpaperPreview"),
            "preview",
        )
        self.assertEqual(wire_proxy.classify_request("prismwalls.com", "/api/ai/generate"), "ai_api")
        self.assertEqual(wire_proxy.classify_request("wallhaven.cc", "/api/v1/search"), "wallhaven")
        self.assertEqual(wire_proxy.classify_request("api.pexels.com", "/v1/curated"), "pexels")
        self.assertEqual(wire_proxy.classify_request("prismwalls.com", "/api/links/abc1234"), "short_link")
        self.assertEqual(
            wire_proxy.classify_request("us-central1-prism.cloudfunctions.net", "/recordWallpaperView"),
            "callable",
        )

    def test_proxy_http_accounting_and_drop_after_kb(self) -> None:
        upstream = _ThreadingHttpServer(("127.0.0.1", 0), _SilentHttpHandler)
        upstream_port = upstream.server_address[1]
        upstream_thread = threading.Thread(target=upstream.serve_forever, daemon=True)
        upstream_thread.start()
        self.addCleanup(upstream.shutdown)
        self.addCleanup(upstream.server_close)

        with tempfile.TemporaryDirectory() as tmpdir:
            ndjson_path = Path(tmpdir) / "proxy.ndjson"
            config = wire_proxy.WireProxyConfig(
                host="127.0.0.1",
                port=0,
                profile=wire_proxy.PROFILES["wifi"],
                drop_after_bytes=4096,
                drop_max=1,
                output_path=str(ndjson_path),
            )
            proxy = wire_proxy.WireProxyServer(config)
            proxy_port = proxy.server_address[1]
            proxy_thread = threading.Thread(target=proxy.serve_forever, daemon=True)
            proxy_thread.start()
            self.addCleanup(proxy.server_close)
            self.addCleanup(proxy.shutdown)

            opener = urllib.request.build_opener(
                urllib.request.ProxyHandler({"http": f"http://127.0.0.1:{proxy_port}"})
            )

            # First transfer drops mid-stream after 4 KiB.
            received_first = b""
            dropped_caught = False
            try:
                with opener.open(f"http://127.0.0.1:{upstream_port}/full/wall.bin", timeout=5) as resp:
                    received_first = resp.read()
            except (OSError, urllib.error.URLError, http.client.IncompleteRead):
                dropped_caught = True
            self.assertTrue(dropped_caught or len(received_first) < len(_SilentHttpHandler.payload))

            # Second transfer succeeds because drop_max=1.
            with opener.open(f"http://127.0.0.1:{upstream_port}/thumbs/thumb_ok.jpg", timeout=5) as resp:
                received_second = resp.read()
            self.assertEqual(received_second, _SilentHttpHandler.payload)

            summary = proxy.accounting.write_summary_and_close()
            self.assertEqual(summary["requests"], 2)
            self.assertGreater(summary["rx_bytes"], len(_SilentHttpHandler.payload))

            events = [json.loads(line) for line in ndjson_path.read_text(encoding="utf-8").splitlines() if line.strip()]
            req_events = [e for e in events if e["kind"] == "wire_request"]
            self.assertEqual(len(req_events), 2)
            self.assertTrue(req_events[0]["dropped"])
            self.assertLessEqual(req_events[0]["rx_bytes"], 4096)
            self.assertFalse(req_events[1]["dropped"])
            self.assertEqual(req_events[1]["category"], "thumb")

    def test_proxy_offline_profile_drops_immediately(self) -> None:
        config = wire_proxy.WireProxyConfig(
            host="127.0.0.1",
            port=0,
            profile=wire_proxy.PROFILES["offline"],
        )
        proxy = wire_proxy.WireProxyServer(config)
        proxy_port = proxy.server_address[1]
        proxy_thread = threading.Thread(target=proxy.serve_forever, daemon=True)
        proxy_thread.start()
        self.addCleanup(proxy.server_close)
        self.addCleanup(proxy.shutdown)

        reset_or_eof = False
        sock = None
        try:
            sock = socket.create_connection(("127.0.0.1", proxy_port), timeout=5)
            sock.sendall(b"GET http://example.com/ HTTP/1.1\r\nHost: example.com\r\n\r\n")
            data = sock.recv(1024)
            reset_or_eof = data == b""
        except OSError:
            reset_or_eof = True
        finally:
            if sock is not None:
                sock.close()
        self.assertTrue(reset_or_eof)


class WireReportTests(unittest.TestCase):
    def _write_ndjson(self, path: Path, records: List[dict]) -> None:
        path.write_text("\n".join(json.dumps(r) for r in records) + "\n", encoding="utf-8")

    def test_delta_calculation_and_min_reduction_gate(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            base_path = Path(tmpdir) / "baseline.ndjson"
            cand_path = Path(tmpdir) / "candidate.ndjson"

            # Baseline: 10000 RX + 2000 TX = 12000 Total (plus summary line that must not double-count!)
            self._write_ndjson(
                base_path,
                [
                    {"kind": "wire_request", "category": "thumb", "rx_bytes": 8000, "tx_bytes": 1000},
                    {"kind": "wire_callable", "category": "callable", "rx_bytes": 2000, "tx_bytes": 1000},
                    {
                        "kind": "wire_summary",
                        "rx_bytes": 10000,
                        "tx_bytes": 2000,
                        "total_bytes": 12000,
                        "requests": 2,
                    },
                ],
            )
            # Candidate: 3000 RX + 1200 TX = 4200 Total -> 65% reduction!
            self._write_ndjson(
                cand_path,
                [
                    {"kind": "wire_request", "category": "thumb", "rx_bytes": 2200, "tx_bytes": 600},
                    {"kind": "wire_callable", "category": "callable", "rx_bytes": 800, "tx_bytes": 600},
                ],
            )

            base = wire_report.load_ndjson(base_path)
            cand = wire_report.load_ndjson(cand_path)
            self.assertEqual(base.totals.total_bytes, 12000)
            self.assertEqual(cand.totals.total_bytes, 4200)

            diff = wire_report.compare_captures(base, cand, min_reduction=50.0)
            self.assertEqual(diff["summary"]["delta_total_bytes"], -7800)
            self.assertAlmostEqual(diff["summary"]["delta_total_pct"], -65.0, places=2)
            self.assertAlmostEqual(diff["summary"]["reduction_pct"], 65.0, places=2)
            self.assertTrue(diff["gate"]["passed"])

            # Markdown output contains summary table, categories, and PASS gate.
            md = wire_report.format_markdown(diff)
            self.assertIn("| RX |", md)
            self.assertIn("| TX |", md)
            self.assertIn("| Total Bytes |", md)
            self.assertIn("`thumb`", md)
            self.assertIn("`callable`", md)
            self.assertIn("PASS", md)

            # CLI exit code: 0 when min-reduction 50 is met, 1 when min-reduction 70 is NOT met.
            json_out = Path(tmpdir) / "report.json"
            rc_pass = wire_report.main(
                [str(base_path), str(cand_path), "--format", "json", "--min-reduction", "50", "-o", str(json_out)]
            )
            self.assertEqual(rc_pass, 0)
            parsed = json.loads(json_out.read_text(encoding="utf-8"))
            self.assertTrue(parsed["gate"]["passed"])

            rc_fail = wire_report.main(
                [str(base_path), str(cand_path), "--format", "json", "--min-reduction", "70", "-o", str(json_out)]
            )
            self.assertEqual(rc_fail, 1)
            parsed_fail = json.loads(json_out.read_text(encoding="utf-8"))
            self.assertFalse(parsed_fail["gate"]["passed"])

    def test_parses_summary_only_and_log_prefixed_ndjson(self) -> None:
        lines = [
            'I/flutter: PRISM_WIRE {"kind": "wire_summary", "rx_bytes": 500, "tx_bytes": 100, "requests": 3, '
            '"categories": {"preview": {"rx_bytes": 500, "tx_bytes": 100, "requests": 3}}}',
        ]
        capture = wire_report.parse_ndjson_lines(io.StringIO("\n".join(lines)))
        self.assertEqual(capture.totals.rx_bytes, 500)
        self.assertEqual(capture.totals.tx_bytes, 100)
        self.assertEqual(capture.totals.total_bytes, 600)
        self.assertEqual(capture.categories["preview"].requests, 3)


if __name__ == "__main__":
    unittest.main()
