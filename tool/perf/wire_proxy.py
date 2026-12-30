#!/usr/bin/env python3
"""Lightweight HTTP/CONNECT throttling and wire-byte accounting proxy (pure Python 3 stdlib).

Supports network profiles (`wifi`, `slow3g`, `offline`), mid-transfer connection drops
(`--drop-after-kb`), and per-host/path NDJSON wire-byte accounting compatible with
`tool/perf/wire_report.py`.
"""

from __future__ import annotations

import argparse
import dataclasses
import datetime
import json
import select
import signal
import socket
import socketserver
import struct
import sys
import threading
import time
import urllib.parse
from typing import Callable, Dict, List, Optional, Tuple


@dataclasses.dataclass(frozen=True)
class NetworkProfile:
    name: str
    bandwidth_kbps: Optional[float]  # None means unlimited
    rtt_ms: int
    offline: bool = False

    @property
    def bytes_per_second(self) -> Optional[float]:
        if self.offline:
            return 0.0
        if self.bandwidth_kbps is None or self.bandwidth_kbps <= 0:
            return None
        return (self.bandwidth_kbps * 1000.0) / 8.0


PROFILES: Dict[str, NetworkProfile] = {
    "wifi": NetworkProfile(name="wifi", bandwidth_kbps=None, rtt_ms=0, offline=False),
    "slow3g": NetworkProfile(name="slow3g", bandwidth_kbps=50.0, rtt_ms=1000, offline=False),
    "offline": NetworkProfile(name="offline", bandwidth_kbps=0.0, rtt_ms=0, offline=True),
}


def resolve_profile(
    profile_name: str,
    *,
    bandwidth_kbps: Optional[float] = None,
    rtt_ms: Optional[int] = None,
) -> NetworkProfile:
    key = profile_name.strip().lower()
    if key not in PROFILES:
        valid = ", ".join(sorted(PROFILES.keys()))
        raise ValueError(f"Unknown profile {profile_name!r}. Choose from: {valid}")
    base = PROFILES[key]
    return NetworkProfile(
        name=base.name,
        bandwidth_kbps=base.bandwidth_kbps if bandwidth_kbps is None else bandwidth_kbps,
        rtt_ms=base.rtt_ms if rtt_ms is None else max(0, rtt_ms),
        offline=base.offline,
    )


def classify_request(host: str, path: str) -> str:
    """Classifies host + path into the same 9 wire-byte categories used by WireByteProbe."""
    norm_host = (host or "").split(":", 1)[0].strip().lower()
    norm_path = (path or "").split("?", 1)[0].strip().lower()
    segments = [seg for seg in norm_path.split("/") if seg]
    last_segment = segments[-1] if segments else ""

    if (norm_host == "prismwalls.com" or norm_host.endswith(".prismwalls.com")) and (
        norm_path.startswith("/api/links") or norm_path.startswith("/l/")
    ):
        return "short_link"

    if (
        norm_host == "th.wallhaven.cc"
        or last_segment.startswith("thumb_")
        or last_segment.startswith("thumb-")
        or "thumb" in segments
        or "thumbs" in segments
    ):
        return "thumb"

    if (
        norm_path == "/wallpaperpreview"
        or norm_path.startswith("/wallpaperpreview/")
        or "preview" in segments
        or "previews" in segments
        or last_segment.startswith("preview_")
        or last_segment.startswith("preview-")
        or norm_host.endswith(".r2.dev")
    ):
        return "preview"

    if (
        ((norm_host == "prismwalls.com" or norm_host.endswith(".prismwalls.com")) and norm_path.startswith("/api/ai"))
        or norm_host in ("fal.run", "fal.ai", "generativelanguage.googleapis.com")
        or norm_host.endswith(".fal.run")
        or norm_host.endswith(".fal.ai")
    ):
        return "ai_api"

    if norm_host == "wallhaven.cc" or norm_host.endswith(".wallhaven.cc"):
        return "wallhaven"

    if norm_host == "pexels.com" or norm_host.endswith(".pexels.com"):
        return "pexels"

    if norm_host.endswith(".cloudfunctions.net") or norm_host.endswith(".a.run.app"):
        return "callable"

    image_exts = (".jpg", ".jpeg", ".png", ".webp", ".avif", ".heic", ".img")
    if (
        norm_host == "raw.githubusercontent.com"
        or norm_host.endswith(".r2.cloudflarestorage.com")
        or norm_host == "firebasestorage.googleapis.com"
        or "full" in segments
        or "original" in segments
        or "originals" in segments
        or last_segment.endswith(image_exts)
    ):
        return "full"

    return "other"


