# Pacing and enemy-scaling benchmark results

Opt-in measurements for the public Godot movement/camera/battlefield prototype.
Gameplay, tuning, README, CI workflow, and the verify skill were not changed.

## What these numbers measure

- **Pacing sweep:** headless `tests/playthrough.gd` walks (`--scenario=walk --gateroute`)
  the battlefield under a named bot profile. Arrival means `safe_time > 0`.
  Adaptive difficulty is the director flag `--adaptive=on|off`.
- **Perf bench:** wall-clock milliseconds between physics frames on
  `scenes/battlefield.tscn` with a held alive-enemy count. Headless Godot on this VM
  measures **CPU simulation, navigation, and physics only**.
- These headless numbers do **not** measure GPU rendering, swapchain present,
  or a discrete GPU. Render budgets on discrete GPU hardware will differ.
- Godot `Performance.TIME_*` monitors update about once per real second. The perf
  bench waits 1.15 s after the timed window, then samples those monitors.
- Wall-clock physics-frame intervals remain the scaling metric. After settling,
  `TIME_PHYSICS_PROCESS` on this headless `--fixed-fps 60` build reads several
  milliseconds even when the wall-clock median is under 1 ms, so the two series
  are reported separately and are not interchangeable.

## Environment

| Item | Value |
| --- | --- |
| Gameplay baseline SHA | `d3bb621d9d6c039878a81707b6fd482068d29610` |
| Measurement git SHA | `561596e4636a075c2a2fae7e1764241b63963133` |
| Pacing sweep measured on | `d3bb621d9d6c039878a81707b6fd482068d29610` |
| Godot | `4.7.2.stable.official.ed1daf0bf` |
| Python | `3.12.3` |
| CPU count | 4 |
| CPU | Intel(R) Xeon(R) Processor, 4 CPUs, KVM guest, MemTotal 16387336 kB |
| Platform | `Linux-6.12.120+-x86_64-with-glibc2.39` |
| GPU | none visible (no nvidia-smi); headless Godot Compatibility / Mesa path |
| Generated (UTC) | 2026-12-25T04:52:51.696961+00:00 |

The committed 1,280-run pacing sweep was measured on d3bb621, which predates PR #41 merged as 730b74f (director.gd, ally_fighter.gd, and player_performance.gd).

## Commands

```bash
godot --headless --path . --import
tests/benchmarks/run_pacing_sweep.sh --determinism
JOBS=4 SEEDS="$(seq 1 80)" DURATIONS="180 110" \
  PROFILES="novice casual competent skilled" ADAPTIVES="on off" \
  tests/benchmarks/run_pacing_sweep.sh
python3 tests/benchmarks/pacing_sweep_summary.py tests/benchmarks/out/pacing
tests/benchmarks/run_perf_scale.sh
python3 tests/benchmarks/write_results.py --baseline-sha d3bb621d9d6c039878a81707b6fd482068d29610
```

Pacing harness flags: `--fixed-fps 60`, async navigation disabled inside
`tests/playthrough.gd`. Seeds 1..80, 80 runs per cell, 16 cells, 1280 runs.
A tiny sample (`duration=12/110/180`) showed ~0.6–4.7 s wall per run, so both
durations and all four profiles were run.

## Determinism spot-check

`seed=1`, `profile=novice`, `adaptive=on`, `duration=110`, walk + gateroute, repeated twice.

**RESULT lines matched identically.**
`safe_time=-1.0`, `hits=4`, `downed_count=0`, `difficulty_final=-0.312956957719395`,
`nav_iterations=0,1,1,1,1,1,1,1,1,1`.

Default CI (`.github/workflows/smoke-test.yml`) does not reference `tests/benchmarks/`.
These scripts are opt-in and do not run on pull requests.

## Pacing: per-cell rates (n=80)

Arrival and wipe rates use Wilson 95% intervals. `safe_time` is among clears only.

