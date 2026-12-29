#!/usr/bin/env bash
# Verification helper for the Godot Movement and Camera Prototype.
# Wraps this repo's existing Godot 4.7.2 binary and headless harnesses.
# Does not start a second test runner.
#
# Usage (from the repository root):
#   .cursor/skills/verify-godot-prototype/verify.sh doctor
#   .cursor/skills/verify-godot-prototype/verify.sh launch
#   .cursor/skills/verify-godot-prototype/verify.sh launch --rendered [main|battlefield]
#   .cursor/skills/verify-godot-prototype/verify.sh drive <harness> [extra args]
#   .cursor/skills/verify-godot-prototype/verify.sh evidence
#   .cursor/skills/verify-godot-prototype/verify.sh cleanup
#
# Environment:
#   GODOT                 Godot binary (default: godot, then $HOME/bin/godot)
#   VERIFY_RUN_ID         Isolates scratch and evidence for this run
#   VERIFY_EVIDENCE_DIR   Proof output (default: /tmp/verify-godot-prototype-evidence/$VERIFY_RUN_ID)
#   VERIFY_SCRATCH_DIR    PIDs, import stamp, harness logs (default: /tmp/verify-godot-prototype-scratch/$VERIFY_RUN_ID)
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SKILL_DIR/../../.." && pwd)"
EXPECTED_VERSION="4.7.2"
RUN_ID="${VERIFY_RUN_ID:-default}"
EVIDENCE_DIR="${VERIFY_EVIDENCE_DIR:-/tmp/verify-godot-prototype-evidence/$RUN_ID}"
SCRATCH_DIR="${VERIFY_SCRATCH_DIR:-/tmp/verify-godot-prototype-scratch/$RUN_ID}"
PID_FILE="$SCRATCH_DIR/pids"
READY_STAMP="$SCRATCH_DIR/ready"
RENDERED_LOG="$SCRATCH_DIR/rendered.log"

die() { echo "verify.sh: $*" >&2; exit 1; }

resolve_godot() {
  if [ -n "${GODOT:-}" ]; then
    printf '%s\n' "$GODOT"
    return
  fi
  if command -v godot >/dev/null 2>&1; then
    command -v godot
    return
  fi
  if [ -x "$HOME/bin/godot" ]; then
    printf '%s\n' "$HOME/bin/godot"
    return
  fi
  return 1
}

godot_version() {
  local bin="$1"
  "$bin" --version 2>/dev/null | head -n 1 | tr -d '\r'
}

require_root() {
  [ -f "$ROOT/project.godot" ] || die "project.godot missing under $ROOT"
  [ -x "$ROOT/tests/run_godot_test.sh" ] || die "tests/run_godot_test.sh is missing or not executable"
  [ -x "$ROOT/tests/check_playthrough.sh" ] || die "tests/check_playthrough.sh is missing or not executable"
}

ensure_dirs() {
  mkdir -p "$EVIDENCE_DIR" "$SCRATCH_DIR"
}

record_pid() {
  local pid="$1"
  ensure_dirs
  printf '%s\n' "$pid" >> "$PID_FILE"
}

pid_exists() {
  local pid="$1"
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
}

# Read /proc/$pid/cmdline as NUL-delimited argv and require a Godot binary.
# kill -0 alone is not enough: a reused PID after crash/exit must not be killed.
pid_cmdline() {
  local pid="$1"
  [ -r "/proc/${pid}/cmdline" ] || return 1
  tr '\0' ' ' < "/proc/${pid}/cmdline" 2>/dev/null
}

pid_is_godot() {
  local pid="$1" cmdline argv0 base
  pid_exists "$pid" || return 1
  cmdline="$(pid_cmdline "$pid" || true)"
  [ -n "$cmdline" ] || return 1
  argv0="${cmdline%% *}"
  base="$(basename "$argv0")"
  case "$base" in
    godot|Godot|godot.*|Godot.*|Godot_v*) return 0 ;;
  esac
  case "$cmdline" in
    *godot*|*Godot*) return 0 ;;
  esac
  return 1
}

kill_godot_pid() {
  local pid="$1" i
  if ! pid_is_godot "$pid"; then
    if pid_exists "$pid"; then
      echo "SKIP  pid $pid is alive but /proc/$pid/cmdline is not Godot; not killing"
    fi
    return 1
  fi
  kill "$pid" 2>/dev/null || true
  for i in $(seq 1 20); do
    pid_exists "$pid" || return 0
    sleep 0.1
  done
  if pid_is_godot "$pid"; then
    kill -9 "$pid" 2>/dev/null || true
  fi
  return 0
}

