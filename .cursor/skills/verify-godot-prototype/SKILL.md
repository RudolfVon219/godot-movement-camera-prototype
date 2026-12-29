---
name: verify-godot-prototype
description: Launch, doctor, drive, and gather evidence from the Godot Movement and Camera Prototype (Godot 4 third-person movement, orbit camera, and battlefield slice) using this repo's headless harnesses. Use when verifying walk/sprint/jump, heavy/light profiles, camera look/zoom/collision, dodge, combat pacing, breathing, safe-room heal, or adaptive difficulty after a change.
---

# Verify the Godot Movement and Camera Prototype

This skill drives the public Godot 4 prototype in `RudolfVon219/godot-movement-camera-prototype`. The user-facing surfaces are:

1. The movement and orbit-camera test: `scenes/main.tscn` (F5 / Run Project).
2. The greybox battlefield slice: `scenes/battlefield.tscn` (F6 / Run Current Scene).

Read [features/README.md](features/README.md) before driving. Use the matching feature file as the recipe. Reuse this repo's Godot **4.7.2** pin and the existing harnesses (`tests/run_godot_test.sh`, `tests/check_playthrough.sh`, `tests/smoke_test.gd`, `tests/playthrough.gd`). Do not invent a second runner. Do not change gameplay code, tuning, or the survivor dodge.

The helper is `.cursor/skills/verify-godot-prototype/verify.sh`. Exact invocations are in **Helpers**.

## Launch

Work from the repository root. Put Godot 4.7.2 on `PATH` the same way CI does if `godot` is missing:

```bash
export PATH="$HOME/bin:$PATH"
GODOT_VERSION="4.7.2"
GODOT_ZIP_SHA512="9aa00f7a605200940bce3027a567b782f49bd8e940dd06ae9e987bd65aee1b1467edd56ed84fcdcbdd44354bf613bdbb4e5d2913e925850368e150c59ed54c65"
zip="Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip"
curl -fsSL -o "/tmp/${zip}" "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/${zip}"
echo "${GODOT_ZIP_SHA512}  /tmp/${zip}" | sha512sum --check
unzip -qo "/tmp/${zip}" -d /tmp
mkdir -p "$HOME/bin"
mv "/tmp/Godot_v${GODOT_VERSION}-stable_linux.x86_64" "$HOME/bin/godot"
chmod +x "$HOME/bin/godot"
godot --version   # must print 4.7.2.stable...
```

Isolate this run:

```bash
export VERIFY_RUN_ID="${VERIFY_RUN_ID:-$(date +%Y%m%d-%H%M%S)-$$}"
export VERIFY_EVIDENCE_DIR="${VERIFY_EVIDENCE_DIR:-/tmp/verify-godot-prototype-evidence/$VERIFY_RUN_ID}"
export VERIFY_SCRATCH_DIR="${VERIFY_SCRATCH_DIR:-/tmp/verify-godot-prototype-scratch/$VERIFY_RUN_ID}"
```

Headless launch (default; matches CI). This imports the project and is the ready state for every harness drive:

```bash
.cursor/skills/verify-godot-prototype/verify.sh launch
```

Equivalent raw command:

```bash
godot --headless --path . --import
```

Ready when import exits 0 and `.godot/` exists. The helper writes `$VERIFY_SCRATCH_DIR/ready`. Headless drives are short-lived: each `drive` starts its own Godot process and waits for it to exit. There is no long-lived headless server.

Rendered launch (optional; needs a display, typically `DISPLAY=:1` on this VM):

```bash
.cursor/skills/verify-godot-prototype/verify.sh launch --rendered main
.cursor/skills/verify-godot-prototype/verify.sh launch --rendered battlefield
```

Equivalent raw commands:

```bash
godot --path . --windowed --resolution 1280x720 --audio-driver Dummy
godot --path . --windowed --resolution 1280x720 --audio-driver Dummy --scene res://scenes/battlefield.tscn
```

