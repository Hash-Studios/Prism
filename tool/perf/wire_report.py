#!/usr/bin/env python3
"""Compare baseline vs candidate wire-byte NDJSON captures (pure Python 3 stdlib).

Usage:
    python3 tool/perf/wire_report.py baseline.ndjson candidate.ndjson
    python3 tool/perf/wire_report.py baseline.ndjson candidate.ndjson --format json --min-reduction 50
"""

from __future__ import annotations

import argparse
import dataclasses
import json
import sys
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Tuple

KNOWN_CATEGORIES: Tuple[str, ...] = (
    "thumb",
    "preview",
    "full",
    "ai_api",
    "wallhaven",
    "pexels",
    "short_link",
    "callable",
    "other",
)


@dataclasses.dataclass
class BucketTotals:
    rx_bytes: int = 0
    tx_bytes: int = 0
    requests: int = 0
    cache_hits: int = 0
    cache_misses: int = 0

    @property
    def total_bytes(self) -> int:
        return self.rx_bytes + self.tx_bytes

    def add(
        self,
        *,
        rx_bytes: int = 0,
        tx_bytes: int = 0,
        requests: int = 0,
        cache_hits: int = 0,
        cache_misses: int = 0,
    ) -> None:
        self.rx_bytes += max(0, int(rx_bytes))
        self.tx_bytes += max(0, int(tx_bytes))
        self.requests += max(0, int(requests))
        self.cache_hits += max(0, int(cache_hits))
        self.cache_misses += max(0, int(cache_misses))

    def to_dict(self) -> Dict[str, int]:
        return {
            "rx_bytes": self.rx_bytes,
            "tx_bytes": self.tx_bytes,
            "total_bytes": self.total_bytes,
            "requests": self.requests,
            "cache_hits": self.cache_hits,
            "cache_misses": self.cache_misses,
        }


@dataclasses.dataclass
class WireCapture:
    totals: BucketTotals
    categories: Dict[str, BucketTotals]


def _extract_json_object(line: str) -> Optional[Dict[str, object]]:
    stripped = line.strip()
    if not stripped:
        return None
    for prefix in ("PRISM_WIRE ", "PRISM_PERF "):
        if prefix in stripped:
            stripped = stripped.split(prefix, 1)[1].strip()
            break
    if not stripped.startswith("{"):
        return None
    try:
        parsed = json.loads(stripped)
    except json.JSONDecodeError:
        return None
    return parsed if isinstance(parsed, dict) else None


def parse_ndjson_lines(lines: Iterable[str]) -> WireCapture:
    """Aggregates NDJSON lines from WireByteProbe or wire_proxy.py without double-counting summaries."""
    event_categories: Dict[str, BucketTotals] = {}
    event_count = 0
    latest_summary: Optional[Dict[str, object]] = None

    for line in lines:
        obj = _extract_json_object(line)
        if obj is None:
            continue
        kind = str(obj.get("kind", "")).strip().lower()
        if kind in ("wire_request", "wire_callable", "wire_socket"):
            event_count += 1
            cat = str(obj.get("category") or ("callable" if kind == "wire_callable" else "other"))
            bucket = event_categories.setdefault(cat, BucketTotals())
            bucket.add(
                rx_bytes=int(obj.get("rx_bytes") or 0),
                tx_bytes=int(obj.get("tx_bytes") or 0),
                requests=0 if kind == "wire_socket" else 1,
                cache_hits=1 if obj.get("cache_hit") else 0,
                cache_misses=1 if obj.get("cache_miss") else 0,
            )
        elif kind == "wire_summary":
            latest_summary = obj

    categories: Dict[str, BucketTotals] = {}
    if event_count > 0:
        categories = event_categories
    elif latest_summary is not None:
        raw_cats = latest_summary.get("categories")
        if isinstance(raw_cats, dict):
            for cat, values in raw_cats.items():
                if not isinstance(values, dict):
                    continue
                bucket = BucketTotals()
                bucket.add(
                    rx_bytes=int(values.get("rx_bytes") or 0),
                    tx_bytes=int(values.get("tx_bytes") or 0),
                    requests=int(values.get("requests") or 0),
                    cache_hits=int(values.get("cache_hits") or 0),
                    cache_misses=int(values.get("cache_misses") or 0),
                )
                categories[str(cat)] = bucket
        if not categories:
            bucket = BucketTotals()
            bucket.add(
                rx_bytes=int(latest_summary.get("rx_bytes") or 0),
                tx_bytes=int(latest_summary.get("tx_bytes") or 0),
                requests=int(latest_summary.get("requests") or 0),
                cache_hits=int(latest_summary.get("cache_hits") or 0),
                cache_misses=int(latest_summary.get("cache_misses") or 0),
            )
            categories["other"] = bucket

    totals = BucketTotals()
    for bucket in categories.values():
        totals.add(
            rx_bytes=bucket.rx_bytes,
            tx_bytes=bucket.tx_bytes,
            requests=bucket.requests,
            cache_hits=bucket.cache_hits,
            cache_misses=bucket.cache_misses,
        )
    return WireCapture(totals=totals, categories=categories)