class BandwidthThrottler:
    """Rate limiter that enforces bandwidth_kbps and RTT latency using monotonic time."""

    def __init__(
        self,
        profile: NetworkProfile,
        *,
        clock: Callable[[], float] = time.monotonic,
        sleeper: Callable[[float], None] = time.sleep,
    ) -> None:
        self._profile = profile
        self._clock = clock
        self._sleeper = sleeper
        self._lock = threading.Lock()
        self._next_available = clock()

    @property
    def profile(self) -> NetworkProfile:
        return self._profile

    def compute_transfer_delay(self, num_bytes: int) -> float:
        if num_bytes <= 0 or self._profile.offline:
            return 0.0
        rate = self._profile.bytes_per_second
        if rate is None or rate <= 0:
            return 0.0
        return num_bytes / rate

    def throttle_bytes(self, num_bytes: int) -> float:
        delay = self.compute_transfer_delay(num_bytes)
        if delay <= 0:
            return 0.0
        with self._lock:
            now = self._clock()
            start = max(now, self._next_available)
            finish = start + delay
            self._next_available = finish
            wait_seconds = finish - now
        if wait_seconds > 0:
            self._sleeper(wait_seconds)
        return max(0.0, wait_seconds)

    def apply_rtt(self) -> float:
        if self._profile.offline or self._profile.rtt_ms <= 0:
            return 0.0
        delay = self._profile.rtt_ms / 1000.0
        self._sleeper(delay)
        return delay


@dataclasses.dataclass
class WireProxyConfig:
    host: str = "127.0.0.1"
    port: int = 8899
    profile: NetworkProfile = dataclasses.field(default_factory=lambda: PROFILES["wifi"])
    drop_after_bytes: Optional[int] = None
    drop_max: Optional[int] = None
    output_path: Optional[str] = None
    upstream_timeout: float = 30.0


class WireAccountingLog:
    """Thread-safe NDJSON recorder for per-request and summary wire-byte totals."""

    def __init__(self, output_path: Optional[str] = None, profile_name: str = "wifi") -> None:
        self._output_path = output_path
        self._profile_name = profile_name
        self._lock = threading.Lock()
        self._events: List[Dict[str, object]] = []
        self._categories: Dict[str, Dict[str, int]] = {}
        self._file = open(output_path, "a", encoding="utf-8") if output_path else None

    def record(
        self,
        *,
        host: str,
        path: str,
        method: str,
        tx_bytes: int,
        rx_bytes: int,
        status: int,
        elapsed_ms: int,
        dropped: bool = False,
    ) -> Dict[str, object]:
        category = classify_request(host, path)
        safe_tx = max(0, int(tx_bytes))
        safe_rx = max(0, int(rx_bytes))
        cache_hit = status == 304
        event: Dict[str, object] = {
            "kind": "wire_request",
            "ts": datetime.datetime.now(datetime.timezone.utc).isoformat(),
            "category": category,
            "host": host,
            "path": path,
            "method": method,
            "status": status,
            "tx_bytes": safe_tx,
            "rx_bytes": safe_rx,
            "elapsed_ms": max(0, int(elapsed_ms)),
            "cache_hit": cache_hit,
            "dropped": dropped,
            "profile": self._profile_name,
        }
        with self._lock:
            self._events.append(event)
            bucket = self._categories.setdefault(
                category,
                {
                    "tx_bytes": 0,
                    "rx_bytes": 0,
                    "total_bytes": 0,
                    "requests": 0,
                    "cache_hits": 0,
                    "cache_misses": 0,
                    "dropped": 0,
                },
            )
            bucket["tx_bytes"] += safe_tx
            bucket["rx_bytes"] += safe_rx
            bucket["total_bytes"] += safe_tx + safe_rx
            bucket["requests"] += 1
            if cache_hit:
                bucket["cache_hits"] += 1
            if dropped:
                bucket["dropped"] += 1
            if self._file is not None:
                self._file.write(json.dumps(event, sort_keys=True) + "\n")
                self._file.flush()
        return event

    def summary(self) -> Dict[str, object]:
        with self._lock:
            tx_total = sum(b["tx_bytes"] for b in self._categories.values())
            rx_total = sum(b["rx_bytes"] for b in self._categories.values())
            req_total = sum(b["requests"] for b in self._categories.values())
            hit_total = sum(b["cache_hits"] for b in self._categories.values())
            miss_total = sum(b["cache_misses"] for b in self._categories.values())
            return {
                "kind": "wire_summary",
                "phase": "proxy_total",
                "profile": self._profile_name,
                "ts": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "tx_bytes": tx_total,
                "rx_bytes": rx_total,
                "total_bytes": tx_total + rx_total,
                "requests": req_total,
                "cache_hits": hit_total,
                "cache_misses": miss_total,
                "categories": {k: dict(v) for k, v in sorted(self._categories.items())},
            }

    @property
    def events(self) -> List[Dict[str, object]]:
        with self._lock:
            return list(self._events)

    def write_summary_and_close(self) -> Dict[str, object]:
        summary_doc = self.summary()
        with self._lock:
            if self._file is not None:
                self._file.write(json.dumps(summary_doc, sort_keys=True) + "\n")
                self._file.flush()
                self._file.close()
                self._file = None
        return summary_doc


