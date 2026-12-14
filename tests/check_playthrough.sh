#!/usr/bin/env bash
# Short headless playthrough runs: no profile must report no profile activity; each profile must run
# cleanly; the flags a case passes must reach the run; the same flags must give the same RESULT twice in a row and
# when many runs share the CPU at once; an unknown profile must fail. Usage: tests/check_playthrough.sh [godot-binary]
set -euo pipefail
GODOT="${1:-godot}"
# Defaults come first and a case's own flags last: playthrough.gd takes the last --name=value, so the case wins.
run() { "$GODOT" --headless --path . --fixed-fps 60 --script res://tests/playthrough.gd -- --scenario=walk --seed=1 --duration=12 --gateroute "$@" 2>&1; }
PROBE_RUNS="${PROBE_RUNS:-32}"   # runs of the parallel probe
PROBE_JOBS="${PROBE_JOBS:-8}"    # how many run at once (more than a CI runner has cores, on purpose)
fail=0
out=$(run)
if echo "$out" | grep -E '^(SCRIPT ERROR|ERROR):'; then fail=1; fi
echo "$out" | grep '^RESULT ' | sed 's/^RESULT //' | python3 -c '
import json,sys
r=json.load(sys.stdin)
keys=["reaction_delays","dodge_frames_suppressed","hesitations","caution_triggers","regroup_waits","strays","abandons","heard","glances","glance_spots","callouts","keep_waits","breaths"]
assert r["profile"]=="none" and all(r[k]==0 for k in keys), r
print("PASS: no --profile: profile=none and no profile activity")' || fail=1
for p in novice casual competent skilled; do
  out=$(run --profile=$p)
  if echo "$out" | grep -E '^(SCRIPT ERROR|ERROR):'; then fail=1; fi
  echo "$out" | grep '^RESULT ' | sed 's/^RESULT //' | python3 -c "
import json,sys
r=json.load(sys.stdin)
assert r['profile']=='$p' and r['profile_stage']==5, r
print('PASS: --profile=$p runs (reaction delays drawn: %d)' % r['reaction_delays'])" || fail=1
done
out=$(run --profile=skilled --profile-stage=6)
if echo "$out" | grep -E '^(SCRIPT ERROR|ERROR):'; then fail=1; fi
echo "$out" | grep '^RESULT ' | sed 's/^RESULT //' | python3 -c "
import json,sys
r=json.load(sys.stdin)
assert r['profile_stage']==6, r
print('PASS: --profile-stage=6 (spacing discipline) runs')" || fail=1
# The flags a case passes must take effect, not be shadowed by the defaults in run().
out=$(run --scenario=sprint --seed=3 --duration=5)
if echo "$out" | grep -E '^(SCRIPT ERROR|ERROR):'; then fail=1; fi
echo "$out" | grep '^RESULT ' | sed 's/^RESULT //' | python3 -c "
import json,sys
r=json.load(sys.stdin)
assert r['scenario']=='sprint' and r['seed']==3 and 5.0 <= r['end_time'] < 5.1, (r['scenario'], r['seed'], r['end_time'])
print('PASS: case flags override the run() defaults (scenario, seed, duration echoed in RESULT)')" || { echo "FAIL: a case's flags did not reach the run (RESULT scenario/seed/end_time differ from the flags)"; fail=1; }
# Repeatability: the same flags must give the same RESULT line run after run.
for args in "" "--profile=novice" "--profile=skilled --scenario=sprint --seed=3 --duration=30"; do
  label="$args"; [ -z "$label" ] && label="no profile"
  a=$(run $args | grep '^RESULT ' || true)
  b=$(run $args | grep '^RESULT ' || true)
  if [ -n "$a" ] && [ "$a" = "$b" ]; then echo "PASS: repeatable RESULT ($label)"; else echo "FAIL: RESULT differs between two runs with the same flags ($label)"; fail=1; fi
done
out=$(run --adaptive=off)
echo "$out" | grep '^RESULT ' | sed 's/^RESULT //' | python3 -c "
import json,sys
r=json.load(sys.stdin)
assert r['adaptive'] is False and r['difficulty_min']==0 and r['difficulty_max']==0, r
print('PASS: --adaptive=off keeps the baseline difficulty')" || fail=1
# Parallel repeat probe. Two runs in a row can miss a race that depends on CPU load (for example the baked navmesh
# reaching the navigation map one physics frame late), so run the same configuration PROBE_RUNS times, PROBE_JOBS at a
# time, and require one distinct RESULT. RESULT includes nav_iterations, the map iteration id on each of the first
# physics frames, so a late navmesh shows up even when the rest of the run happens to agree.
probe_dir=$(mktemp -d)
trap 'rm -rf "$probe_dir"' EXIT
for i in $(seq 1 "$PROBE_RUNS"); do
  ( run --profile=casual --scenario=sprint --seed=2 --duration=20 | grep '^RESULT ' > "$probe_dir/$i" || true ) &
  if [ $((i % PROBE_JOBS)) -eq 0 ]; then wait; fi
done
wait
got=$(find "$probe_dir" -type f -size +0 | wc -l)
distinct=$(cat "$probe_dir"/* | sort -u | wc -l)
if [ "$got" -eq "$PROBE_RUNS" ] && [ "$distinct" -eq 1 ]; then
  echo "PASS: $PROBE_RUNS parallel runs ($PROBE_JOBS at a time) gave one RESULT"
else
  echo "FAIL: parallel probe: $got/$PROBE_RUNS runs reported a RESULT, $distinct distinct (expected all, 1 distinct)"; fail=1
fi
if run --profile=bogus >/dev/null 2>&1; then echo "FAIL: unknown profile should exit non-zero"; fail=1; else echo "PASS: unknown profile exits non-zero"; fi
[ $fail -eq 0 ] && echo "ALL PLAYTHROUGH CHECKS PASSED" || { echo "PLAYTHROUGH CHECKS FAILED"; exit 1; }
