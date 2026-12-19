#!/usr/bin/env bash
# Runs one headless Godot test script and fails if Godot exits non-zero, if the log has a
# SCRIPT ERROR or ERROR line (Godot can exit 0 after a runtime script error, e.g. a stack
# overflow), or if the test does not print its success line.
# Usage: tests/run_godot_test.sh <test.gd> [godot-binary]
set -euo pipefail
TEST="${1:?usage: tests/run_godot_test.sh <test.gd> [godot-binary]}"
GODOT="${2:-godot}"
log="$(basename "$TEST" .gd).log"
status=0
"$GODOT" --headless --path . --script "res://tests/$TEST" 2>&1 | tee "$log" || status=$?
if [ "$status" -ne 0 ]; then
  echo "::error::$TEST exited with status $status"
  exit 1
fi
if grep -E '^(SCRIPT ERROR|ERROR):' "$log"; then
  echo "::error::Godot reported script errors during $TEST"
  exit 1
fi
grep -q '^ALL CHECKS PASSED' "$log"