def _read_http_head(sock: socket.socket, max_bytes: int = 65536) -> Tuple[bytes, bytes]:
    """Reads until `\\r\\n\\r\\n`, returning `(header_bytes, leftover_body_bytes)`."""
    buf = bytearray()
    while True:
        marker = buf.find(b"\r\n\r\n")
        if marker != -1:
            end = marker + 4
            return bytes(buf[:end]), bytes(buf[end:])
        if len(buf) >= max_bytes:
            return bytes(buf), b""
        chunk = sock.recv(4096)
        if not chunk:
            return bytes(buf), b""
        buf.extend(chunk)


def _parse_headers(header_block: bytes) -> Tuple[str, Dict[str, str]]:
    text = header_block.decode("iso-8859-1", errors="replace")
    lines = text.split("\r\n")
    first_line = lines[0] if lines else ""
    headers: Dict[str, str] = {}
    for line in lines[1:]:
        if not line or ":" not in line:
            continue
        name, value = line.split(":", 1)
        headers[name.strip().lower()] = value.strip()
    return first_line, headers


def _reset_socket(sock: socket.socket) -> None:
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    except OSError:
        pass
    try:
        sock.close()
    except OSError:
        pass


def _parse_host_port(authority: str, default_port: int) -> Tuple[str, int]:
    authority = authority.strip()
    if authority.startswith("["):
        end_bracket = authority.find("]")
        host = authority[1:end_bracket]
        rest = authority[end_bracket + 1 :]
        if rest.startswith(":"):
            return host, int(rest[1:])
        return host, default_port
    if ":" in authority:
        host, port_str = authority.rsplit(":", 1)
        return host, int(port_str)
    return authority, default_port