Ready when the recorded pid is alive, `/proc/<pid>/cmdline` is Godot, a window titled `Godot Movement and Camera Prototype (DEBUG)` is mapped, **and** the Godot splash has finished. The helper `exec`s Godot so the recorded pid is the Godot process, not a wrapper subshell. The engine banner and even the window title appear before the level and HUD are on screen. With `xdotool` present, the helper waits for the title, then sleeps 3 seconds for the splash. If `xdotool` is missing, the helper prints a warning and falls back to the engine banner plus a short wait; that fallback does **not** confirm a mapped window. The helper records the Godot pid in `$VERIFY_SCRATCH_DIR/pids` and copies the rendered log to `$VERIFY_EVIDENCE_DIR/rendered.log`. If the window wait times out, the helper kills that recorded Godot pid before exiting. This VM has no ALSA card; without `--audio-driver Dummy`, Godot prints ALSA `ERROR` lines and falls back to the dummy driver. That fallback does not block the game window. Compatibility rendering on this VM uses Mesa llvmpipe.

Teardown: run **Cleanup**. Headless import leaves no process. Rendered launch leaves the pid the helper recorded.

Isolation / parallel runs:

- Concurrent runs need **separate checkouts**. Different `VERIFY_RUN_ID` values isolate scratch and evidence directories only. They do not isolate a shared checkout: `tests/run_godot_test.sh` writes `smoke_test.log` (and sibling `*.log` files) into the checkout root, so two drives of the same harness in one checkout overwrite each other.
- `.godot/` is a shared import cache in that checkout. Do not import and drive the same checkout from two agents at once, even with different `VERIFY_RUN_ID` values.
- `tests/check_playthrough.sh` already runs 32 playthroughs, 8 at a time, inside one checkout. That internal parallelism is supported. Do not start a second `check_playthrough.sh` beside it.
- Playthrough RESULT lines are repeatable for the same flags, including when many runs share the CPU, because `tests/playthrough.gd` turns off async navigation iterations.
- A rendered window owns the display. Do not start a second rendered instance on the same `DISPLAY`.
- Never drive a Godot process this run did not start.

## Doctor

One read-only check. Run it first, after launch, and again after any failed drive:

```bash
.cursor/skills/verify-godot-prototype/verify.sh doctor
```

It must print `DOCTOR PASSED`. It checks, without importing or running tests:

- Godot binary resolves and `godot --version` starts with `4.7.2`
- `project.godot` names this prototype and `run/main_scene` is `res://scenes/main.tscn`
- Required scenes, profiles, and harness files exist
- `tests/run_godot_test.sh` and `tests/check_playthrough.sh` are executable
- `python3` exists (`tests/check_playthrough.sh` parses `RESULT` JSON with it)
- After launch, `.godot/` is present
- Any pid this run recorded is still alive and `/proc/<pid>/cmdline` is Godot

If doctor fails, do not drive. Fix the missing binary, version, or checkout, then launch again.

## Drive

Doctor must have passed and launch must have imported the project. Drive with the helper, or with the raw harness commands below. Prefer the helper so logs land in the evidence directory.

| Handle | Command | Proves |
| --- | --- | --- |
| Movement, camera, battlefield smoke | `verify.sh drive smoke` | Input map, walk/sprint speeds, heavy vs light, stairs/ramp/block, camera look/zoom/collision, respawn, dodge i-frames, director phases, crescendo, safe room, ambush gates |
| Playthrough bot | `verify.sh drive playthrough -- --scenario=walk --seed=1 --duration=12 --gateroute` | Survivor walks the battlefield route under bot input; prints one `RESULT` JSON line |
| Playthrough profiles and repeats | `verify.sh drive playthrough-check` | No-profile bot unchanged, each profile runs, flags apply, RESULT repeats, `--adaptive=off` holds baseline |
| Breathing | `verify.sh drive breathing` | Hold `breathe` (`B`) after wind-in restores health; sprint/hit/release stop it |
| Adaptive estimate and curves | `verify.sh drive difficulty` | Performance estimate and difficulty levers stay in bounds |
| Director levers on the battlefield | `verify.sh drive director` | Struggling lowers the level, cruising raises it, spawn/gate/brute levers move |
| Bot profile tables | `verify.sh drive profile` | `novice\|casual\|competent\|skilled` ranges |
| Route helpers | `verify.sh drive route` | Playthrough waypoint skip / dodge-side helpers |
| Crowd avoidance | `verify.sh drive crowd` | RVO avoidance cuts enemy overlap, per-body radii, repeat determinism |
| Safe-room door | `verify.sh drive door` | Enemies and their strikes stay out of the safe room; survivor and allies pass through |
| Spawn3 and kill height | `verify.sh drive spawn` | Spawn3 clear of Gate1WallR and on the navmesh; enemies below `kill_height` die, allies return to their leader |
| Seeded RNG | `verify.sh drive seeded-rng` | Same `spawn_seed` repeats spawn points, brutes, gate plan and closet order regardless of the global seed, including mid-run reseeding and replay of a random seed; fixed mixer golden values; no global RNG in `scripts` |
| Respawn reset | `verify.sh drive respawn` | Bleed-out, manual `R` and falling out of the world reset the director, enemies and gates once; adaptive difficulty is kept; revival does not reset; holding `interact` (`E`) near a downed ally revives it after the hold time, and release, leaving range, a hit, a dodge, going down, a respawn or the ally's own recovery cancels it |
| Full CI suite | `verify.sh drive ci` | Every check in `.github/workflows/smoke-test.yml`. Static greps in `verify.sh` are coupled to that workflow and fail if a pattern drifts. |