def load_ndjson(path: str | Path) -> WireCapture:
    with open(path, "r", encoding="utf-8") as handle:
        return parse_ndjson_lines(handle)


def compute_delta_pct(baseline: int, candidate: int) -> Optional[float]:
    if baseline == 0:
        return 0.0 if candidate == 0 else None
    return ((candidate - baseline) / baseline) * 100.0


def compare_captures(
    baseline: WireCapture,
    candidate: WireCapture,
    *,
    min_reduction: Optional[float] = None,
) -> Dict[str, object]:
    ordered_cats: List[str] = []
    for cat in KNOWN_CATEGORIES:
        if cat in baseline.categories or cat in candidate.categories:
            ordered_cats.append(cat)
    for cat in sorted(set(baseline.categories.keys()) | set(candidate.categories.keys())):
        if cat not in ordered_cats:
            ordered_cats.append(cat)

    category_rows: List[Dict[str, object]] = []
    for cat in ordered_cats:
        base_b = baseline.categories.get(cat, BucketTotals())
        cand_b = candidate.categories.get(cat, BucketTotals())
        delta_bytes = cand_b.total_bytes - base_b.total_bytes
        delta_pct = compute_delta_pct(base_b.total_bytes, cand_b.total_bytes)
        category_rows.append(
            {
                "category": cat,
                "baseline": base_b.to_dict(),
                "candidate": cand_b.to_dict(),
                "delta_rx_bytes": cand_b.rx_bytes - base_b.rx_bytes,
                "delta_tx_bytes": cand_b.tx_bytes - base_b.tx_bytes,
                "delta_total_bytes": delta_bytes,
                "delta_pct": None if delta_pct is None else round(delta_pct, 2),
            }
        )

    rx_delta_pct = compute_delta_pct(baseline.totals.rx_bytes, candidate.totals.rx_bytes)
    tx_delta_pct = compute_delta_pct(baseline.totals.tx_bytes, candidate.totals.tx_bytes)
    total_delta_pct = compute_delta_pct(baseline.totals.total_bytes, candidate.totals.total_bytes)
    reduction_pct = None if total_delta_pct is None else round(-total_delta_pct, 2)

    gate_passed: Optional[bool] = None
    if min_reduction is not None:
        gate_passed = reduction_pct is not None and reduction_pct >= min_reduction

    return {
        "summary": {
            "baseline": baseline.totals.to_dict(),
            "candidate": candidate.totals.to_dict(),
            "delta_rx_bytes": candidate.totals.rx_bytes - baseline.totals.rx_bytes,
            "delta_tx_bytes": candidate.totals.tx_bytes - baseline.totals.tx_bytes,
            "delta_total_bytes": candidate.totals.total_bytes - baseline.totals.total_bytes,
            "delta_rx_pct": None if rx_delta_pct is None else round(rx_delta_pct, 2),
            "delta_tx_pct": None if tx_delta_pct is None else round(tx_delta_pct, 2),
            "delta_total_pct": None if total_delta_pct is None else round(total_delta_pct, 2),
            "reduction_pct": reduction_pct,
        },
        "categories": category_rows,
        "gate": {
            "min_reduction_pct": min_reduction,
            "passed": gate_passed,
        },
    }


def _fmt_bytes(num_bytes: int) -> str:
    sign = "-" if num_bytes < 0 else ""
    value = abs(num_bytes)
    if value >= 1024 * 1024:
        return f"{sign}{value / (1024 * 1024):.2f} MiB ({num_bytes:,} B)"
    if value >= 1024:
        return f"{sign}{value / 1024:.2f} KiB ({num_bytes:,} B)"
    return f"{num_bytes:,} B"


