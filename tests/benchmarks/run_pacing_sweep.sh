#!/usr/bin/env bash
# Opt-in large-sample playthrough sweep. Not invoked by default CI.
# Reuses tests/playthrough.gd with --fixed-fps 60. Playthrough already turns
# off async navigation iterations so RESULT lines stay seed-repeatable.
#
# Usage (from repo root):
#   tests/benchmarks/run_pacing_sweep.sh
#   tests/benchmarks/run_pacing_sweep.sh --determinism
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

OUT_DIR="${OUT_DIR:-$ROOT/tests/benchmarks/out/pacing}"
SEEDS="${SEEDS:-$(seq 1 80)}"
PROFILES="${PROFILES:-novice casual competent skilled}"
ADAPTIVES="${ADAPTIVES:-on off}"
DURATIONS="${DURATIONS:-180 110}"
SCENARIO="${SCENARIO:-walk}"
JOBS="${JOBS:-$(nproc)}"
GATERROUTE_FLAG="${GATERROUTE_FLAG:---gateroute}"
GODOT_TIMEOUT="${GODOT_TIMEOUT:-120}"

cleanup_children() {
  local pid
  for pid in $(jobs -p); do
    kill "$pid" 2>/dev/null || true
  done
}
trap cleanup_children EXIT INT TERM

run_godot() {
  timeout --signal=TERM --kill-after=5 "$GODOT_TIMEOUT" \
    "$GODOT" --headless --path "$ROOT" --fixed-fps 60 --script res://tests/playthrough.gd -- "$@"
}

run_one() {
  local profile="$1" adaptive="$2" seed="$3" duration="$4" tag="$5"
  local stem="${tag}_p${profile}_a${adaptive}_s${seed}_d${duration}"
  local log="$OUT_DIR/runs/${stem}.log"
  local json="$OUT_DIR/runs/${stem}.json"
  local start end wall
  start="$(date +%s.%N)"
  set +e
  run_godot --scenario="$SCENARIO" --seed="$seed" --duration="$duration" $GATERROUTE_FLAG \
    --profile="$profile" --adaptive="$adaptive" >"$log" 2>&1
  local status=$?
  set -e
  end="$(date +%s.%N)"
  wall="$(python3 -c "print(round(float('$end') - float('$start'), 4))")"
  python3 - "$log" "$json" "$status" "$wall" "$profile" "$adaptive" "$seed" "$duration" "$SCENARIO" <<'PY'
import json, sys
log_path, json_path, status, wall, profile, adaptive, seed, duration, scenario = sys.argv[1:]
text = open(log_path, encoding="utf-8", errors="replace").read()
result = None
errors = []
for line in text.splitlines():
    if line.startswith("RESULT "):
        result = json.loads(line[len("RESULT "):])
    if line.startswith("SCRIPT ERROR") or line.startswith("ERROR:"):
        errors.append(line)
payload = {
    "ok": result is not None and int(status) == 0 and not errors,
    "exit_code": int(status),
    "wall_s": float(wall),
    "profile": profile,
    "adaptive": adaptive,
    "seed": int(seed),
    "duration": float(duration),
    "scenario": scenario,
    "errors": errors,
    "result": result,
}
with open(json_path, "w", encoding="utf-8") as f:
    json.dump(payload, f, separators=(",", ":"))
if not payload["ok"]:
    sys.stderr.write("FAIL %s exit=%s errors=%s\n" % (json_path, status, errors[:3]))
    sys.exit(1)
PY
}

export -f run_one run_godot
export GODOT ROOT OUT_DIR SCENARIO GATERROUTE_FLAG GODOT_TIMEOUT