Raw harness commands (same binaries CI uses):

```bash
godot --headless --path . --import
tests/run_godot_test.sh smoke_test.gd
tests/run_godot_test.sh profile_test.gd
tests/run_godot_test.sh difficulty_test.gd
tests/run_godot_test.sh director_test.gd
tests/run_godot_test.sh breathing_test.gd
tests/run_godot_test.sh route_test.gd
tests/run_godot_test.sh crowd_arena_test.gd
tests/run_godot_test.sh safe_room_door_test.gd
tests/run_godot_test.sh spawn_kill_test.gd
tests/run_godot_test.sh seeded_rng_test.gd
tests/run_godot_test.sh respawn_revive_input_test.gd
tests/check_playthrough.sh godot
godot --headless --path . --fixed-fps 60 --script res://tests/playthrough.gd -- --scenario=walk --seed=1 --gateroute --duration=12
```

`tests/run_godot_test.sh` fails if Godot exits non-zero, if the log has a `SCRIPT ERROR` or `ERROR:` line, or if the test does not print `ALL CHECKS PASSED`. `tests/check_playthrough.sh` prints `ALL PLAYTHROUGH CHECKS PASSED`.

Player-path driving uses Godot Input Map actions, not internal setters, whenever the harness already does that:

- `move_forward` / `move_back` / `move_left` / `move_right` (`W/Up`, `S/Down`, `A/Left`, `D/Right`)
- `sprint` (`Shift`), `jump` (`Space`), `toggle_profile` (`Tab`), `respawn` (`R`)
- `dodge` (`C` / Right Mouse) on the battlefield only
- `breathe` (`B`) on the battlefield only
- `interact` (`E`, press then hold) revives a downed ally on the battlefield only
- `zoom_in` / `zoom_out` (mouse wheel)
- Mouse look while the cursor is captured; `Escape` releases capture

`tests/smoke_test.gd` presses those actions (`Input.action_press`, `Input.parse_input_event`) after placing the body at named `Level/TestMarkers` in `scenes/level.tscn`. `tests/playthrough.gd` steers with `move_forward`, `sprint`, and `breathe` and auto-dodges. `tests/breathing_test.gd` holds `Input.action_press("breathe")`. Do not replace those with `Player.profile = ...` or `survivor.health.current = ...` when the claim is that a player action produced the result. Some harness checks still place bodies or call `apply_damage` to set up a fight; treat those as setup, and require the resulting player-visible state (speed, HUD text, health, director phase, `RESULT` fields).

Feature recipes: [features/](features/README.md).

## Evidence

Write proof under `$VERIFY_EVIDENCE_DIR` (default `/tmp/verify-godot-prototype-evidence/$VERIFY_RUN_ID`). That path is outside cleanup scope.

Capture, for every drive:

- The exact command (`*.cmd`)
- Combined stdout/stderr (`*.log`)
- Exit code (`*.exit`)
- The harness success line (`ALL CHECKS PASSED` or `ALL PLAYTHROUGH CHECKS PASSED`)
- For playthrough, the `RESULT` JSON (`playthrough.result.json`)