cmd_doctor() {
  require_root
  local bin version fail=0
  echo "DOCTOR root=$ROOT"
  if ! bin="$(resolve_godot)"; then
    echo "FAIL  Godot binary not found (set GODOT, put godot on PATH, or install to \$HOME/bin/godot)"
    fail=1
  else
    echo "PASS  Godot binary: $bin"
    version="$(godot_version "$bin")"
    echo "INFO  Godot version: $version"
    case "$version" in
      "$EXPECTED_VERSION".*) echo "PASS  Godot version is $EXPECTED_VERSION (matches .github/workflows/smoke-test.yml)" ;;
      *) echo "FAIL  expected Godot $EXPECTED_VERSION, got: $version"; fail=1 ;;
    esac
  fi

  local required=(
    project.godot
    scenes/main.tscn
    scenes/level.tscn
    scenes/player.tscn
    scenes/camera_rig.tscn
    scenes/hud.tscn
    scenes/battlefield.tscn
    scenes/survivor.tscn
    scenes/enemy.tscn
    scenes/brute.tscn
    scenes/ally_fighter.tscn
    scenes/combat_hud.tscn
    resources/heavy_profile.tres
    resources/light_profile.tres
    tests/run_godot_test.sh
    tests/check_playthrough.sh
    tests/smoke_test.gd
    tests/playthrough.gd
    tests/profile_test.gd
    tests/difficulty_test.gd
    tests/director_test.gd
    tests/breathing_test.gd
    tests/route_test.gd
    tests/crowd_arena_test.gd
    tests/safe_room_door_test.gd
    tests/spawn_kill_test.gd
    tests/seeded_rng_test.gd
    tests/respawn_revive_input_test.gd
    tests/bot_profiles.gd
    tests/route_follow.gd
  )
  local path
  for path in "${required[@]}"; do
    if [ -e "$ROOT/$path" ]; then
      echo "PASS  present: $path"
    else
      echo "FAIL  missing: $path"
      fail=1
    fi
  done

  if grep -q 'run/main_scene="res://scenes/main.tscn"' "$ROOT/project.godot"; then
    echo "PASS  main scene is res://scenes/main.tscn"
  else
    echo "FAIL  project.godot does not point run/main_scene at res://scenes/main.tscn"
    fail=1
  fi
  if grep -q 'config/name="Godot Movement and Camera Prototype"' "$ROOT/project.godot"; then
    echo "PASS  project name matches the prototype"
  else
    echo "FAIL  unexpected project name in project.godot"
    fail=1
  fi
  if command -v python3 >/dev/null 2>&1; then
    echo "PASS  python3 present (tests/check_playthrough.sh parses RESULT JSON with it)"
  else
    echo "FAIL  python3 missing; tests/check_playthrough.sh cannot parse RESULT"
    fail=1
  fi
  if [ -d "$ROOT/.godot" ]; then
    echo "PASS  import cache .godot/ is present"
  else
    echo "INFO  import cache .godot/ is absent; run launch before driving"
  fi
  if [ -f "$READY_STAMP" ]; then
    echo "PASS  launch stamp present: $READY_STAMP"
  else
    echo "INFO  no launch stamp for RUN_ID=$RUN_ID"
  fi
  if [ -f "$PID_FILE" ]; then
    local pid
    while IFS= read -r pid; do
      [ -z "$pid" ] && continue
      if pid_is_godot "$pid"; then
        echo "PASS  recorded pid $pid is alive and /proc/$pid/cmdline is Godot"
      elif pid_exists "$pid"; then
        echo "FAIL  recorded pid $pid is alive but is not Godot (possible PID reuse)"
        fail=1
      else
        echo "FAIL  recorded pid $pid is not alive"
        fail=1
      fi
    done < "$PID_FILE"
  fi

  if [ "$fail" -eq 0 ]; then
    echo "DOCTOR PASSED"
    return 0
  fi
  echo "DOCTOR FAILED"
  return 1
}

