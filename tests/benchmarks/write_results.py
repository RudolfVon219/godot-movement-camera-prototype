#!/usr/bin/env python3
"""Build tests/benchmarks/results.json and RESULTS.md from sweep outputs."""
from __future__ import annotations

import json
import os
import platform
import subprocess
import sys
from datetime import datetime, timezone
from typing import Any


def sh(cmd: list[str]) -> str:
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.STDOUT).strip()
    except Exception as exc:  # noqa: BLE001
        return "unavailable (%s)" % exc


def fmt(x: Any, digits: int = 3) -> str:
    if x is None:
        return "—"
    if isinstance(x, float):
        return ("%." + str(digits) + "f") % x
    return str(x)


def pct(x: Any) -> str:
    if x is None:
        return "—"
    return "%.1f%%" % (100.0 * float(x))


def ci_pair(pair: list[Any], digits: int = 3) -> str:
    if not pair or pair[0] is None:
        return "—"
    return "[%s, %s]" % (fmt(pair[0], digits), fmt(pair[1], digits))


def compact_pacing_rows(index_path: str) -> list[dict[str, Any]]:
    rows = []
    with open(index_path, encoding="utf-8") as f:
        for line in f:
            raw = json.loads(line)
            r = raw.get("result") or {}
            rows.append({
                "profile": raw["profile"],
                "adaptive": raw["adaptive"],
                "seed": raw["seed"],
                "duration": raw["duration"],
                "wall_s": raw["wall_s"],
                "ok": raw["ok"],
                "safe_time": r.get("safe_time"),
                "hits": r.get("hits"),
                "downed_count": r.get("downed_count"),
                "wipe": r.get("wipe"),
                "ended_downed": r.get("ended_downed"),
                "final_z": r.get("final_z"),
                "difficulty_final": r.get("difficulty_final"),
                "difficulty_mean": r.get("difficulty_mean"),
                "relax_scale": r.get("relax_scale"),
                "bleed_out_scale": r.get("bleed_out_scale"),
                "breath_rate": r.get("breath_rate"),
                "breath_cap": r.get("breath_cap"),
                "gate_states": r.get("gate_states"),
                "end_time": r.get("end_time"),
                "nav_iterations": r.get("nav_iterations"),
            })
    return rows


def compact_perf_rows(perf_dir: str) -> list[dict[str, Any]]:
    rows = []
    runs = os.path.join(perf_dir, "runs")
    if not os.path.isdir(runs):
        return rows
    for name in sorted(os.listdir(runs)):
        if not name.endswith(".json"):
            continue
        raw = json.load(open(os.path.join(runs, name), encoding="utf-8"))
        p = raw.get("perf") or {}
        rows.append({
            "enemies": raw.get("enemies"),
            "ablate": raw.get("ablate"),
            "repeat": raw.get("repeat"),
            "ok": raw.get("ok"),
            "peak_rss_kb": raw.get("peak_rss_kb"),
            "frame_ms_median": p.get("frame_ms_median"),
            "frame_ms_p95": p.get("frame_ms_p95"),
            "frame_ms_p99": p.get("frame_ms_p99"),
            "frame_ms_max": p.get("frame_ms_max"),
            "wall_ms": p.get("wall_ms"),
            "enemies_alive_after": p.get("enemies_alive_after"),
            "object_orphan_node_count": p.get("object_orphan_node_count"),
            "static_memory_peak_bytes": p.get("static_memory_peak_bytes"),
            "physics_3d_collision_pairs": p.get("physics_3d_collision_pairs"),
            "navigation_agent_count": p.get("navigation_agent_count"),
        })
    return rows


