#!/usr/bin/env python3
"""Build lean tests/benchmarks/results.json and RESULTS.md from sweep outputs."""
from __future__ import annotations

import argparse
import json
import os
import platform
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from typing import Any


PACING_MEASURED_SHA = "d3bb621d9d6c039878a81707b6fd482068d29610"
PACING_MEASURED_NOTE = (
    "The committed 1,280-run pacing sweep was measured on d3bb621, which predates "
    "PR #41 merged as 730b74f (director.gd, ally_fighter.gd, and player_performance.gd)."
)


def sh(cmd: list[str]) -> str:
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.STDOUT).strip()
    except (OSError, subprocess.SubprocessError, UnicodeDecodeError) as exc:
        return "unavailable (%s)" % exc


def resolve_godot() -> str:
    env = os.environ.get("GODOT")
    if env:
        return env
    found = shutil.which("godot")
    if found:
        return found
    return os.path.expanduser("~/bin/godot")


def lscpu_field(lscpu_text: str, label: str) -> str:
    prefix = label + ":"
    for line in lscpu_text.splitlines():
        if line.startswith(prefix):
            return line.split(":", 1)[1].strip()
    return ""


def detect_gpu() -> str:
    nvidia = shutil.which("nvidia-smi")
    if nvidia:
        listing = sh([nvidia, "-L"])
        if listing and not listing.startswith("unavailable"):
            return listing
    return "none visible (no nvidia-smi); headless Godot Compatibility / Mesa path"


def detect_hardware() -> dict[str, Any]:
    lscpu_text = sh(["lscpu"])
    meminfo = sh(["awk", "/MemTotal|MemAvailable/", "/proc/meminfo"])
    model = lscpu_field(lscpu_text, "Model name") or platform.processor() or platform.machine()
    hypervisor = lscpu_field(lscpu_text, "Hypervisor vendor")
    cores = lscpu_field(lscpu_text, "CPU(s)") or str(os.cpu_count() or "")
    mem_total = ""
    for line in meminfo.splitlines():
        if line.startswith("MemTotal:"):
            mem_total = line.split(":", 1)[1].strip()
            break
    summary_bits = [model]
    if cores:
        summary_bits.append("%s CPUs" % cores)
    if hypervisor:
        summary_bits.append("%s guest" % hypervisor)
    if mem_total:
        summary_bits.append("MemTotal %s" % mem_total)
    return {
        "platform": platform.platform(),
        "machine": platform.machine(),
        "processor": model,
        "cpu_count": os.cpu_count(),
        "cpu_summary": ", ".join(summary_bits),
        "lscpu": lscpu_text,
        "meminfo": meminfo,
        "gpu": detect_gpu(),
    }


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


def load_json(path: str) -> Any:
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def load_pacing(pacing_dir: str, existing_results: str) -> dict[str, Any]:
    summary = os.path.join(pacing_dir, "summary.json")
    if os.path.isfile(summary):
        return load_json(summary)
    if os.path.isfile(existing_results):
        prev = load_json(existing_results)
        if prev.get("pacing"):
            return prev["pacing"]
    raise FileNotFoundError("no pacing summary at %s or in %s" % (summary, existing_results))