cmd_launch() {
  require_root
  local bin mode="headless" scene="main"
  bin="$(resolve_godot)" || die "Godot binary not found"
  if [ "${1:-}" = "--rendered" ]; then
    mode="rendered"
    scene="${2:-main}"
  elif [ -n "${1:-}" ]; then
    die "usage: verify.sh launch [--rendered [main|battlefield]]"
  fi

  ensure_dirs
  echo "LAUNCH mode=$mode scene=$scene godot=$bin"
  (
    cd "$ROOT"
    "$bin" --headless --path . --import
  ) 2>&1 | tee "$SCRATCH_DIR/import.log"
  [ -d "$ROOT/.godot" ] || die "import finished but .godot/ is missing"
  printf 'imported\n' > "$READY_STAMP"
  echo "READY  project imported; .godot/ present"

  if [ "$mode" = "rendered" ]; then
    [ -n "${DISPLAY:-}" ] || die "rendered launch needs DISPLAY (this VM typically has DISPLAY=:1)"
    local scene_arg=()
    case "$scene" in
      main) ;;
      battlefield) scene_arg=(--scene res://scenes/battlefield.tscn) ;;
      *) die "rendered scene must be main or battlefield" ;;
    esac
    (
      cd "$ROOT"
      exec "$bin" --path . --windowed --resolution 1280x720 --audio-driver Dummy "${scene_arg[@]}"
    ) >"$RENDERED_LOG" 2>&1 &
    local pid=$!
    record_pid "$pid"
    cp "$RENDERED_LOG" "$EVIDENCE_DIR/rendered.log" 2>/dev/null || true
    local i window_ready=0 have_xdotool=0
    if command -v xdotool >/dev/null 2>&1; then
      have_xdotool=1
    else
      echo "WARNING  xdotool is unavailable; rendered readiness falls back to the engine banner plus a short wait. That fallback does not confirm a mapped window."
    fi
    for i in $(seq 1 60); do
      if ! pid_is_godot "$pid"; then
        echo "rendered Godot exited early; log:" >&2
        cat "$RENDERED_LOG" >&2 || true
        die "rendered launch failed"
      fi
      if [ "$have_xdotool" -eq 1 ]; then
        if xdotool search --name "Godot Movement and Camera Prototype" >/dev/null 2>&1; then
          window_ready=1
          break
        fi
      elif grep -q "Godot Engine v${EXPECTED_VERSION}" "$RENDERED_LOG" 2>/dev/null && [ "$i" -ge 8 ]; then
        window_ready=1
        break
      fi
      sleep 0.25
    done
    cp "$RENDERED_LOG" "$EVIDENCE_DIR/rendered.log"
    if [ "$window_ready" -eq 1 ]; then
      # The window title appears during the Godot splash. Wait until the splash
      # finishes and the first scene frames have rendered (llvmpipe is slow).
      sleep 3
      if ! pid_is_godot "$pid"; then
        echo "rendered Godot exited during splash; log:" >&2
        cat "$RENDERED_LOG" >&2 || true
        die "rendered launch failed"
      fi
      cp "$RENDERED_LOG" "$EVIDENCE_DIR/rendered.log"
      if [ "$have_xdotool" -eq 1 ]; then
        echo "READY  rendered Godot pid=$pid scene=$scene window='Godot Movement and Camera Prototype'"
      else
        echo "READY  rendered Godot pid=$pid scene=$scene (xdotool missing; window map not confirmed)"
      fi
      echo "INFO  teardown: verify.sh cleanup (kills only recorded Godot pids)"
      echo "INFO  screenshot only after the splash; a 1280x720 grab from 0,0 can miss the window"
      return 0
    fi
    echo "rendered Godot pid=$pid started but the game window never appeared; log:" >&2
    cat "$RENDERED_LOG" >&2 || true
    kill_godot_pid "$pid" || true
    die "rendered Godot pid=$pid started but the game window never appeared"
  else
    echo "INFO  headless drives are short-lived; each drive starts its own Godot process"
    echo "INFO  teardown: verify.sh cleanup"
  fi
}

copy_if_present() {
  local src="$1" dest="$2"
  if [ -f "$src" ]; then
    cp "$src" "$dest"
  fi
}

run_and_capture() {
  local name="$1"
  shift
  ensure_dirs
  local log="$EVIDENCE_DIR/${name}.log"
  local status=0
  echo "DRIVE $name: $*"
  (
    cd "$ROOT"
    "$@"
  ) 2>&1 | tee "$log" || status=$?
  printf '%s\n' "$status" > "$EVIDENCE_DIR/${name}.exit"
  printf '%s\n' "$*" > "$EVIDENCE_DIR/${name}.cmd"
  if [ "$status" -ne 0 ]; then
    echo "DRIVE FAILED $name exit=$status (log $log)"
    return "$status"
  fi
  echo "DRIVE PASSED $name (log $log)"
}

