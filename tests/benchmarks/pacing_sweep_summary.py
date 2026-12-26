#!/usr/bin/env python3
"""Summarize an opt-in pacing sweep. Stdlib only.

Reads tests/benchmarks/out/pacing/index.jsonl (or a directory / jsonl path)
and writes summary JSON with per-cell rates, Wilson/t intervals, and paired
adaptive-on minus adaptive-off seed deltas.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import re
import statistics
import sys
from collections import defaultdict
from typing import Any


BATTLEFIELD_SCENE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "scenes", "battlefield.tscn")


def _node_props(scene_text: str, name: str, parent: str) -> list[str]:
    """Property lines of the node with exactly this name and parent path."""
    header = re.compile(r'^\[node name="%s"(?:\s[^\]]*)?\sparent="%s"(?:\s|\])' % (re.escape(name), re.escape(parent)))
    lines = scene_text.splitlines()
    for i, line in enumerate(lines):
        if not header.match(line):
            continue
        props = []
        for follow in lines[i + 1:]:
            if follow.startswith("["):
                break
            props.append(follow)
        return props
    raise ValueError("node %s under %s not found in %s" % (name, parent, BATTLEFIELD_SCENE))


def _local_z(props: list[str], label: str, missing_is_origin: bool) -> float:
    """Local z from `transform = Transform3D(...)` or `position = Vector3(...)`."""
    for line in props:
        m = re.match(r"transform\s*=\s*Transform3D\((.*)\)\s*$", line)
        if m:
            parts = [p.strip() for p in m.group(1).split(",")]
            if len(parts) != 12:
                raise ValueError("node %s has a malformed Transform3D" % label)
            return float(parts[11])
        m = re.match(r"position\s*=\s*Vector3\((.*)\)\s*$", line)
        if m:
            parts = [p.strip() for p in m.group(1).split(",")]
            if len(parts) != 3:
                raise ValueError("node %s has a malformed Vector3" % label)
            return float(parts[2])
    if missing_is_origin:
        return 0.0  # Godot omits an identity transform
    raise ValueError("node %s has neither transform nor position" % label)


def _parent_is_untransformed_in_z(props: list[str]) -> bool:
    """True if the parent adds no z offset, rotation or scale (identity basis, origin z 0)."""
    for line in props:
        m = re.match(r"transform\s*=\s*Transform3D\((.*)\)\s*$", line)
        if m:
            parts = [float(p) for p in m.group(1).split(",")]
            if len(parts) != 12 or parts[:9] != [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0] or parts[11] != 0.0:
                return False
            continue
        m = re.match(r"position\s*=\s*Vector3\((.*)\)\s*$", line)
        if m:
            parts = [p.strip() for p in m.group(1).split(",")]
            if len(parts) != 3 or float(parts[2]) != 0.0:
                return False
            continue
        if re.match(r"(rotation|rotation_degrees|scale)\s*=", line):
            return False
    return True


def _scene_node_z(scene_text: str, name: str, parent: str) -> float:
    """World z of the named node. Requires every ancestor up to the scene root to be untransformed in z."""
    z = _local_z(_node_props(scene_text, name, parent), "%s under %s" % (name, parent), missing_is_origin=False)
    path = parent
    while True:
        if path == ".":
            props = _root_props(scene_text)
            label = "scene root"
        else:
            parent_name = path.rsplit("/", 1)[-1]
            grandparent = path.rsplit("/", 1)[0] if "/" in path else "."
            props = _node_props(scene_text, parent_name, grandparent)
            label = path
        if not _parent_is_untransformed_in_z(props):
            raise ValueError("ancestor %s of %s is transformed; local z is not world z" % (label, name))
        if path == ".":
            return z
        path = path.rsplit("/", 1)[0] if "/" in path else "."


def _root_props(scene_text: str) -> list[str]:
    lines = scene_text.splitlines()
    for i, line in enumerate(lines):
        if line.startswith("[node ") and " parent=" not in line:
            props = []
            for follow in lines[i + 1:]:
                if follow.startswith("["):
                    break
                props.append(follow)
            return props
    raise ValueError("scene root not found in %s" % BATTLEFIELD_SCENE)


def _route_layout() -> tuple[list[tuple[str, float]], float, float]:
    with open(BATTLEFIELD_SCENE, encoding="utf-8") as f:
        text = f.read()
    gates = [(g.lower(), _scene_node_z(text, g, "Gates")) for g in ("Gate1", "Gate2", "Gate3")]
    return gates, _scene_node_z(text, "SafeRoom", "."), _scene_node_z(text, "Survivor", ".")


# Route layout read from scenes/battlefield.tscn, the single source of truth.
GATE_Z, SAFE_Z, START_Z = _route_layout()


def wilson_interval(successes: int, n: int, z: float = 1.96) -> tuple[float, float, float]:
    if n <= 0:
        return (float("nan"), float("nan"), float("nan"))
    p = successes / n
    z2 = z * z
    denom = 1.0 + z2 / n
    centre = (p + z2 / (2.0 * n)) / denom
    margin = (z * math.sqrt((p * (1.0 - p) + z2 / (4.0 * n)) / n)) / denom
    return (p, max(0.0, centre - margin), min(1.0, centre + margin))


def t_critical_95(df: int) -> float:
    # Two-sided 95% Student-t critical values for small df; 1.96 thereafter.
    table = {
        1: 12.706, 2: 4.303, 3: 3.182, 4: 2.776, 5: 2.571,
        6: 2.447, 7: 2.365, 8: 2.306, 9: 2.262, 10: 2.228,
        11: 2.201, 12: 2.179, 13: 2.160, 14: 2.145, 15: 2.131,
        16: 2.120, 17: 2.110, 18: 2.101, 19: 2.093, 20: 2.086,
        21: 2.080, 22: 2.074, 23: 2.069, 24: 2.064, 25: 2.060,
        26: 2.056, 27: 2.052, 28: 2.048, 29: 2.045, 30: 2.042,
        40: 2.021, 60: 2.000, 80: 1.990, 120: 1.980,
    }
    if df <= 0:
        return float("nan")
    if df in table:
        return table[df]
    if df > 120:
        return 1.96
    keys = sorted(table)
    for k in keys:
        if df < k:
            return table[k]
    return 1.96


def mean_ci(values: list[float]) -> dict[str, Any]:
    n = len(values)
    if n == 0:
        return {"n": 0, "mean": None, "median": None, "stdev": None, "se": None, "ci95": [None, None], "min": None, "max": None}
    mean = statistics.fmean(values)
    median = statistics.median(values)
    stdev = statistics.stdev(values) if n > 1 else 0.0
    se = stdev / math.sqrt(n) if n > 0 else None
    tcrit = t_critical_95(n - 1) if n > 1 else float("nan")
    half = tcrit * se if n > 1 else 0.0
    return {
        "n": n,
        "mean": mean,
        "median": median,
        "stdev": stdev,
        "se": se,
        "ci95": [mean - half, mean + half] if n > 1 else [mean, mean],
        "min": min(values),
        "max": max(values),
    }


def binom_two_sided_pvalue(k: int, n: int, p: float = 0.5) -> float:
    """Exact two-sided binomial test p-value (sum of outcomes with prob <= observed)."""
    if n <= 0:
        return float("nan")
    # Compute pmf in log space for stability.
    def log_choose(nn: int, kk: int) -> float:
        return math.lgamma(nn + 1) - math.lgamma(kk + 1) - math.lgamma(nn - kk + 1)

    logs = []
    for i in range(n + 1):
        logs.append(log_choose(n, i) + i * math.log(p) + (n - i) * math.log(1.0 - p))
    m = max(logs)
    probs = [math.exp(v - m) for v in logs]
    scale = sum(probs)
    probs = [v / scale for v in probs]
    observed = probs[k]
    return min(1.0, sum(v for v in probs if v <= observed + 1e-15))


def stall_bucket(result: dict[str, Any]) -> str:
    if result.get("safe_time", -1) is not None and float(result.get("safe_time", -1)) > 0:
        return "arrived"
    z = float(result.get("final_z", START_Z))
    if z > GATE_Z[0][1]:
        region = "before_gate1"
    elif z > GATE_Z[1][1]:
        region = "between_gate1_gate2"
    elif z > GATE_Z[2][1]:
        region = "between_gate2_gate3"
    elif z > SAFE_Z + 1.75:
        region = "after_gate3_before_safe"
    else:
        region = "at_safe_z_without_clear_flag"
    if result.get("wipe"):
        return "wipe_" + region
    if result.get("ended_downed"):
        return "downed_" + region
    return "timeout_" + region


def load_rows(path: str) -> list[dict[str, Any]]:
    if os.path.isdir(path):
        index = os.path.join(path, "index.jsonl")
        if os.path.isfile(index):
            path = index
        else:
            rows = []
            runs = os.path.join(path, "runs")
            for name in sorted(os.listdir(runs)):
                if name.endswith(".json"):
                    rows.append(json.load(open(os.path.join(runs, name), encoding="utf-8")))
            return rows
    rows = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                rows.append(json.loads(line))
    return rows


def cell_key(row: dict[str, Any]) -> tuple:
    return (row["profile"], row["adaptive"], float(row["duration"]))


def summarize_cell(rows: list[dict[str, Any]]) -> dict[str, Any]:
    ok_rows = [r for r in rows if r.get("ok") and r.get("result")]
    n = len(ok_rows)
    results = [r["result"] for r in ok_rows]
    arrived = [r for r in results if float(r.get("safe_time", -1)) > 0]
    wipes = [r for r in results if r.get("wipe")]
    downs = sum(int(r.get("downed_count", 0)) for r in results)
    hits = sum(int(r.get("hits", 0)) for r in results)
    arrive_n = len(arrived)
    wipe_n = len(wipes)
    arrive_p, arrive_lo, arrive_hi = wilson_interval(arrive_n, n)
    wipe_p, wipe_lo, wipe_hi = wilson_interval(wipe_n, n)
    stalls: dict[str, int] = defaultdict(int)
    for r in results:
        stalls[stall_bucket(r)] += 1
    safe_times = [float(r["safe_time"]) for r in arrived]
    return {
        "n": n,
        "ok": n,
        "failed": len(rows) - n,
        "arrival_count": arrive_n,
        "arrival_rate": arrive_p,
        "arrival_rate_wilson95": [arrive_lo, arrive_hi],
        "wipe_count": wipe_n,
        "wipe_rate": wipe_p,
        "wipe_rate_wilson95": [wipe_lo, wipe_hi],
        "total_downs": downs,
        "mean_downs": downs / n if n else None,
        "total_hits": hits,
        "mean_hits": hits / n if n else None,
        "safe_time_clears": mean_ci(safe_times),
        "difficulty_final": mean_ci([float(r["difficulty_final"]) for r in results]),
        "difficulty_mean": mean_ci([float(r["difficulty_mean"]) for r in results]),
        "relax_scale": mean_ci([float(r["relax_scale"]) for r in results]),
        "bleed_out_scale": mean_ci([float(r["bleed_out_scale"]) for r in results]),
        "breath_rate": mean_ci([float(r["breath_rate"]) for r in results]),
        "breath_cap": mean_ci([float(r["breath_cap"]) for r in results]),
        "wall_s": mean_ci([float(r["wall_s"]) for r in ok_rows]),
        "stall_breakdown": dict(sorted(stalls.items())),
        "hits": mean_ci([float(r["hits"]) for r in results]),
        "downs": mean_ci([float(r["downed_count"]) for r in results]),
    }


def paired_adaptive(on_rows: list[dict[str, Any]], off_rows: list[dict[str, Any]]) -> dict[str, Any]:
    on_by_seed = {int(r["seed"]): r["result"] for r in on_rows if r.get("ok") and r.get("result")}
    off_by_seed = {int(r["seed"]): r["result"] for r in off_rows if r.get("ok") and r.get("result")}
    seeds = sorted(set(on_by_seed) & set(off_by_seed))
    metrics = [
        "safe_time",
        "hits",
        "downed_count",
        "difficulty_final",
        "difficulty_mean",
        "relax_scale",
        "bleed_out_scale",
        "breath_rate",
        "breath_cap",
        "end_time",
    ]
    out: dict[str, Any] = {"n_pairs": len(seeds), "seeds": seeds}
    arrive_on = 0
    arrive_off = 0
    arrive_on_only = 0
    arrive_off_only = 0
    wipe_on = 0
    wipe_off = 0
    for seed in seeds:
        a = on_by_seed[seed]
        b = off_by_seed[seed]
        a_arr = float(a.get("safe_time", -1)) > 0
        b_arr = float(b.get("safe_time", -1)) > 0
        arrive_on += int(a_arr)
        arrive_off += int(b_arr)
        arrive_on_only += int(a_arr and not b_arr)
        arrive_off_only += int(b_arr and not a_arr)
        wipe_on += int(bool(a.get("wipe")))
        wipe_off += int(bool(b.get("wipe")))
    discordant = arrive_on_only + arrive_off_only
    sign_p = binom_two_sided_pvalue(arrive_on_only, discordant) if discordant else 1.0
    out["arrival"] = {
        "on_count": arrive_on,
        "off_count": arrive_off,
        "on_minus_off_count": arrive_on - arrive_off,
        "on_only": arrive_on_only,
        "off_only": arrive_off_only,
        "ties": len(seeds) - discordant,
        "sign_test_p": sign_p,
        "proportion_pairs_improved": (arrive_on_only / len(seeds)) if seeds else None,
        "proportion_pairs_worsened": (arrive_off_only / len(seeds)) if seeds else None,
    }
    out["wipe"] = {
        "on_count": wipe_on,
        "off_count": wipe_off,
        "on_minus_off_count": wipe_on - wipe_off,
    }
    for metric in metrics:
        deltas = []
        improved = 0  # for hits/downs, lower is better; for others, higher/faster depends
        worsened = 0
        ties = 0
        lower_better = metric in {"hits", "downed_count", "safe_time", "end_time"}
        for seed in seeds:
            a = on_by_seed[seed]
            b = off_by_seed[seed]
            # Skip safe_time pairs where either run did not arrive; report separately.
            if metric == "safe_time":
                if float(a.get("safe_time", -1)) <= 0 or float(b.get("safe_time", -1)) <= 0:
                    continue
            delta = float(a[metric]) - float(b[metric])
            deltas.append(delta)
            if abs(delta) < 1e-12:
                ties += 1
            elif (delta < 0 and lower_better) or (delta > 0 and not lower_better):
                improved += 1
            else:
                worsened += 1
        signed = improved + worsened
        out[metric] = {
            "delta_on_minus_off": mean_ci(deltas),
            "improved": improved,
            "worsened": worsened,
            "ties": ties,
            "n_compared": len(deltas),
            "sign_test_p": binom_two_sided_pvalue(improved, signed) if signed else 1.0,
            "lower_is_better": lower_better,
        }
    return out


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("path", nargs="?", default="tests/benchmarks/out/pacing")
    parser.add_argument("--out", default="")
    args = parser.parse_args()
    rows = load_rows(args.path)
    if not rows:
        print("no rows", file=sys.stderr)
        return 1
    cells: dict[tuple, list] = defaultdict(list)
    for row in rows:
        cells[cell_key(row)].append(row)

    summary_cells = {}
    for key, cell_rows in sorted(cells.items()):
        profile, adaptive, duration = key
        summary_cells["%s|adaptive=%s|duration=%g" % (profile, adaptive, duration)] = summarize_cell(cell_rows)

    paired = {}
    profiles = sorted({r["profile"] for r in rows})
    durations = sorted({float(r["duration"]) for r in rows})
    for profile in profiles:
        for duration in durations:
            on_rows = cells.get((profile, "on", duration), [])
            off_rows = cells.get((profile, "off", duration), [])
            if on_rows and off_rows:
                paired["%s|duration=%g" % (profile, duration)] = paired_adaptive(on_rows, off_rows)

    payload = {
        "n_rows": len(rows),
        "n_ok": sum(1 for r in rows if r.get("ok")),
        "cells": summary_cells,
        "paired_adaptive_on_minus_off": paired,
        "notes": {
            "arrival": "safe_time > 0",
            "wipe": "RESULT.wipe (bled_out > 0 or ended downed)",
            "paired": "same seed, profile, duration; adaptive=on minus adaptive=off",
            "intervals": "Wilson 95% for rates; Student-t 95% for means",
            "sign_test": "exact two-sided binomial on discordant pairs / non-tied deltas",
        },
    }
    out_path = args.out or (
        os.path.join(args.path, "summary.json") if os.path.isdir(args.path) else "summary.json"
    )
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2)
        f.write("\n")
    print("wrote %s (%d rows, %d ok, %d cells, %d paired blocks)" % (
        out_path, payload["n_rows"], payload["n_ok"], len(summary_cells), len(paired)))
    if payload["n_ok"] < payload["n_rows"]:
        failed = payload["n_rows"] - payload["n_ok"]
        print("FAILED ROWS: %d of %d runs were not ok; summaries used only ok rows" % (
            failed, payload["n_rows"]), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