| Profile | Adaptive | Dur | Arrival | Wilson 95% | Wipe | Downs | Hits | Median safe_time | Mean difficulty_final |
| --- | --- | ---: | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| casual | off | 110 | 53.8% | [0.429, 0.643] | 21.2% | 17 | 259 | 75.40 | 0.000 |
| casual | off | 180 | 70.0% | [0.592, 0.789] | 26.2% | 21 | 278 | 78.43 | 0.000 |
| casual | on | 110 | 53.8% | [0.429, 0.643] | 27.5% | 23 | 234 | 78.05 | -0.249 |
| casual | on | 180 | 66.2% | [0.554, 0.757] | 31.2% | 27 | 262 | 86.13 | -0.214 |
| competent | off | 110 | 81.2% | [0.713, 0.883] | 10.0% | 8 | 169 | 68.40 | 0.000 |
| competent | off | 180 | 91.2% | [0.830, 0.957] | 10.0% | 8 | 171 | 69.93 | 0.000 |
| competent | on | 110 | 83.8% | [0.742, 0.903] | 13.8% | 11 | 180 | 69.98 | -0.080 |
| competent | on | 180 | 87.5% | [0.785, 0.931] | 15.0% | 12 | 184 | 71.67 | -0.050 |
| novice | off | 110 | 28.7% | [0.200, 0.395] | 33.8% | 29 | 304 | 83.08 | 0.000 |
| novice | off | 180 | 42.5% | [0.323, 0.534] | 51.2% | 47 | 379 | 97.50 | 0.000 |
| novice | on | 110 | 30.0% | [0.211, 0.408] | 33.8% | 28 | 299 | 75.92 | -0.382 |
| novice | on | 180 | 55.0% | [0.441, 0.654] | 41.2% | 36 | 337 | 101.06 | -0.354 |
| skilled | off | 110 | 96.2% | [0.895, 0.987] | 3.8% | 3 | 90 | 53.47 | 0.000 |
| skilled | off | 180 | 96.2% | [0.895, 0.987] | 3.8% | 3 | 92 | 53.47 | 0.000 |
| skilled | on | 110 | 95.0% | [0.878, 0.980] | 2.5% | 2 | 94 | 55.75 | 0.154 |
| skilled | on | 180 | 96.2% | [0.895, 0.987] | 3.8% | 3 | 95 | 56.30 | 0.158 |

### Difficulty levers (adaptive on)

| Profile | Dur | difficulty_final mean [min, max] | difficulty_mean | relax_scale | bleed_out_scale | breath_rate | breath_cap |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| casual | 110 | -0.249 [-0.915, 0.579] | -0.080 | 1.290 | 1.144 | 3.261 | 0.724 |
| casual | 180 | -0.214 [-0.896, 0.579] | -0.123 | 1.254 | 1.126 | 3.226 | 0.720 |
| competent | 110 | -0.080 [-0.776, 0.596] | -0.015 | 1.160 | 1.078 | 3.103 | 0.706 |
| competent | 180 | -0.050 [-0.715, 0.596] | -0.032 | 1.130 | 1.063 | 3.073 | 0.703 |
| novice | 110 | -0.382 [-0.841, 0.336] | -0.145 | 1.390 | 1.195 | 3.384 | 0.738 |
| novice | 180 | -0.354 [-0.772, 0.336] | -0.219 | 1.360 | 1.180 | 3.356 | 0.735 |
| skilled | 110 | 0.154 [-0.675, 0.699] | 0.084 | 1.025 | 1.007 | 2.898 | 0.679 |
| skilled | 180 | 0.158 [-0.710, 0.699] | 0.078 | 1.022 | 1.006 | 2.895 | 0.679 |

Adaptive off holds `difficulty_final=0`, `relax_scale=1`, `bleed_out_scale=1`,
`breath_rate=3`, `breath_cap=0.7` in every off cell.

## Paired adaptive on minus off (same seed)

Sign tests are exact two-sided binomial tests on discordant arrival pairs, or on
non-tied metric deltas. A 95% interval that includes 0, or a sign-test p above 0.05,
is treated as **not distinguishable from noise**.