class _WireProxyHandler(socketserver.BaseRequestHandler):
    server: "WireProxyServer"

    def handle(self) -> None:
        client: socket.socket = self.request
        client.settimeout(self.server.config.upstream_timeout)
        profile = self.server.config.profile

        if profile.offline:
            self.server.accounting.record(
                host="offline",
                path="",
                method="OFFLINE",
                tx_bytes=0,
                rx_bytes=0,
                status=0,
                elapsed_ms=0,
                dropped=True,
            )
            _reset_socket(client)
            return

        started = time.monotonic()
        head, leftover = _read_http_head(client)
        if not head:
            return

        request_line, headers = _parse_headers(head)
        parts = request_line.split(" ")
        if len(parts) < 3:
            return
        method, target, version = parts[0], parts[1], parts[2]

        if method.upper() == "CONNECT":
            self._handle_connect(client, target, started)
        else:
            self._handle_http(client, method, target, version, head, headers, leftover, started)

    def _should_enforce_drop(self) -> bool:
        return self.server.config.drop_after_bytes is not None and self.server.can_drop_more()

    def _handle_connect(self, client: socket.socket, target: str, started: float) -> None:
        host, port = _parse_host_port(target, 443)
        throttler = BandwidthThrottler(self.server.config.profile)
        throttler.apply_rtt()

        try:
            upstream = socket.create_connection((host, port), timeout=self.server.config.upstream_timeout)
        except OSError:
            try:
                client.sendall(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n")
            except OSError:
                pass
            self.server.accounting.record(
                host=host,
                path="",
                method="CONNECT",
                tx_bytes=0,
                rx_bytes=0,
                status=502,
                elapsed_ms=int((time.monotonic() - started) * 1000),
                dropped=True,
            )
            return

        tx_bytes = 0
        rx_bytes = 0
        dropped = False
        enforce_drop = self._should_enforce_drop()
        drop_limit = self.server.config.drop_after_bytes if enforce_drop else None

        try:
            client.sendall(b"HTTP/1.1 200 Connection Established\r\n\r\n")
            sockets = [client, upstream]
            while True:
                readable, _, exceptional = select.select(sockets, [], sockets, 1.0)
                if exceptional:
                    break
                for sock in readable:
                    chunk_size = 4096
                    if sock is upstream and drop_limit is not None:
                        remaining = drop_limit - rx_bytes
                        if remaining <= 0:
                            dropped = True
                            self.server.record_drop()
                            _reset_socket(client)
                            _reset_socket(upstream)
                            return
                        chunk_size = min(chunk_size, remaining)
                    data = sock.recv(chunk_size)
                    if not data:
                        return
                    throttler.throttle_bytes(len(data))
                    if sock is client:
                        upstream.sendall(data)
                        tx_bytes += len(data)
                    else:
                        client.sendall(data)
                        rx_bytes += len(data)
                        if drop_limit is not None and rx_bytes >= drop_limit:
                            dropped = True
                            self.server.record_drop()
                            _reset_socket(client)
                            _reset_socket(upstream)
                            return
        except OSError:
            pass
        finally:
            try:
                upstream.close()
            except OSError:
                pass
            self.server.accounting.record(
                host=host,
                path="",
                method="CONNECT",
                tx_bytes=tx_bytes,
                rx_bytes=rx_bytes,
                status=200,
                elapsed_ms=int((time.monotonic() - started) * 1000),
                dropped=dropped,
            )

    def _handle_http(
        self,
        client: socket.socket,
        method: str,
        target: str,
        version: str,
        raw_head: bytes,
        headers: Dict[str, str],
        leftover: bytes,
        started: float,
    ) -> None:
        parsed = urllib.parse.urlsplit(target)
        if parsed.scheme and parsed.netloc:
            host, port = _parse_host_port(parsed.netloc, 443 if parsed.scheme == "https" else 80)
            path = parsed.path or "/"
            if parsed.query:
                path = f"{path}?{parsed.query}"
        else:
            host_header = headers.get("host", "")
            if not host_header:
                return
            host, port = _parse_host_port(host_header, 80)
            path = target or "/"

        # Rewrite request line to origin-form and force Connection: close for clean framing.
        raw_lines = raw_head.decode("iso-8859-1", errors="replace").split("\r\n")
        rewritten_headers = [f"{method} {path} {version}"]
        for line in raw_lines[1:]:
            if not line:
                continue
            lower = line.lower()
            if lower.startswith("proxy-connection:") or lower.startswith("connection:"):
                continue
            rewritten_headers.append(line)
        rewritten_headers.append("Connection: close")
        upstream_head = ("\r\n".join(rewritten_headers) + "\r\n\r\n").encode("iso-8859-1")

        content_length = int(headers.get("content-length", "0") or "0")
        body = bytearray(leftover)
        while len(body) < content_length:
            chunk = client.recv(min(4096, content_length - len(body)))
            if not chunk:
                break
            body.extend(chunk)

        throttler = BandwidthThrottler(self.server.config.profile)
        throttler.apply_rtt()

        tx_payload = upstream_head + bytes(body)
        tx_bytes = len(tx_payload)
        rx_bytes = 0
        status_code = 0
        dropped = False
        enforce_drop = self._should_enforce_drop()
        drop_limit = self.server.config.drop_after_bytes if enforce_drop else None

        try:
            upstream = socket.create_connection((host, port), timeout=self.server.config.upstream_timeout)
        except OSError:
            try:
                client.sendall(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n")
            except OSError:
                pass
            self.server.accounting.record(
                host=host,
                path=parsed.path or path,
                method=method,
                tx_bytes=tx_bytes,
                rx_bytes=0,
                status=502,
                elapsed_ms=int((time.monotonic() - started) * 1000),
                dropped=True,
            )
            return

        try:
            # Send request to upstream in throttled chunks.
            offset = 0
            while offset < len(tx_payload):
                part = tx_payload[offset : offset + 4096]
                throttler.throttle_bytes(len(part))
                upstream.sendall(part)
                offset += len(part)

            # Read response headers first to parse status code.
            resp_head, resp_leftover = _read_http_head(upstream)
            if resp_head:
                status_line, _ = _parse_headers(resp_head)
                status_parts = status_line.split(" ")
                if len(status_parts) >= 2 and status_parts[1].isdigit():
                    status_code = int(status_parts[1])

            pending_chunks = [c for c in (resp_head, resp_leftover) if c]
            while True:
                if pending_chunks:
                    chunk = pending_chunks.pop(0)
                else:
                    read_size = 4096
                    if drop_limit is not None:
                        remaining = drop_limit - rx_bytes
                        if remaining <= 0:
                            dropped = True
                            self.server.record_drop()
                            _reset_socket(client)
                            _reset_socket(upstream)
                            return
                        read_size = min(read_size, remaining)
                    chunk = upstream.recv(read_size)
                    if not chunk:
                        break

                if drop_limit is not None and rx_bytes + len(chunk) >= drop_limit:
                    allowed = max(0, drop_limit - rx_bytes)
                    if allowed > 0:
                        part = chunk[:allowed]
                        throttler.throttle_bytes(len(part))
                        client.sendall(part)
                        rx_bytes += len(part)
                    dropped = True
                    self.server.record_drop()
                    _reset_socket(client)
                    _reset_socket(upstream)
                    return

                throttler.throttle_bytes(len(chunk))
                client.sendall(chunk)
                rx_bytes += len(chunk)
        except OSError:
            pass
        finally:
            try:
                upstream.close()
            except OSError:
                pass
            self.server.accounting.record(
                host=host,
                path=parsed.path or path,
                method=method,
                tx_bytes=tx_bytes,
                rx_bytes=rx_bytes,
                status=status_code,
                elapsed_ms=int((time.monotonic() - started) * 1000),
                dropped=dropped,
            )


class WireProxyServer(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True

    def __init__(self, config: WireProxyConfig) -> None:
        self.config = config
        self.accounting = WireAccountingLog(output_path=config.output_path, profile_name=config.profile.name)
        self._drop_lock = threading.Lock()
        self._drops_triggered = 0
        super().__init__((config.host, config.port), _WireProxyHandler)

    def can_drop_more(self) -> bool:
        if self.config.drop_max is None:
            return True
        with self._drop_lock:
            return self._drops_triggered < self.config.drop_max

    def record_drop(self) -> int:
        with self._drop_lock:
            self._drops_triggered += 1
            return self._drops_triggered


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Local HTTP/CONNECT throttling & wire-byte accounting proxy for Prism NBR testing."
    )
    parser.add_argument("--host", default="127.0.0.1", help="Bind host (default: 127.0.0.1)")
    parser.add_argument("--port", type=int, default=8899, help="Bind port (default: 8899)")
    parser.add_argument(
        "--profile",
        choices=sorted(PROFILES.keys()),
        default="wifi",
        help="Network profile: wifi, slow3g (50 kbps, 1000 ms RTT), or offline",
    )
    parser.add_argument("--bandwidth-kbps", type=float, default=None, help="Override profile bandwidth in kbps")
    parser.add_argument("--rtt-ms", type=int, default=None, help="Override profile RTT in milliseconds")
    parser.add_argument(
        "--drop-after-kb",
        type=float,
        default=None,
        help="Drop connections mid-transfer after N KiB received (tests Range 206 resume & AI recovery)",
    )
    parser.add_argument(
        "--drop-max",
        type=int,
        default=None,
        help="Maximum number of connections to drop before allowing subsequent retries through",
    )
    parser.add_argument("-o", "--output", default=None, help="NDJSON output path for wire-byte accounting")
    return parser


def config_from_args(args: argparse.Namespace) -> WireProxyConfig:
    profile = resolve_profile(args.profile, bandwidth_kbps=args.bandwidth_kbps, rtt_ms=args.rtt_ms)
    drop_after_bytes = None if args.drop_after_kb is None else max(0, int(args.drop_after_kb * 1024))
    return WireProxyConfig(
        host=args.host,
        port=args.port,
        profile=profile,
        drop_after_bytes=drop_after_bytes,
        drop_max=args.drop_max,
        output_path=args.output,
    )


def main(argv: Optional[List[str]] = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)
    config = config_from_args(args)
    server = WireProxyServer(config)

    def _shutdown_handler(signum: int, _frame: object) -> None:
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGINT, _shutdown_handler)
    signal.signal(signal.SIGTERM, _shutdown_handler)

    bind_host, bind_port = server.server_address[:2]
    print(
        f"wire_proxy listening on {bind_host}:{bind_port} "
        f"(profile={config.profile.name}, bw_kbps={config.profile.bandwidth_kbps}, "
        f"rtt_ms={config.profile.rtt_ms}, drop_after_bytes={config.drop_after_bytes})",
        flush=True,
    )
    try:
        server.serve_forever()
    finally:
        summary = server.accounting.write_summary_and_close()
        server.server_close()
        print(json.dumps(summary, sort_keys=True), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