def _fmt_pct(pct: Optional[float]) -> str:
    if pct is None:
        return "N/A"
    return f"{pct:+.2f}%"


def format_markdown(report: Dict[str, object]) -> str:
    summary = report["summary"]
    assert isinstance(summary, dict)
    base = summary["baseline"]
    cand = summary["candidate"]
    assert isinstance(base, dict) and isinstance(cand, dict)

    lines: List[str] = [
        "## Wire-Byte Diff Report",
        "",
        "### Totals",
        "",
        "| Metric | Baseline | Candidate | Delta | Delta % |",
        "| --- | ---: | ---: | ---: | ---: |",
        f"| RX | {_fmt_bytes(base['rx_bytes'])} | {_fmt_bytes(cand['rx_bytes'])} | "
        f"{_fmt_bytes(summary['delta_rx_bytes'])} | {_fmt_pct(summary['delta_rx_pct'])} |",
        f"| TX | {_fmt_bytes(base['tx_bytes'])} | {_fmt_bytes(cand['tx_bytes'])} | "
        f"{_fmt_bytes(summary['delta_tx_bytes'])} | {_fmt_pct(summary['delta_tx_pct'])} |",
        f"| Total Bytes | {_fmt_bytes(base['total_bytes'])} | {_fmt_bytes(cand['total_bytes'])} | "
        f"{_fmt_bytes(summary['delta_total_bytes'])} | {_fmt_pct(summary['delta_total_pct'])} |",
        f"| Requests | {base['requests']:,} | {cand['requests']:,} | "
        f"{cand['requests'] - base['requests']:+,} | {_fmt_pct(compute_delta_pct(base['requests'], cand['requests']))} |",
        "",
        "### Category Breakdown",
        "",
        "| Category | Baseline RX | Baseline TX | Baseline Total | Candidate RX | Candidate TX | Candidate Total | Delta % |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]

    categories = report["categories"]
    assert isinstance(categories, list)
    for row in categories:
        b = row["baseline"]
        c = row["candidate"]
        lines.append(
            f"| `{row['category']}` | {b['rx_bytes']:,} | {b['tx_bytes']:,} | {b['total_bytes']:,} | "
            f"{c['rx_bytes']:,} | {c['tx_bytes']:,} | {c['total_bytes']:,} | {_fmt_pct(row['delta_pct'])} |"
        )

    gate = report["gate"]
    assert isinstance(gate, dict)
    if gate["min_reduction_pct"] is not None:
        status = "PASS" if gate["passed"] else "FAIL"
        actual = summary["reduction_pct"]
        actual_str = "N/A" if actual is None else f"{actual:.2f}%"
        lines.extend(
            [
                "",
                f"**Reduction Gate ({status}):** required >= {gate['min_reduction_pct']:.2f}%, actual {actual_str}",
            ]
        )

    return "\n".join(lines) + "\n"


def format_json(report: Dict[str, object]) -> str:
    return json.dumps(report, indent=2, sort_keys=True) + "\n"


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Compare baseline and candidate wire-byte NDJSON files and report byte deltas."
    )
    parser.add_argument("baseline", help="Path to baseline.ndjson")
    parser.add_argument("candidate", help="Path to candidate.ndjson")
    parser.add_argument(
        "--format",
        choices=("markdown", "json"),
        default="markdown",
        help="Output format (default: markdown)",
    )
    parser.add_argument(
        "--min-reduction",
        type=float,
        default=None,
        help="Require at least this percentage reduction in Total Bytes (non-zero exit if unmet)",
    )
    parser.add_argument("-o", "--output", default=None, help="Write report to a file instead of stdout")
    return parser


def main(argv: Optional[List[str]] = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)
    baseline = load_ndjson(args.baseline)
    candidate = load_ndjson(args.candidate)
    report = compare_captures(baseline, candidate, min_reduction=args.min_reduction)
    rendered = format_json(report) if args.format == "json" else format_markdown(report)

    if args.output:
        Path(args.output).write_text(rendered, encoding="utf-8")
    else:
        sys.stdout.write(rendered)

    gate = report["gate"]
    assert isinstance(gate, dict)
    if gate["passed"] is False:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