cmd_drive() {
  require_root
  [ -f "$READY_STAMP" ] || die "not launched; run verify.sh launch first"
  local bin harness="${1:-}"
  bin="$(resolve_godot)" || die "Godot binary not found"
  [ -n "$harness" ] || die "usage: verify.sh drive <smoke|profile|difficulty|director|breathing|route|crowd|door|spawn|seeded-rng|respawn|playthrough-check|playthrough|ci> [args]"
  shift || true
  ensure_dirs

  case "$harness" in
    smoke)
      run_and_capture smoke tests/run_godot_test.sh smoke_test.gd "$bin"
      copy_if_present "$ROOT/smoke_test.log" "$EVIDENCE_DIR/smoke_test.harness.log"
      grep -q '^ALL CHECKS PASSED' "$EVIDENCE_DIR/smoke.log" || die "smoke drive did not print ALL CHECKS PASSED"
      ;;
    profile)
      run_and_capture profile tests/run_godot_test.sh profile_test.gd "$bin"
      copy_if_present "$ROOT/profile_test.log" "$EVIDENCE_DIR/profile_test.harness.log"
      ;;
    difficulty)
      run_and_capture difficulty tests/run_godot_test.sh difficulty_test.gd "$bin"
      copy_if_present "$ROOT/difficulty_test.log" "$EVIDENCE_DIR/difficulty_test.harness.log"
      ;;
    director)
      run_and_capture director tests/run_godot_test.sh director_test.gd "$bin"
      copy_if_present "$ROOT/director_test.log" "$EVIDENCE_DIR/director_test.harness.log"
      ;;
    breathing)
      run_and_capture breathing tests/run_godot_test.sh breathing_test.gd "$bin"
      copy_if_present "$ROOT/breathing_test.log" "$EVIDENCE_DIR/breathing_test.harness.log"
      ;;
    route)
      run_and_capture route tests/run_godot_test.sh route_test.gd "$bin"
      copy_if_present "$ROOT/route_test.log" "$EVIDENCE_DIR/route_test.harness.log"
      ;;
    crowd)
      run_and_capture crowd tests/run_godot_test.sh crowd_arena_test.gd "$bin"
      copy_if_present "$ROOT/crowd_arena_test.log" "$EVIDENCE_DIR/crowd_arena_test.harness.log"
      ;;
    door)
      run_and_capture door tests/run_godot_test.sh safe_room_door_test.gd "$bin"
      copy_if_present "$ROOT/safe_room_door_test.log" "$EVIDENCE_DIR/safe_room_door_test.harness.log"
      ;;
    spawn)
      run_and_capture spawn tests/run_godot_test.sh spawn_kill_test.gd "$bin"
      copy_if_present "$ROOT/spawn_kill_test.log" "$EVIDENCE_DIR/spawn_kill_test.harness.log"
      ;;
    seeded-rng)
      run_and_capture seeded-rng tests/run_godot_test.sh seeded_rng_test.gd "$bin"
      copy_if_present "$ROOT/seeded_rng_test.log" "$EVIDENCE_DIR/seeded_rng_test.harness.log"
      ;;
    respawn)
      run_and_capture respawn tests/run_godot_test.sh respawn_revive_input_test.gd "$bin"
      copy_if_present "$ROOT/respawn_revive_input_test.log" "$EVIDENCE_DIR/respawn_revive_input_test.harness.log"
      ;;
    playthrough-check)
      run_and_capture playthrough-check tests/check_playthrough.sh "$bin"
      grep -q '^ALL PLAYTHROUGH CHECKS PASSED' "$EVIDENCE_DIR/playthrough-check.log" \
        || die "playthrough-check did not print ALL PLAYTHROUGH CHECKS PASSED"
      ;;
    playthrough)
      local extra=("$@")
      if [ "${#extra[@]}" -eq 0 ]; then
        extra=(--scenario=walk --seed=1 --duration=12 --gateroute)
      fi
      run_and_capture playthrough "$bin" --headless --path . --fixed-fps 60 --script res://tests/playthrough.gd -- "${extra[@]}"
      grep -q '^RESULT ' "$EVIDENCE_DIR/playthrough.log" || die "playthrough printed no RESULT line"
      grep '^RESULT ' "$EVIDENCE_DIR/playthrough.log" | sed 's/^RESULT //' > "$EVIDENCE_DIR/playthrough.result.json"
      ;;
    ci)
      cmd_drive smoke
      cmd_drive profile
      cmd_drive difficulty
      cmd_drive director
      cmd_drive breathing
      cmd_drive route
      cmd_drive crowd
      cmd_drive door
      cmd_drive spawn
      cmd_drive seeded-rng
      cmd_drive respawn
      cmd_drive playthrough-check
      (
        cd "$ROOT"
        set -euo pipefail
        workflow=".github/workflows/smoke-test.yml"
        [ -f "$workflow" ] || { echo "FAIL  missing $workflow"; exit 1; }
        echo "INFO  static greps below are coupled to $workflow; each pattern must still appear verbatim in that workflow"
        require_workflow_pattern() {
          local pattern="$1"
          if ! grep -Fq -- "$pattern" "$workflow"; then
            echo "FAIL  static check drifted from $workflow: missing pattern $pattern"
            exit 1
          fi
        }
        # Coupled to smoke-test.yml step "Require uid= on every ext_resource"
        require_workflow_pattern "grep -rnE '^\[ext_resource ' --include='*.tscn' --include='*.tres' scenes resources | grep -v ' uid=\"uid://'"
        if grep -rnE '^\[ext_resource ' --include='*.tscn' --include='*.tres' scenes resources | grep -v ' uid="uid://'; then
          echo "FAIL  ext_resource without uid="
          exit 1
        fi
        echo "PASS  every ext_resource has uid="
        # Coupled to smoke-test.yml step "Smoke test places the player at markers"
        require_workflow_pattern "grep -nE 'Vector3\\(-?[0-9.]+, 0\\.05, -?[0-9.]+\\)' tests/smoke_test.gd"
        if grep -nE 'Vector3\(-?[0-9.]+, 0\.05, -?[0-9.]+\)' tests/smoke_test.gd; then
          echo "FAIL  smoke_test.gd places the player with a Vector3 literal"
          exit 1
        fi
        echo "PASS  smoke_test.gd places the player at markers"
        # Coupled to smoke-test.yml step "Smoke test waits are in seconds"
        require_workflow_pattern "grep -nE '_frames\\([0-9]' tests/smoke_test.gd"
        require_workflow_pattern "grep -nE '_seconds\\([0-9]|_wait_for\\(.*, *[0-9]' tests/smoke_test.gd"
        if grep -nE '_frames\([0-9]' tests/smoke_test.gd; then
          echo "FAIL  smoke_test.gd uses a raw frame count"
          exit 1
        fi
        if grep -nE '_seconds\([0-9]|_wait_for\(.*, *[0-9]' tests/smoke_test.gd; then
          echo "FAIL  smoke_test.gd uses an unnamed wait"
          exit 1
        fi
        echo "PASS  smoke_test.gd waits are named seconds"
        # Coupled to smoke-test.yml step "Battlefield smoke placements use named offsets"
        require_workflow_pattern "grep -nE '_approach\\(' tests/smoke_test.gd | grep -v 'func _approach' | grep -E ',.*([^A-Za-z0-9_]|^)[0-9]'"
        require_workflow_pattern "grep -nE '_ground_under\\([^)]*\\) \\+ Vector3\\(0, 0, -?[0-9]' tests/smoke_test.gd"
        require_workflow_pattern "grep -nE 'safe_room_z \\+ [0-9]' tests/smoke_test.gd"
        if grep -nE '_approach\(' tests/smoke_test.gd | grep -v 'func _approach' | grep -E ',.*([^A-Za-z0-9_]|^)[0-9]'; then
          echo "FAIL  bare offset passed to _approach"
          exit 1
        fi
        if grep -nE '_ground_under\([^)]*\) \+ Vector3\(0, 0, -?[0-9]' tests/smoke_test.gd; then
          echo "FAIL  bare offset added to _ground_under"
          exit 1
        fi
        if grep -nE 'safe_room_z \+ [0-9]' tests/smoke_test.gd; then
          echo "FAIL  bare offset after safe_room_z"
          exit 1
        fi
        echo "PASS  battlefield smoke placements use named offsets"
        # Coupled to smoke-test.yml step "Gameplay scripts use no global RNG"
        require_workflow_pattern "grep -rnE --include='*.gd' '(^|[^A-Za-z0-9_.])(randf|randfn|randi|randomize|seed)\(|pick_random\(|\.shuffle\(' scripts"
        if grep -rnE --include='*.gd' '(^|[^A-Za-z0-9_.])(randf|randfn|randi|randomize|seed)\(|pick_random\(|\.shuffle\(' scripts; then
          echo "FAIL  gameplay scripts use the global RNG"
          exit 1
        fi
        echo "PASS  gameplay scripts use no global RNG"
        # Coupled to smoke-test.yml step "HUD help is built from the Input Map"
        require_workflow_pattern "grep -nwE 'WASD|Shift|Tab|Space|Esc' scenes/hud.tscn"
        if grep -nwE 'WASD|Shift|Tab|Space|Esc' scenes/hud.tscn; then
          echo "FAIL  HUD help is hardcoded in scenes/hud.tscn"
          exit 1
        fi
        echo "PASS  HUD help is built from the Input Map"
        # Coupled to smoke-test.yml step "Grid line colour is derived"
        require_workflow_pattern "grep -rn 'shader_parameter/line_color' scenes"
        if grep -rn 'shader_parameter/line_color' scenes; then
          echo "FAIL  grid line colour is hardcoded"
          exit 1
        fi
        echo "PASS  grid line colour is derived"
        echo "PASS  static greps still match $workflow verbatim"
      ) 2>&1 | tee "$EVIDENCE_DIR/ci-static.log"
      echo "DRIVE PASSED ci"
      ;;
    *)
      die "unknown harness '$harness'"
      ;;
  esac
}

