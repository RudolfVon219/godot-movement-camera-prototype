#!/usr/bin/env bash
# Opt-in enemy-count scaling bench. Not invoked by default CI.
# Usage (from repo root): tests/benchmarks/run_perf_scale.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

GODOT="${GODOT:-}"
if [ -z "$GODOT" ]; then
  if command -v godot >/dev/null 2>&1; then
    GODOT="$(command -v godot)"
  elif [ -x "$HOME/bin/godot" ]; then
    GODOT="$HOME/bin/godot"
  else
    echo "godot not found; set GODOT=" >&2
    exit 1
  fi
fi

OUT_DIR="${OUT_DIR:-$ROOT/tests/benchmarks/out/perf}"
COUNTS="${COUNTS:-5 10 20 40 80}"
REPEATS="${REPEATS:-3}"
WARMUP="${WARMUP:-60}"
FRAMES="${FRAMES:-180}"
ABLATES="${ABLATES:-none}"
ABLATION_COUNTS="${ABLATION_COUNTS:-5 20 80}"
ABLATION_MODES="${ABLATION_MODES:-enemy nav ally director noise collision}"
SEED="${SEED:-1}"
GODOT_TIMEOUT="${GODOT_TIMEOUT:-120}"

cleanup_children() {
  local pid
  for pid in $(jobs -p); do
    kill "$pid" 2>/dev/null || true
  done
}
trap cleanup_children EXIT INT TERM

rm -rf "$OUT_DIR/runs"
mkdir -p "$OUT_DIR/runs"
rm -f "$OUT_DIR/summary.json"

sample_rss() {
  local pid="$1"
  local out="$2"
  : >"$out"
  while kill -0 "$pid" 2>/dev/null; do
    if [ -r "/proc/${pid}/status" ]; then
      awk '/^VmRSS:|^VmHWM:/ {print}' "/proc/${pid}/status" >>"$out" 2>/dev/null || true
    fi
    sleep 0.05
  done
}

run_one() {
  local enemies="$1" ablate="$2" repeat="$3"
  local stem="e${enemies}_a${ablate}_r${repeat}"
  local log="$OUT_DIR/runs/${stem}.log"
  local rsslog="$OUT_DIR/runs/${stem}.rss"
  local json="$OUT_DIR/runs/${stem}.json"
  timeout --signal=TERM --kill-after=5 "$GODOT_TIMEOUT" \
    "$GODOT" --headless --path "$ROOT" --fixed-fps 60 --script res://tests/benchmarks/perf_scale_bench.gd -- \
    --enemies="$enemies" --warmup="$WARMUP" --frames="$FRAMES" --ablate="$ablate" --seed="$SEED" \
    >"$log" 2>&1 &
  local timeout_pid=$!
  local godot_pid=""
  local i
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    godot_pid="$(pgrep -P "$timeout_pid" | head -n 1 || true)"
    if [ -n "$godot_pid" ]; then
      break
    fi
    sleep 0.05
  done
  sample_rss "${godot_pid:-$timeout_pid}" "$rsslog" &
  local sampler=$!
  local status=0
  wait "$timeout_pid" || status=$?
  wait "$sampler" || true
  python3 - "$log" "$rsslog" "$json" "$status" "$enemies" "$ablate" "$repeat" <<'PY'
import json, sys, re
log_path, rss_path, json_path, status, enemies, ablate, repeat = sys.argv[1:]
text = open(log_path, encoding="utf-8", errors="replace").read()
perf = None
errors = []
for line in text.splitlines():
    if line.startswith("PERF "):
        perf = json.loads(line[len("PERF "):])
    if line.startswith("SCRIPT ERROR") or line.startswith("ERROR:"):
        errors.append(line)
rss_vals = []
hwm_vals = []
try:
    for line in open(rss_path, encoding="utf-8", errors="replace"):
        m = re.match(r"VmRSS:\s+(\d+)\s+kB", line)
        if m:
            rss_vals.append(int(m.group(1)))
        m = re.match(r"VmHWM:\s+(\d+)\s+kB", line)
        if m:
            hwm_vals.append(int(m.group(1)))
except FileNotFoundError:
    pass
payload = {
    "ok": perf is not None and int(status) == 0 and not errors,
    "exit_code": int(status),
    "enemies": int(enemies),
    "ablate": ablate,
    "repeat": int(repeat),
    "peak_rss_kb": max(hwm_vals) if hwm_vals else (max(rss_vals) if rss_vals else None),
    "peak_rss_sampled_kb": max(rss_vals) if rss_vals else None,
    "errors": errors,
    "perf": perf,
}
with open(json_path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2)
    f.write("\n")
if not payload["ok"]:
    sys.stderr.write("FAIL %s exit=%s errors=%s\n" % (json_path, status, errors[:5]))
    sys.exit(1)
print("ok enemies=%s ablate=%s repeat=%s median_ms=%.3f p95=%.3f rss_kb=%s alive=%s phys_mon=%.3f nav_mon=%.3f proc_mon=%.3f" % (
    enemies, ablate, repeat,
    perf["frame_ms_median"], perf["frame_ms_p95"],
    payload["peak_rss_kb"], perf["enemies_alive_after"],
    perf["physics_monitor_ms_median"], perf["navigation_monitor_ms_median"],
    perf["process_monitor_ms_median"]))
PY
}

