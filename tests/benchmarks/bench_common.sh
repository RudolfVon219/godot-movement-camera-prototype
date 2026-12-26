#!/usr/bin/env bash
# Shared by the opt-in benchmark runners (run_pacing_sweep.sh, run_perf_scale.sh).
# Source it for the helpers below, or run it to list a log's Godot error lines:
#   tests/benchmarks/bench_common.sh errors <log>

# Sets GODOT to $GODOT, else godot on PATH, else $HOME/bin/godot.
benchmark_resolve_godot() {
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
}

benchmark_cleanup_children() {
  local pid
  for pid in $(jobs -p); do
    kill "$pid" 2>/dev/null || true
  done
}

# Prints the SCRIPT ERROR / ERROR: lines in a Godot log; succeeds only if there is at least one.
benchmark_log_errors() {
  grep -aE '^(SCRIPT ERROR|ERROR):' "$1"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  case "${1:-}" in
    errors) benchmark_log_errors "${2:?usage: bench_common.sh errors <log>}" ;;
    *) echo "usage: bench_common.sh errors <log>" >&2; exit 2 ;;
  esac
fi
