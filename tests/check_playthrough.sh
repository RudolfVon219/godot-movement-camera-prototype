#!/usr/bin/env bash
# Short headless playthrough runs: no profile must report no profile activity; each profile must run
# cleanly; the same flags must give the same RESULT twice; an unknown profile must fail. Usage: tests/check_playthrough.sh [godot-binary]
set -euo pipefail
GODOT="${1:-godot}"
run() { "$GODOT" --headless --path . --fixed-fps 60 --script res://tests/playthrough.gd -- --scenario=walk --seed=1 --duration=12 --gateroute "$@" 2>&1; }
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
if run --profile=bogus >/dev/null 2>&1; then echo "FAIL: unknown profile should exit non-zero"; fail=1; else echo "PASS: unknown profile exits non-zero"; fi
[ $fail -eq 0 ] && echo "ALL PLAYTHROUGH CHECKS PASSED" || { echo "PLAYTHROUGH CHECKS FAILED"; exit 1; }