if [ "${1:-}" = "--determinism" ]; then
  mkdir -p "$OUT_DIR/determinism"
  det_profile="${DET_PROFILE:-novice}"
  det_adaptive="${DET_ADAPTIVE:-on}"
  det_seed="${DET_SEED:-1}"
  det_duration="${DET_DURATION:-110}"
  det_fail=0
  for i in 1 2; do
    set +e
    run_godot --scenario="$SCENARIO" --seed="$det_seed" --duration="$det_duration" $GATERROUTE_FLAG \
      --profile="$det_profile" --adaptive="$det_adaptive" \
      >"$OUT_DIR/determinism/run${i}.log" 2>&1
    status=$?
    set -e
    if [ "$status" -ne 0 ]; then
      echo "DETERMINISM FAILED: run ${i} Godot exit=${status}" >&2
      det_fail=1
    fi
    if grep -E '^(SCRIPT ERROR|ERROR:)' "$OUT_DIR/determinism/run${i}.log"; then
      echo "DETERMINISM FAILED: run ${i} reported SCRIPT ERROR or ERROR lines" >&2
      det_fail=1
    fi
    if ! grep -q '^RESULT ' "$OUT_DIR/determinism/run${i}.log"; then
      echo "DETERMINISM FAILED: run ${i} printed no RESULT line" >&2
      det_fail=1
    fi
    grep '^RESULT ' "$OUT_DIR/determinism/run${i}.log" | sed 's/^RESULT //' \
      >"$OUT_DIR/determinism/run${i}.json" || true
  done
  if [ "$det_fail" -ne 0 ]; then
    exit 1
  fi
  if cmp -s "$OUT_DIR/determinism/run1.json" "$OUT_DIR/determinism/run2.json"; then
    echo "DETERMINISM PASSED: seed=${det_seed} profile=${det_profile} adaptive=${det_adaptive} duration=${det_duration} RESULT lines match"
    python3 - "$OUT_DIR/determinism/run1.json" <<'PY'
import json,sys
r=json.load(open(sys.argv[1]))
print("safe_time=%s hits=%s downs=%s difficulty_final=%s nav_iterations=%s" % (
    r.get("safe_time"), r.get("hits"), r.get("downed_count"), r.get("difficulty_final"), r.get("nav_iterations")))
PY
    exit 0
  fi
  echo "DETERMINISM FAILED: RESULT lines differ" >&2
  diff -u "$OUT_DIR/determinism/run1.json" "$OUT_DIR/determinism/run2.json" >&2 || true
  exit 1
fi

rm -rf "$OUT_DIR/runs"
mkdir -p "$OUT_DIR/runs"
rm -f "$OUT_DIR/index.jsonl" "$OUT_DIR/summary.json"

echo "godot=$("$GODOT" --version | head -n1)"
echo "out=$OUT_DIR jobs=$JOBS scenario=$SCENARIO timeout=${GODOT_TIMEOUT}s"
echo "profiles=$PROFILES adaptives=$ADAPTIVES durations=$DURATIONS"
echo "seeds=$SEEDS"

jobfile="$OUT_DIR/jobs.txt"
: >"$jobfile"
for duration in $DURATIONS; do
  for profile in $PROFILES; do
    for adaptive in $ADAPTIVES; do
      for seed in $SEEDS; do
        printf '%s %s %s %s\n' "$profile" "$adaptive" "$seed" "$duration" >>"$jobfile"
      done
    done
  done
done

total="$(wc -l <"$jobfile" | tr -d ' ')"
echo "runs=$total"

fail=0
running=0
done_n=0
while read -r profile adaptive seed duration; do
  run_one "$profile" "$adaptive" "$seed" "$duration" "sweep" &
  running=$((running + 1))
  if [ "$running" -ge "$JOBS" ]; then
    if ! wait -n; then
      fail=1
    fi
    running=$((running - 1))
    done_n=$((done_n + 1))
    if [ $((done_n % 40)) -eq 0 ]; then
      echo "progress $done_n/$total"
    fi
  fi
done <"$jobfile"

while [ "$running" -gt 0 ]; do
  if ! wait -n; then
    fail=1
  fi
  running=$((running - 1))
done

python3 - "$OUT_DIR" <<'PY'
import json, os, sys, glob
out = sys.argv[1]
rows = []
for path in sorted(glob.glob(os.path.join(out, "runs", "sweep_*.json"))):
    rows.append(json.load(open(path, encoding="utf-8")))
index = os.path.join(out, "index.jsonl")
with open(index, "w", encoding="utf-8") as f:
    for row in rows:
        f.write(json.dumps(row, separators=(",", ":")) + "\n")
ok = sum(1 for r in rows if r.get("ok"))
print("indexed %d runs (%d ok) -> %s" % (len(rows), ok, index))
if ok != len(rows):
    sys.exit(1)
PY

if [ "$fail" -ne 0 ]; then
  echo "PACING SWEEP FAILED" >&2
  exit 1
fi
echo "PACING SWEEP COMPLETE"