Proof standards:

- Exercise the real player path: Input Map actions, scene load, HUD text, `RESULT` fields. Do not treat an internal setter as proof that Tab, B, C, or mouse wheel works.
- Capture the action and the resulting state. Example: smoke log line `toggle_profile switches to the light profile` plus `light walks faster than heavy`. Example: breathing log line `holding breathe past the wind-in gives health back`. Example: playthrough `RESULT` with `scenario`, `seed`, `end_time`, `hits`, `dodges`, `safe_time`.
- Count `PASS` lines. A drive with any `FAIL` line is a failed proof even if a later line looks healthy.
- Rendered proof, when a display is available: keep `$VERIFY_EVIDENCE_DIR/rendered.log` and capture the mapped game window (title `Godot Movement and Camera Prototype (DEBUG)`) to `$VERIFY_EVIDENCE_DIR`. Wait until that title exists when `xdotool` is available. If `xdotool` is missing, do not treat the helper's banner fallback as proof that the window mapped. The HUD help, profile, speed, and camera distance must be visible on the main scene. Headless harness proof is the required path on CI.
- After cleanup, confirm the evidence directory still exists and still contains the drive logs.

List evidence:

```bash
.cursor/skills/verify-godot-prototype/verify.sh evidence
```

## Cleanup

Kill only processes this run started. Never kill by process name (`godot`, `Godot`, `pkill godot`).

```bash
.cursor/skills/verify-godot-prototype/verify.sh cleanup
```

Cleanup:

- Reads `$VERIFY_SCRATCH_DIR/pids` and kills a recorded pid only when `/proc/<pid>/cmdline` is Godot
- Removes harness logs the drive wrote into the checkout (`smoke_test.log`, `profile_test.log`, `difficulty_test.log`, `director_test.log`, `breathing_test.log`, `route_test.log`, `crowd_arena_test.log`, `safe_room_door_test.log`, `spawn_kill_test.log`, `seeded_rng_test.log`, `respawn_revive_input_test.log`)
- If a rendered log exists, copies `rendered.log` into `$VERIFY_EVIDENCE_DIR`, creating that directory if needed
- Removes `$VERIFY_SCRATCH_DIR`
- Retains `$VERIFY_EVIDENCE_DIR` when it exists
- Prints `CLEANUP evidence retained at ...` and lists the surviving files, or `CLEANUP no evidence directory yet` on a fresh/pre-launch cleanup
- Cleanup is idempotent: a missing evidence directory is not an error

After a drive, confirm evidence survived:

```bash
test -d "$VERIFY_EVIDENCE_DIR" && ls "$VERIFY_EVIDENCE_DIR"
```

Do not delete `.godot/` unless you are resetting a broken import; it is gitignored cache, not evidence.

## Helpers

`.cursor/skills/verify-godot-prototype/verify.sh` is executable. Invoke it from the repository root:

```bash
.cursor/skills/verify-godot-prototype/verify.sh doctor
.cursor/skills/verify-godot-prototype/verify.sh launch
.cursor/skills/verify-godot-prototype/verify.sh launch --rendered main
.cursor/skills/verify-godot-prototype/verify.sh launch --rendered battlefield
.cursor/skills/verify-godot-prototype/verify.sh drive smoke
.cursor/skills/verify-godot-prototype/verify.sh drive playthrough -- --scenario=walk --seed=1 --duration=12 --gateroute
.cursor/skills/verify-godot-prototype/verify.sh drive playthrough-check
.cursor/skills/verify-godot-prototype/verify.sh drive breathing
.cursor/skills/verify-godot-prototype/verify.sh drive difficulty
.cursor/skills/verify-godot-prototype/verify.sh drive director
.cursor/skills/verify-godot-prototype/verify.sh drive profile
.cursor/skills/verify-godot-prototype/verify.sh drive route
.cursor/skills/verify-godot-prototype/verify.sh drive ci
.cursor/skills/verify-godot-prototype/verify.sh evidence
.cursor/skills/verify-godot-prototype/verify.sh cleanup
```

`GODOT=/path/to/godot` overrides the binary. The helper looks up `godot` on `PATH`, then `$HOME/bin/godot`.
