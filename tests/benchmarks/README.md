# Opt-in pacing and scaling benchmarks

These scripts are **not** part of default CI (`.github/workflows/smoke-test.yml`).
They reuse Godot 4.7.2 and the existing playthrough harness
(`tests/playthrough.gd`) without changing gameplay, tuning, or CI.

Run from the repository root after `godot --headless --path . --import`.

## Pacing / adaptive-difficulty sweep

```bash
tests/benchmarks/run_pacing_sweep.sh
python3 tests/benchmarks/pacing_sweep_summary.py tests/benchmarks/out/pacing
```

Defaults: seeds 1..80, profiles `novice|casual|competent|skilled`,
`adaptive=on|off`, `--scenario=walk --gateroute`, durations 180 and 110,
`--fixed-fps 60`. Override with env vars (`SEEDS`, `PROFILES`, `DURATIONS`,
`JOBS`, `GODOT`).

A tiny timing sample:

```bash
SEEDS=1 DURATIONS=12 JOBS=1 tests/benchmarks/run_pacing_sweep.sh
```

Determinism spot-check (`seed=1` twice):

```bash
tests/benchmarks/run_pacing_sweep.sh --determinism
```

## Enemy-count scaling (headless CPU / memory)

```bash
tests/benchmarks/run_perf_scale.sh
```

Measures physics-frame wall time and Godot memory monitors on
`scenes/battlefield.tscn` with alive enemy counts 5, 10, 20, 40, 80.
Headless numbers cover CPU simulation, navigation, and physics only.
They do **not** measure GPU rendering.

## Reports

Committed reports live in `RESULTS.md` and `results.json`. Scratch output
goes to `tests/benchmarks/out/` (gitignored).