| Profile | Dur | Arrival on/off | On-only / off-only | Sign p | Hits Δ mean (SE) | Hits 95% CI | Downs Δ mean | Diff final Δ mean | Diff 95% CI |
| --- | ---: | --- | --- | ---: | --- | --- | ---: | ---: | --- |
| casual | 110 | 43 / 43 | 21 / 21 | 1.0000 | -0.312 (0.227) | [-0.764, 0.139] | 0.075 | -0.249 | [-0.326, -0.172] |
| casual | 180 | 53 / 56 | 18 / 21 | 0.7493 | -0.200 (0.252) | [-0.701, 0.301] | 0.075 | -0.214 | [-0.280, -0.149] |
| competent | 110 | 67 / 65 | 12 / 10 | 0.8318 | 0.138 (0.217) | [-0.294, 0.569] | 0.037 | -0.080 | [-0.153, -0.006] |
| competent | 180 | 70 / 73 | 7 / 10 | 0.6291 | 0.163 (0.224) | [-0.283, 0.608] | 0.050 | -0.050 | [-0.113, 0.014] |
| novice | 110 | 24 / 23 | 11 / 10 | 1.0000 | -0.062 (0.199) | [-0.459, 0.334] | -0.013 | -0.382 | [-0.443, -0.321] |
| novice | 180 | 44 / 34 | 17 / 7 | 0.0639 | -0.525 (0.237) | [-0.997, -0.053] | -0.138 | -0.354 | [-0.405, -0.302] |
| skilled | 110 | 76 / 77 | 3 / 4 | 1.0000 | 0.050 (0.142) | [-0.233, 0.333] | -0.013 | 0.154 | [0.093, 0.216] |
| skilled | 180 | 77 / 77 | 3 / 3 | 1.0000 | 0.037 (0.153) | [-0.268, 0.343] | 0.000 | 0.158 | [0.098, 0.217] |

## Gate / stall breakdown (non-arrivals)

Buckets use `final_z` against Gate1 z=-44.5, Gate2 z=-72, Gate3 z=-113.5, safe room z=-125.75.