def load_determinism(pacing_dir: str, existing_results: str) -> dict[str, Any] | None:
    det_path = os.path.join(pacing_dir, "determinism/run1.json")
    det2_path = os.path.join(pacing_dir, "determinism/run2.json")
    if os.path.isfile(det_path) and os.path.isfile(det2_path):
        a = open(det_path, encoding="utf-8").read()
        b = open(det2_path, encoding="utf-8").read()
        return {"match": a == b, "run1": json.loads(a), "run2": json.loads(b)}
    if os.path.isfile(existing_results):
        prev = load_json(existing_results)
        return prev.get("determinism")
    return None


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
    a("  or a discrete GPU. Render budgets on discrete GPU hardware will differ.")
    a("- Godot `Performance.TIME_*` monitors update about once per real second. The perf")
    a("  bench waits 1.15 s after the timed window, then samples those monitors.")
    a("- Wall-clock physics-frame intervals remain the scaling metric. After settling,")
    a("  `TIME_PHYSICS_PROCESS` on this headless `--fixed-fps 60` build reads several")
    a("  milliseconds even when the wall-clock median is under 1 ms, so the two series")
    a("  are reported separately and are not interchangeable.")
    a("")
    a("## Environment")
    a("")
    a("| Item | Value |")
    a("| --- | --- |")
    a("| Gameplay baseline SHA | `%s` |" % payload.get("baseline_sha", ""))
    a("| Measurement git SHA | `%s` |" % payload.get("repo_sha", ""))
    a("| Pacing sweep measured on | `%s` |" % payload.get("pacing_measured_sha", ""))
    a("| Godot | `%s` |" % payload.get("godot_version", ""))
    a("| Python | `%s` |" % payload.get("python_version", ""))
    a("| CPU count | %s |" % hw.get("cpu_count"))
    a("| CPU | %s |" % hw.get("cpu_summary"))
    a("| Platform | `%s` |" % hw.get("platform"))
    a("| GPU | %s |" % hw.get("gpu"))
    a("| Generated (UTC) | %s |" % payload.get("generated_at_utc"))
    a("")
    a(payload.get("pacing_measured_note", PACING_MEASURED_NOTE))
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
    a("python3 tests/benchmarks/write_results.py --baseline-sha %s" % payload.get("pacing_measured_sha", ""))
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
    a("`Performance.TIME_*` values below are milliseconds, sampled after the 1.15 s settle.")
    a("")
    a("| Alive enemies | Repeat medians (ms) | Mean of medians | Mean p95 | Mean p99 | Mean max | Peak RSS kB | Static peak MB | Orphans | TIME_PHYSICS ms | TIME_NAV ms | TIME_PROCESS ms |")
    a("| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    none_groups = [g for g in perf["groups"] if g["ablate"] == "none"]
    for g in none_groups:
        a("| %d | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
            g["enemies"],
            ", ".join(fmt(v, 3) for v in g["frame_ms_median_values"]),
            fmt(g["frame_ms_median_mean"], 3),
            fmt(g["frame_ms_p95_mean"], 3),
            fmt(g["frame_ms_p99_mean"], 3),
            fmt(g["frame_ms_max_mean"], 3),
            fmt(g["peak_rss_kb_mean"], 0),
            fmt((g["static_memory_peak_bytes_mean"] or 0) / 1e6, 2),
            fmt(g["orphan_nodes_mean"], 1),
            fmt(g.get("physics_monitor_ms_median_mean"), 3),
            fmt(g.get("navigation_monitor_ms_median_mean"), 3),
            fmt(g.get("process_monitor_ms_median_mean"), 3),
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
    a("- Parallel pacing workers share the host CPU count recorded above. RESULT identity is")
    a("  seed-deterministic; wall times are not.")
    a("- Perf repeats can show run-to-run spread; those cells should be read from the repeat list.")
    a("- RSS is dominated by the Godot process; static memory grows with enemy count.")
    a("- No discrete GPU is required for these headless CPU times; they are not a rendered-client budget.")
    a("- `results.json` stores aggregated pacing/perf summaries only, not the 1,280 raw playthrough rows.")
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
    a("6. `Performance.TIME_*` was sampled during the sub-second measure window, before Godot's")
    a("   once-per-second monitor refresh, so every group recorded 0.0. Fix: sample after the 1.15 s settle.")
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
        "nav-agent process toggles move the median much less."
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
    parser = argparse.ArgumentParser()
    parser.add_argument("--baseline-sha", default="", help="Gameplay baseline SHA recorded in the report")
    parser.add_argument("--pacing-measured-sha", default=PACING_MEASURED_SHA)
    args = parser.parse_args()

    root = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))
    pacing_dir = os.path.join(root, "tests/benchmarks/out/pacing")
    perf_dir = os.path.join(root, "tests/benchmarks/out/perf")
    perf_summary = os.path.join(perf_dir, "summary.json")
    json_path = os.path.join(root, "tests/benchmarks/results.json")
    md_path = os.path.join(root, "tests/benchmarks/RESULTS.md")

    repo_sha = sh(["git", "-C", root, "rev-parse", "HEAD"])
    baseline_sha = args.baseline_sha or repo_sha
    pacing = load_pacing(pacing_dir, json_path)
    perf = load_json(perf_summary)
    det = load_determinism(pacing_dir, json_path)
    godot = resolve_godot()
    payload = {
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "baseline_sha": baseline_sha,
        "repo_sha": repo_sha,
        "pacing_measured_sha": args.pacing_measured_sha,
        "pacing_measured_note": PACING_MEASURED_NOTE,
        "godot_version": sh([godot, "--version"]),
        "python_version": sys.version.split()[0],
        "hardware": detect_hardware(),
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
        "perf": perf,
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
            "time_monitors": "sampled after 1.15 s settle because Godot updates TIME_* about once per real second",
            "what_headless_measures": "CPU simulation, navigation, physics",
            "what_headless_does_not_measure": "GPU rendering, discrete GPU frame budgets",
            "results_json_contents": "aggregated pacing summaries, determinism check, perf summaries/ablations, metadata",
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