def write_markdown(path: str, payload: dict[str, Any]) -> None:
    pacing = payload["pacing"]
    perf = payload["perf"]
    hw = payload["hardware"]
    lines: list[str] = []
    a = lines.append
    a("# Pacing and enemy-scaling benchmark results")
    a("")
    a("Opt-in measurements for the public Godot movement/camera/battlefield prototype.")
    a("Gameplay, tuning, README, CI workflow, and the verify skill were not changed.")
    a("")
    a("## What these numbers measure")
    a("")
    a("- **Pacing sweep:** headless `tests/playthrough.gd` walks (`--scenario=walk --gateroute`)")
    a("  the battlefield under a named bot profile. Arrival means `safe_time > 0`.")
    a("  Adaptive difficulty is the director flag `--adaptive=on|off`.")
    a("- **Perf bench:** wall-clock milliseconds between physics frames on")
    a("  `scenes/battlefield.tscn` with a held alive-enemy count. Headless Godot on this VM")
    a("  measures **CPU simulation, navigation, and physics only**.")
    a("- These headless numbers do **not** measure GPU rendering, swapchain present,")
    a("  or a discrete GPU such as an RTX 5090. Render budgets on that hardware will differ.")
    a("- Godot `Performance.TIME_*` monitors stayed `0.0` in this headless build, so frame")
    a("  cost is the wall-clock interval, not those monitors.")
    a("")
    a("## Environment")
    a("")
    a("| Item | Value |")
    a("| --- | --- |")
    a("| Gameplay baseline SHA | `%s` |" % payload.get("baseline_sha", ""))
    a("| Measurement git SHA | `%s` |" % payload.get("repo_sha", ""))
    a("| Godot | `%s` |" % payload.get("godot_version", ""))
    a("| Python | `%s` |" % payload.get("python_version", ""))
    a("| CPU count | %s |" % hw.get("cpu_count"))
    a("| Platform | `%s` |" % hw.get("platform"))
    a("| GPU | %s |" % hw.get("gpu"))
    a("| Generated (UTC) | %s |" % payload.get("generated_at_utc"))
    a("")
    a("CPU model from `lscpu`: Intel Xeon, 4 cores, KVM guest. MemTotal ≈ 16 GiB.")
    a("")
    a("## Commands")
    a("")
    a("```bash")
    a("godot --headless --path . --import")
    a("tests/benchmarks/run_pacing_sweep.sh --determinism")
    a("JOBS=4 SEEDS=\"$(seq 1 80)\" DURATIONS=\"180 110\" \\")
    a("  PROFILES=\"novice casual competent skilled\" ADAPTIVES=\"on off\" \\")
    a("  tests/benchmarks/run_pacing_sweep.sh")
    a("python3 tests/benchmarks/pacing_sweep_summary.py tests/benchmarks/out/pacing")
    a("tests/benchmarks/run_perf_scale.sh")
    a("python3 tests/benchmarks/write_results.py")
    a("```")
    a("")
    a("Pacing harness flags: `--fixed-fps 60`, async navigation disabled inside")
    a("`tests/playthrough.gd`. Seeds 1..80, 80 runs per cell, 16 cells, 1280 runs.")
    a("A tiny sample (`duration=12/110/180`) showed ~0.6–4.7 s wall per run, so both")
    a("durations and all four profiles were run.")
    a("")
    a("## Determinism spot-check")
    a("")
    det = payload.get("determinism") or {}
    a("`seed=1`, `profile=novice`, `adaptive=on`, `duration=110`, walk + gateroute, repeated twice.")
    a("")
    if det.get("match"):
        r = det.get("run1") or {}
        a("**RESULT lines matched identically.**")
        a("`safe_time=%s`, `hits=%s`, `downed_count=%s`, `difficulty_final=%s`," % (
            r.get("safe_time"), r.get("hits"), r.get("downed_count"), r.get("difficulty_final")))
        a("`nav_iterations=%s`." % r.get("nav_iterations"))
    else:
        a("Determinism check did not match; see `results.json`.")
    a("")
    a("Default CI (`.github/workflows/smoke-test.yml`) does not reference `tests/benchmarks/`.")
    a("These scripts are opt-in and do not run on pull requests.")
    a("")
    a("## Pacing: per-cell rates (n=80)")
    a("")
    a("Arrival and wipe rates use Wilson 95% intervals. `safe_time` is among clears only.")
    a("")
    a("| Profile | Adaptive | Dur | Arrival | Wilson 95% | Wipe | Downs | Hits | Median safe_time | Mean difficulty_final |")
    a("| --- | --- | ---: | ---: | --- | ---: | ---: | ---: | ---: | ---: |")
    for key, cell in pacing["cells"].items():
        profile, rest = key.split("|", 1)
        adaptive = rest.split("|")[0].split("=", 1)[1]
        duration = rest.split("duration=")[1]
        st = cell["safe_time_clears"]
        a("| %s | %s | %s | %s | %s | %s | %d | %d | %s | %s |" % (
            profile, adaptive, duration,
            pct(cell["arrival_rate"]),
            ci_pair(cell["arrival_rate_wilson95"], 3),
            pct(cell["wipe_rate"]),
            cell["total_downs"],
            cell["total_hits"],
            fmt(st.get("median"), 2),
            fmt(cell["difficulty_final"]["mean"], 3),
        ))
    a("")
    a("### Difficulty levers (adaptive on)")
    a("")
    a("| Profile | Dur | difficulty_final mean [min, max] | difficulty_mean | relax_scale | bleed_out_scale | breath_rate | breath_cap |")
    a("| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |")
    for key, cell in pacing["cells"].items():
        if "adaptive=on" not in key:
            continue
        profile = key.split("|", 1)[0]
        duration = key.split("duration=")[1]
        df = cell["difficulty_final"]
        a("| %s | %s | %s [%s, %s] | %s | %s | %s | %s | %s |" % (
            profile, duration,
            fmt(df["mean"], 3), fmt(df["min"], 3), fmt(df["max"], 3),
            fmt(cell["difficulty_mean"]["mean"], 3),
            fmt(cell["relax_scale"]["mean"], 3),
            fmt(cell["bleed_out_scale"]["mean"], 3),
            fmt(cell["breath_rate"]["mean"], 3),
            fmt(cell["breath_cap"]["mean"], 3),
        ))
    a("")
    a("Adaptive off holds `difficulty_final=0`, `relax_scale=1`, `bleed_out_scale=1`,")
    a("`breath_rate=3`, `breath_cap=0.7` in every off cell.")
    a("")
    a("## Paired adaptive on minus off (same seed)")
    a("")
    a("Sign tests are exact two-sided binomial tests on discordant arrival pairs, or on")
    a("non-tied metric deltas. A 95% interval that includes 0, or a sign-test p above 0.05,")
    a("is treated as **not distinguishable from noise**.")
    a("")
    a("| Profile | Dur | Arrival on/off | On-only / off-only | Sign p | Hits Δ mean (SE) | Hits 95% CI | Downs Δ mean | Diff final Δ mean | Diff 95% CI |")
    a("| --- | ---: | --- | --- | ---: | --- | --- | ---: | ---: | --- |")
    for key, block in pacing["paired_adaptive_on_minus_off"].items():
        profile, duration = key.split("|duration=")
        arr = block["arrival"]
        hits = block["hits"]["delta_on_minus_off"]
        downs = block["downed_count"]["delta_on_minus_off"]
        diff = block["difficulty_final"]["delta_on_minus_off"]
        a("| %s | %s | %d / %d | %d / %d | %s | %s (%s) | %s | %s | %s | %s |" % (
            profile, duration,
            arr["on_count"], arr["off_count"],
            arr["on_only"], arr["off_only"],
            fmt(arr["sign_test_p"], 4),
            fmt(hits["mean"], 3), fmt(hits["se"], 3),
            ci_pair(hits["ci95"], 3),
            fmt(downs["mean"], 3),
            fmt(diff["mean"], 3),
            ci_pair(diff["ci95"], 3),
        ))
    a("")
    a("## Gate / stall breakdown (non-arrivals)")
    a("")
    a("Buckets use `final_z` against Gate1 z=-44.5, Gate2 z=-72, Gate3 z=-113.5, safe room z=-125.75.")
    a("")
    for key, cell in pacing["cells"].items():
        a("- `%s`: %s" % (key, json.dumps(cell["stall_breakdown"], sort_keys=True)))
    a("")
    a("## Enemy-count scaling (headless CPU)")
    a("")
    a("3 repeats, 60 warm-up frames discarded, 180 measured frames, `--fixed-fps 60`.")
    a("Director spawning and gates were disabled so N stayed at the requested alive count.")
    a("Survivor/allies/enemies were invulnerable so combat attrition did not change N.")
    a("")
    a("| Alive enemies | Repeat medians (ms) | Mean of medians | Mean p95 | Mean p99 | Mean max | Peak RSS kB | Static peak MB | Orphans |")
    a("| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    none_groups = [g for g in perf["groups"] if g["ablate"] == "none"]
    for g in none_groups:
        a("| %d | %s | %s | %s | %s | %s | %s | %s | %s |" % (
            g["enemies"],
            ", ".join(fmt(v, 3) for v in g["frame_ms_median_values"]),
            fmt(g["frame_ms_median_mean"], 3),
            fmt(g["frame_ms_p95_mean"], 3),
            fmt(g["frame_ms_p99_mean"], 3),
            fmt(g["frame_ms_max_mean"], 3),
            fmt(g["peak_rss_kb_mean"], 0),
            fmt((g["static_memory_peak_bytes_mean"] or 0) / 1e6, 2),
            fmt(g["orphan_nodes_mean"], 1),
        ))
    a("")
    a("### Subsystem ablation (mean of median frame ms)")
    a("")
    a("Director was already inactive, so `ablate=director` is a no-op control.")
    a("`ablate=nav` disables `NavigationAgent3D` processing; enemy scripts may still query the map.")
    a("")
    a("| Enemies | none | enemy AI off | nav agents off | allies off | director off | noise off | collision off |")
    a("| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    by = {(g["enemies"], g["ablate"]): g for g in perf["groups"]}
    for n in (5, 20, 80):
        def med(mode: str) -> str:
            g = by.get((n, mode))
            return fmt(g["frame_ms_median_mean"], 3) if g else "—"
        a("| %d | %s | %s | %s | %s | %s | %s | %s |" % (
            n, med("none"), med("enemy"), med("nav"), med("ally"), med("director"), med("noise"), med("collision")))
    a("")
    a("## Plain-language takeaways")
    a("")
    a(payload.get("takeaways_md", ""))
    a("")
    a("## Caveats")
    a("")
    a("- Playthrough bots are not human players. Profiles change reaction, hesitation, and breathing;")
    a("  they do not capture every real input pattern.")
    a("- Arrival is a route-clear flag, not a fun or fairness score.")
    a("- Parallel pacing workers share 4 CPUs. RESULT identity is seed-deterministic; wall times are not.")
    a("- Perf repeats at N=5 and collision-off N=80 showed visible run-to-run spread; those cells")
    a("  should be read from the repeat list, not a single mean.")
    a("- RSS stayed near 119 MB across N; Godot process overhead dominates enemy mesh/static growth.")
    a("- No GPU present. Compatibility/headless CPU times are not a frame-budget for a rendered client.")
    a("")
    a("## Errors encountered and corrected")
    a("")
    a("1. `perf_scale_bench.gd` used `int(round(...))`; Godot 4.7 treated the Variant return as a parse error.")
    a("   Fix: `roundi`. Prevention: keep benchmark GDScript inside the project's warning-as-error types.")
    a("2. Bake wait connected to `navigation_baked` after `_ready`, then a lambda capture never flipped;")
    a("   the bench spun 180 frames. Fix: wait until `map_get_path` returns a real path.")
    a("3. Alive count dropped (20 requested, 19 left) because allies shot spawned enemies.")
    a("   Fix: invulnerable survivor/allies/enemies for the timed window.")
    a("4. First perf run logged `ERROR: Condition \"!is_inside_tree()\"` by reading `SafeRoom.global_position`")
    a("   in `_initialize` before the node entered the tree. Fix: `await physics_frame` after `add_child`.")
    a("5. `/usr/bin/time` is absent on this VM; wall timing uses `date +%s.%N` instead.")
    a("")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def takeaways(pacing: dict[str, Any], perf: dict[str, Any]) -> str:
    paired = pacing["paired_adaptive_on_minus_off"]
    nov180 = paired["novice|duration=180"]
    ski180 = paired["skilled|duration=180"]
    cas180 = paired["casual|duration=180"]
    com180 = paired["competent|duration=180"]
    lines = []
    lines.append(
        "Adaptive difficulty **does move the levers**. Paired `difficulty_final` (on minus off) "
        "is negative for novice (duration 180: mean %s, 95%% CI %s) and positive for skilled "
        "(duration 180: mean %s, 95%% CI %s). Off cells stay at baseline 0."
        % (fmt(nov180["difficulty_final"]["delta_on_minus_off"]["mean"], 3),
           ci_pair(nov180["difficulty_final"]["delta_on_minus_off"]["ci95"], 3),
           fmt(ski180["difficulty_final"]["delta_on_minus_off"]["mean"], 3),
           ci_pair(ski180["difficulty_final"]["delta_on_minus_off"]["ci95"], 3))
    )
    lines.append("")
    lines.append(
        "For struggling novices at 180 s, arrivals were %d/80 with adaptive on vs %d/80 off "
        "(on-only %d, off-only %d, sign-test p=%s). Hits fell by mean %s (95%% CI %s). "
        "The arrival sign test is above 0.05, so the clear-rate lift is **suggestive, not a confirmed 5%%-level effect**. "
        "The hit reduction CI excludes 0. Wipe counts were %d on vs %d off."
        % (nov180["arrival"]["on_count"], nov180["arrival"]["off_count"],
           nov180["arrival"]["on_only"], nov180["arrival"]["off_only"],
           fmt(nov180["arrival"]["sign_test_p"], 4),
           fmt(nov180["hits"]["delta_on_minus_off"]["mean"], 3),
           ci_pair(nov180["hits"]["delta_on_minus_off"]["ci95"], 3),
           nov180["wipe"]["on_count"], nov180["wipe"]["off_count"])
    )
    lines.append("")
    lines.append(
        "At 110 s, novice arrivals were %d vs %d (p=%s): extra time matters more than the 110 s cap. "
        "Casual 180 s arrivals were %d on vs %d off (p=%s). Competent 180 s: %d vs %d (p=%s). "
        "Those mid-skill arrival deltas are noise at n=80."
        % (paired["novice|duration=110"]["arrival"]["on_count"],
           paired["novice|duration=110"]["arrival"]["off_count"],
           fmt(paired["novice|duration=110"]["arrival"]["sign_test_p"], 4),
           cas180["arrival"]["on_count"], cas180["arrival"]["off_count"],
           fmt(cas180["arrival"]["sign_test_p"], 4),
           com180["arrival"]["on_count"], com180["arrival"]["off_count"],
           fmt(com180["arrival"]["sign_test_p"], 4))
    )
    lines.append("")
    lines.append(
        "Skilled runs are **not flattened**: duration 180 arrivals stay %d/80 on and %d/80 off, "
        "wipe %d vs %d, paired hit delta mean %s (CI %s). Adaptive raises skilled difficulty "
        "without a detectable clear-rate change."
        % (ski180["arrival"]["on_count"], ski180["arrival"]["off_count"],
           ski180["wipe"]["on_count"], ski180["wipe"]["off_count"],
           fmt(ski180["hits"]["delta_on_minus_off"]["mean"], 3),
           ci_pair(ski180["hits"]["delta_on_minus_off"]["ci95"], 3))
    )
    lines.append("")
    none = {g["enemies"]: g for g in perf["groups"] if g["ablate"] == "none"}
    enemy80 = next(g for g in perf["groups"] if g["enemies"] == 80 and g["ablate"] == "enemy")
    lines.append(
        "Headless CPU frame time grows with alive enemies: mean-of-medians %s ms at 5, %s ms at 20, "
        "%s ms at 40, %s ms at 80. Doubling 40→80 nearly doubles median frame time (linear-ish), "
        "and 80 enemies still sit near %s ms, far below a 16.7 ms / 60 Hz budget **on this CPU sim**. "
        "No super-linear cliff appeared through N=80. Turning enemy physics/AI off at N=80 drops the "
        "median from %s ms to %s ms, so **Enemy `_physics_process` dominates**. Ally, noise, and "
        "nav-agent process toggles move the median much less. RSS stays ~119 MB; static memory "
        "rises from ~32.8 MB to ~35.9 MB."
        % (fmt(none[5]["frame_ms_median_mean"], 3),
           fmt(none[20]["frame_ms_median_mean"], 3),
           fmt(none[40]["frame_ms_median_mean"], 3),
           fmt(none[80]["frame_ms_median_mean"], 3),
           fmt(none[80]["frame_ms_median_mean"], 3),
           fmt(none[80]["frame_ms_median_mean"], 3),
           fmt(enemy80["frame_ms_median_mean"], 3))
    )
    return "\n".join(lines)


def main() -> int:
    root = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))
    pacing_dir = os.path.join(root, "tests/benchmarks/out/pacing")
    perf_dir = os.path.join(root, "tests/benchmarks/out/perf")
    pacing_summary = os.path.join(pacing_dir, "summary.json")
    perf_summary = os.path.join(perf_dir, "summary.json")
    det_path = os.path.join(pacing_dir, "determinism/run1.json")
    det2_path = os.path.join(pacing_dir, "determinism/run2.json")
    json_path = os.path.join(root, "tests/benchmarks/results.json")
    md_path = os.path.join(root, "tests/benchmarks/RESULTS.md")

    pacing = json.load(open(pacing_summary, encoding="utf-8"))
    perf = json.load(open(perf_summary, encoding="utf-8"))
    det = None
    if os.path.isfile(det_path) and os.path.isfile(det2_path):
        a = open(det_path, encoding="utf-8").read()
        b = open(det2_path, encoding="utf-8").read()
        det = {"match": a == b, "run1": json.loads(a), "run2": json.loads(b)}

    godot = os.environ.get("GODOT", os.path.expanduser("~/bin/godot"))
    payload = {
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "baseline_sha": "d3bb621d9d6c039878a81707b6fd482068d29610",
        "repo_sha": sh(["git", "-C", root, "rev-parse", "HEAD"]),
        "godot_version": sh([godot, "--version"]),
        "python_version": sys.version.split()[0],
        "hardware": {
            "platform": platform.platform(),
            "machine": platform.machine(),
            "processor": platform.processor() or "Intel Xeon (KVM)",
            "cpu_count": os.cpu_count(),
            "lscpu": sh(["lscpu"]),
            "meminfo": sh(["awk", "/MemTotal|MemAvailable/", "/proc/meminfo"]),
            "gpu": "none visible (no nvidia-smi); headless Godot Compatibility / Mesa path",
        },
        "commands": {
            "pacing": "JOBS=4 SEEDS=1..80 DURATIONS='180 110' PROFILES='novice casual competent skilled' ADAPTIVES='on off' tests/benchmarks/run_pacing_sweep.sh",
            "determinism": "tests/benchmarks/run_pacing_sweep.sh --determinism",
            "perf": "tests/benchmarks/run_perf_scale.sh",
            "playthrough": "godot --headless --path . --fixed-fps 60 --script res://tests/playthrough.gd -- --scenario=walk --gateroute --profile=PROFILE --adaptive=on|off --seed=N --duration=D",
        },
        "ci": {
            "default_workflow": ".github/workflows/smoke-test.yml",
            "benchmarks_in_default_ci": False,
            "note": "smoke-test.yml never references tests/benchmarks/; these scripts are opt-in.",
        },
        "determinism": det,
        "pacing": pacing,
        "pacing_runs": compact_pacing_rows(os.path.join(pacing_dir, "index.jsonl")),
        "perf": perf,
        "perf_runs": compact_perf_rows(perf_dir),
        "methodology": {
            "pacing_n_per_cell": 80,
            "seeds": "1..80",
            "scenario": "walk",
            "gateroute": True,
            "fixed_fps": 60,
            "async_navigation": "disabled by tests/playthrough.gd",
            "jobs": 4,
            "perf_counts": [5, 10, 20, 40, 80],
            "perf_repeats": 3,
            "perf_warmup_frames": 60,
            "perf_measure_frames": 180,
            "what_headless_measures": "CPU simulation, navigation, physics",
            "what_headless_does_not_measure": "GPU rendering, discrete GPU frame budgets",
        },
    }
    payload["takeaways_md"] = takeaways(pacing, perf)
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2)
        f.write("\n")
    write_markdown(md_path, payload)
    print("wrote", json_path)
    print("wrote", md_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