- `casual|adaptive=off|duration=110`: {"arrived": 43, "timeout_after_gate3_before_safe": 6, "timeout_before_gate1": 1, "timeout_between_gate1_gate2": 4, "timeout_between_gate2_gate3": 9, "wipe_after_gate3_before_safe": 4, "wipe_before_gate1": 8, "wipe_between_gate1_gate2": 1, "wipe_between_gate2_gate3": 4}
- `casual|adaptive=off|duration=180`: {"arrived": 56, "timeout_between_gate2_gate3": 3, "wipe_before_gate1": 13, "wipe_between_gate1_gate2": 4, "wipe_between_gate2_gate3": 4}
- `casual|adaptive=on|duration=110`: {"arrived": 43, "timeout_after_gate3_before_safe": 5, "timeout_between_gate1_gate2": 4, "timeout_between_gate2_gate3": 6, "wipe_after_gate3_before_safe": 3, "wipe_before_gate1": 9, "wipe_between_gate1_gate2": 2, "wipe_between_gate2_gate3": 8}
- `casual|adaptive=on|duration=180`: {"arrived": 53, "timeout_between_gate1_gate2": 1, "timeout_between_gate2_gate3": 1, "wipe_before_gate1": 19, "wipe_between_gate1_gate2": 3, "wipe_between_gate2_gate3": 3}
- `competent|adaptive=off|duration=110`: {"arrived": 65, "timeout_after_gate3_before_safe": 2, "timeout_between_gate1_gate2": 1, "timeout_between_gate2_gate3": 4, "wipe_after_gate3_before_safe": 1, "wipe_before_gate1": 3, "wipe_between_gate1_gate2": 1, "wipe_between_gate2_gate3": 3}
- `competent|adaptive=off|duration=180`: {"arrived": 73, "wipe_before_gate1": 1, "wipe_between_gate1_gate2": 5, "wipe_between_gate2_gate3": 1}
- `competent|adaptive=on|duration=110`: {"arrived": 67, "timeout_between_gate2_gate3": 2, "wipe_after_gate3_before_safe": 1, "wipe_before_gate1": 6, "wipe_between_gate1_gate2": 1, "wipe_between_gate2_gate3": 3}
- `competent|adaptive=on|duration=180`: {"arrived": 70, "wipe_before_gate1": 7, "wipe_between_gate1_gate2": 2, "wipe_between_gate2_gate3": 1}
- `novice|adaptive=off|duration=110`: {"arrived": 23, "timeout_after_gate3_before_safe": 5, "timeout_between_gate1_gate2": 11, "timeout_between_gate2_gate3": 14, "wipe_after_gate3_before_safe": 2, "wipe_before_gate1": 12, "wipe_between_gate1_gate2": 2, "wipe_between_gate2_gate3": 11}
- `novice|adaptive=off|duration=180`: {"arrived": 34, "timeout_after_gate3_before_safe": 2, "timeout_between_gate1_gate2": 1, "timeout_between_gate2_gate3": 2, "wipe_before_gate1": 28, "wipe_between_gate1_gate2": 7, "wipe_between_gate2_gate3": 6}
- `novice|adaptive=on|duration=110`: {"arrived": 24, "timeout_after_gate3_before_safe": 6, "timeout_between_gate1_gate2": 4, "timeout_between_gate2_gate3": 19, "wipe_after_gate3_before_safe": 6, "wipe_before_gate1": 8, "wipe_between_gate1_gate2": 3, "wipe_between_gate2_gate3": 10}
- `novice|adaptive=on|duration=180`: {"arrived": 44, "timeout_between_gate1_gate2": 1, "timeout_between_gate2_gate3": 2, "wipe_before_gate1": 31, "wipe_between_gate1_gate2": 1, "wipe_between_gate2_gate3": 1}
- `skilled|adaptive=off|duration=110`: {"arrived": 77, "wipe_before_gate1": 3}
- `skilled|adaptive=off|duration=180`: {"arrived": 77, "wipe_after_gate3_before_safe": 2, "wipe_between_gate1_gate2": 1}
- `skilled|adaptive=on|duration=110`: {"arrived": 76, "timeout_after_gate3_before_safe": 2, "wipe_after_gate3_before_safe": 1, "wipe_before_gate1": 1}
- `skilled|adaptive=on|duration=180`: {"arrived": 77, "wipe_before_gate1": 1, "wipe_between_gate1_gate2": 1, "wipe_between_gate2_gate3": 1}

## Enemy-count scaling (headless CPU)

3 repeats, 60 warm-up frames discarded, 180 measured frames, `--fixed-fps 60`.
Director spawning and gates were disabled so N stayed at the requested alive count.
Survivor/allies/enemies were invulnerable so combat attrition did not change N.
`Performance.TIME_*` values below are milliseconds, sampled after the 1.15 s settle.

| Alive enemies | Repeat medians (ms) | Mean of medians | Mean p95 | Mean p99 | Mean max | Peak RSS kB | Static peak MB | Orphans | TIME_PHYSICS ms | TIME_NAV ms | TIME_PROCESS ms |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 5 | 0.220, 0.238, 0.219 | 0.226 | 0.388 | 0.783 | 1.015 | 118723 | 32.79 | 0.0 | 5.127 | 0.235 | 2.857 |
| 10 | 0.332, 0.331, 0.336 | 0.333 | 0.459 | 0.817 | 1.087 | 118767 | 32.79 | 0.0 | 5.142 | 0.232 | 2.900 |
| 20 | 0.433, 0.437, 0.459 | 0.443 | 0.613 | 0.894 | 1.200 | 118720 | 32.79 | 0.0 | 5.090 | 0.231 | 2.854 |
| 40 | 0.824, 0.809, 0.821 | 0.818 | 1.188 | 1.357 | 1.595 | 118823 | 33.71 | 0.0 | 5.106 | 0.236 | 2.779 |
| 80 | 1.560, 1.576, 1.554 | 1.563 | 2.050 | 2.223 | 2.727 | 119189 | 35.94 | 0.0 | 6.653 | 0.245 | 2.832 |

### Subsystem ablation (mean of median frame ms)

Director was already inactive, so `ablate=director` is a no-op control.
`ablate=nav` disables `NavigationAgent3D` processing; enemy scripts may still query the map.