echo "godot=$("$GODOT" --version | head -n1)"
echo "counts=$COUNTS repeats=$REPEATS warmup=$WARMUP frames=$FRAMES timeout=${GODOT_TIMEOUT}s"

fail=0
for enemies in $COUNTS; do
  for repeat in $(seq 1 "$REPEATS"); do
    run_one "$enemies" "none" "$repeat" || fail=1
  done
done

# Subsystem ablation at selected counts, one repeat by default (REPEAT_ABLATION).
REPEAT_ABLATION="${REPEAT_ABLATION:-2}"
for enemies in $ABLATION_COUNTS; do
  for ablate in $ABLATION_MODES; do
    for repeat in $(seq 1 "$REPEAT_ABLATION"); do
      run_one "$enemies" "$ablate" "$repeat" || fail=1
    done
  done
done

python3 - "$OUT_DIR" <<'PY'
import json, os, sys, glob, statistics
out = sys.argv[1]
rows = []
for path in sorted(glob.glob(os.path.join(out, "runs", "*.json"))):
    rows.append(json.load(open(path, encoding="utf-8")))

def mean(xs):
    return statistics.fmean(xs) if xs else None

groups = {}
for row in rows:
    key = (row["enemies"], row["ablate"])
    groups.setdefault(key, []).append(row)

summary = []
for (enemies, ablate), items in sorted(groups.items()):
    ok_items = [r for r in items if r.get("ok") and r.get("perf")]
    medians = [r["perf"]["frame_ms_median"] for r in ok_items]
    p95s = [r["perf"]["frame_ms_p95"] for r in ok_items]
    p99s = [r["perf"]["frame_ms_p99"] for r in ok_items]
    maxs = [r["perf"]["frame_ms_max"] for r in ok_items]
    walls = [r["perf"]["wall_ms"] for r in ok_items]
    rss = [r["peak_rss_kb"] for r in ok_items if r.get("peak_rss_kb") is not None]
    orphans = [r["perf"]["object_orphan_node_count"] for r in ok_items]
    static_peak = [r["perf"]["static_memory_peak_bytes"] for r in ok_items]
    phys = [r["perf"]["physics_monitor_ms_median"] for r in ok_items]
    nav = [r["perf"]["navigation_monitor_ms_median"] for r in ok_items]
    proc = [r["perf"]["process_monitor_ms_median"] for r in ok_items]
    summary.append({
        "enemies": enemies,
        "ablate": ablate,
        "repeats_ok": len(ok_items),
        "frame_ms_median_mean": mean(medians),
        "frame_ms_median_values": medians,
        "frame_ms_p95_mean": mean(p95s),
        "frame_ms_p99_mean": mean(p99s),
        "frame_ms_max_mean": mean(maxs),
        "wall_ms_mean": mean(walls),
        "peak_rss_kb_mean": mean(rss) if rss else None,
        "peak_rss_kb_values": rss,
        "orphan_nodes_mean": mean(orphans),
        "static_memory_peak_bytes_mean": mean(static_peak),
        "physics_monitor_ms_median_mean": mean(phys),
        "physics_monitor_ms_median_values": phys,
        "navigation_monitor_ms_median_mean": mean(nav),
        "navigation_monitor_ms_median_values": nav,
        "process_monitor_ms_median_mean": mean(proc),
        "process_monitor_ms_median_values": proc,
        "alive_after": [r["perf"]["enemies_alive_after"] for r in ok_items],
    })

payload = {
    "n_rows": len(rows),
    "n_ok": sum(1 for r in rows if r.get("ok")),
    "groups": summary,
    "notes": {
        "frame_ms": "wall-clock milliseconds between successive physics_frame signals under --fixed-fps 60",
        "time_monitors": "Performance.TIME_* sampled after a 1.15 s settle; Godot updates those monitors about once per real second",
        "headless": "CPU sim/nav/physics only; no real GPU rendering",
        "ablate": "subsystem disabled after spawn; director is already inactive during the timed window so extra spawns do not change N",
    },
}
path = os.path.join(out, "summary.json")
with open(path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2)
    f.write("\n")
print("wrote", path)
if payload["n_ok"] != payload["n_rows"]:
    sys.exit(1)
PY

if [ "$fail" -ne 0 ]; then
  echo "PERF SCALE BENCH FAILED" >&2
  exit 1
fi
echo "PERF SCALE BENCH COMPLETE"