cmd_evidence() {
  ensure_dirs
  echo "EVIDENCE_DIR=$EVIDENCE_DIR"
  ls -la "$EVIDENCE_DIR"
  if [ -f "$EVIDENCE_DIR/playthrough.result.json" ]; then
    echo "--- playthrough RESULT ---"
    cat "$EVIDENCE_DIR/playthrough.result.json"
  fi
}

cmd_cleanup() {
  local pid
  if [ -f "$PID_FILE" ]; then
    while IFS= read -r pid; do
      [ -z "$pid" ] && continue
      if pid_is_godot "$pid"; then
        kill_godot_pid "$pid" || true
        echo "CLEANUP killed recorded Godot pid $pid"
      elif pid_exists "$pid"; then
        echo "CLEANUP skipped pid $pid: alive but /proc/$pid/cmdline is not Godot"
      else
        echo "CLEANUP recorded pid $pid already exited"
      fi
    done < "$PID_FILE"
  else
    echo "CLEANUP no recorded pids"
  fi

  # Harness logs written into the checkout by tests/run_godot_test.sh
  local log
  for log in smoke_test.log profile_test.log difficulty_test.log director_test.log breathing_test.log route_test.log crowd_arena_test.log safe_room_door_test.log spawn_kill_test.log seeded_rng_test.log respawn_revive_input_test.log; do
    if [ -f "$ROOT/$log" ]; then
      rm -f "$ROOT/$log"
      echo "CLEANUP removed scratch log $ROOT/$log"
    fi
  done

  if [ -f "$RENDERED_LOG" ]; then
    mkdir -p "$EVIDENCE_DIR"
    cp "$RENDERED_LOG" "$EVIDENCE_DIR/rendered.log"
    echo "CLEANUP copied rendered log to $EVIDENCE_DIR/rendered.log"
  fi

  if [ -d "$SCRATCH_DIR" ]; then
    rm -rf "$SCRATCH_DIR"
    echo "CLEANUP removed scratch $SCRATCH_DIR"
  fi

  if [ -d "$EVIDENCE_DIR" ]; then
    echo "CLEANUP evidence retained at $EVIDENCE_DIR"
    ls -la "$EVIDENCE_DIR"
  else
    echo "CLEANUP no evidence directory yet: $EVIDENCE_DIR"
  fi
}

usage() {
  cat <<'EOF'
Usage:
  verify.sh doctor
  verify.sh launch
  verify.sh launch --rendered [main|battlefield]
  verify.sh drive <smoke|profile|difficulty|director|breathing|route|crowd|door|spawn|seeded-rng|respawn|playthrough-check|playthrough|ci> [playthrough args]
  verify.sh evidence
  verify.sh cleanup
EOF
}

main() {
  local cmd="${1:-}"
  shift || true
  case "$cmd" in
    doctor) cmd_doctor "$@" ;;
    launch) cmd_launch "$@" ;;
    drive) cmd_drive "$@" ;;
    evidence) cmd_evidence "$@" ;;
    cleanup) cmd_cleanup "$@" ;;
    -h|--help|help|"") usage; [ -n "$cmd" ] ;;
    *) usage; die "unknown command '$cmd'" ;;
  esac
}

main "$@"