| Enemies | none | enemy AI off | nav agents off | allies off | director off | noise off | collision off |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 5 | 0.226 | 0.143 | 0.221 | 0.171 | 0.217 | 0.218 | 0.158 |
| 20 | 0.443 | 0.185 | 0.435 | 0.356 | 0.465 | 0.432 | 0.272 |
| 80 | 1.563 | 0.277 | 1.565 | 1.363 | 1.581 | 1.595 | 0.909 |

## Plain-language takeaways

Adaptive difficulty **does move the levers**. Paired `difficulty_final` (on minus off) is negative for novice (duration 180: mean -0.354, 95% CI [-0.405, -0.302]) and positive for skilled (duration 180: mean 0.158, 95% CI [0.098, 0.217]). Off cells stay at baseline 0.

For struggling novices at 180 s, arrivals were 44/80 with adaptive on vs 34/80 off (on-only 17, off-only 7, sign-test p=0.0639). Hits fell by mean -0.525 (95% CI [-0.997, -0.053]). The arrival sign test is above 0.05, so the clear-rate lift is **suggestive, not a confirmed 5%-level effect**. The hit reduction CI excludes 0. Wipe counts were 33 on vs 41 off.

At 110 s, novice arrivals were 24 vs 23 (p=1.0000): extra time matters more than the 110 s cap. Casual 180 s arrivals were 53 on vs 56 off (p=0.7493). Competent 180 s: 70 vs 73 (p=0.6291). Those mid-skill arrival deltas are noise at n=80.

Skilled runs are **not flattened**: duration 180 arrivals stay 77/80 on and 77/80 off, wipe 3 vs 3, paired hit delta mean 0.037 (CI [-0.268, 0.343]). Adaptive raises skilled difficulty without a detectable clear-rate change.

Headless CPU frame time grows with alive enemies: mean-of-medians 0.226 ms at 5, 0.443 ms at 20, 0.818 ms at 40, 1.563 ms at 80. Doubling 40→80 nearly doubles median frame time (linear-ish), and 80 enemies still sit near 1.563 ms, far below a 16.7 ms / 60 Hz budget **on this CPU sim**. No super-linear cliff appeared through N=80. Turning enemy physics/AI off at N=80 drops the median from 1.563 ms to 0.277 ms, so **Enemy `_physics_process` dominates**. Ally, noise, and nav-agent process toggles move the median much less.

## Caveats

- Playthrough bots are not human players. Profiles change reaction, hesitation, and breathing;
  they do not capture every real input pattern.
- Arrival is a route-clear flag, not a fun or fairness score.
- Parallel pacing workers share the host CPU count recorded above. RESULT identity is
  seed-deterministic; wall times are not.
- Perf repeats can show run-to-run spread; those cells should be read from the repeat list.
- RSS is dominated by the Godot process; static memory grows with enemy count.
- No discrete GPU is required for these headless CPU times; they are not a rendered-client budget.
- `results.json` stores aggregated pacing/perf summaries only, not the 1,280 raw playthrough rows.

## Errors encountered and corrected

1. `perf_scale_bench.gd` used `int(round(...))`; Godot 4.7 treated the Variant return as a parse error.
   Fix: `roundi`. Prevention: keep benchmark GDScript inside the project's warning-as-error types.
2. Bake wait connected to `navigation_baked` after `_ready`, then a lambda capture never flipped;
   the bench spun 180 frames. Fix: wait until `map_get_path` returns a real path.
3. Alive count dropped (20 requested, 19 left) because allies shot spawned enemies.
   Fix: invulnerable survivor/allies/enemies for the timed window.
4. First perf run logged `ERROR: Condition "!is_inside_tree()"` by reading `SafeRoom.global_position`
   in `_initialize` before the node entered the tree. Fix: `await physics_frame` after `add_child`.
5. `/usr/bin/time` is absent on this VM; wall timing uses `date +%s.%N` instead.
6. `Performance.TIME_*` was sampled during the sub-second measure window, before Godot's
   once-per-second monitor refresh, so every group recorded 0.0. Fix: sample after the 1.15 s settle.

