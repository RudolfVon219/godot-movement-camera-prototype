# Godot Movement and Camera Prototype verification map

This directory is the maintained source for verifying the user-facing behavior of the Godot Movement and Camera Prototype. Read this index before driving, then use the matching feature file as the recipe.

## Baseline preconditions

- Work from the repository root of `godot-movement-camera-prototype`.
- Godot **4.7.2** is on `PATH` (same pin as `.github/workflows/smoke-test.yml`).
- Set a unique `VERIFY_RUN_ID` and keep evidence in `/tmp/verify-godot-prototype-evidence/$VERIFY_RUN_ID`.
- Run `.cursor/skills/verify-godot-prototype/verify.sh launch`, then `verify.sh doctor`, and require `DOCTOR PASSED`.
- Drive with the repo harnesses named in each feature file. Do not invent a second runner.
- Never drive a Godot process this verification run did not start.
- Do not change gameplay code, movement tuning, or the survivor dodge while verifying.

## Driving conventions

- Start every recipe from a freshly imported project unless its preconditions say otherwise.
- Prefer Input Map action names (`move_forward`, `toggle_profile`, `dodge`, `breathe`, `zoom_in`) over raw keycodes.
- Treat every command as literal. Keep quoted flags unchanged.
- Headless drives are the default. Use `verify.sh launch --rendered` only when a display proof is required.
- Serialize `tests/run_godot_test.sh` drives in one checkout; they share log filenames in the repo root.
- Restore nothing in the project tree: these harnesses do not persist player saves. Remove checkout `*.log` scratch during cleanup, and keep proof artifacts.

## Proof and skip reporting

- Capture the user action and the resulting state, not only a final PASS line.
- Headless proof includes the command, stdout/stderr, exit code, and `ALL CHECKS PASSED` or a playthrough `RESULT` JSON line.
- Count `PASS` / `FAIL` lines in the harness log.
- Record the feature ID and harness used with every artifact.
- Report an unreachable path with the attempted command and the unmet precondition.
- Do not report a skipped entry point as verified through a different path.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior. It then uses exactly four H2 sections in this order.

1. `Sub-features` lists short IDs with one line for each behavior.
2. `How to get to it (user POV)` lists every user entry point.
3. `Driving it with <harness>` starts with `Preconditions:` and uses labeled bullets that pair each user action with an exact command and observable result.
4. `Gotchas` lists traps that can waste or invalidate a verification run.

Keep implementation details out of the map. Name only user paths, stable handles, required state, commands, and observable proof.

## Features

- [Movement and profiles](./movement-and-profiles.md) covers camera-relative walk, sprint, jump, stairs and ramps, heavy/light Tab toggle, and respawn on the main test level.
- [Orbit camera](./orbit-camera.md) covers mouse look, pitch limits, scroll-wheel zoom, and wall collision.
- [Battlefield combat](./battlefield-combat.md) covers dodge, enemy chase and strikes, allies, director phases, the alarm crescendo, ambush gates, respawn reset, and the playthrough bot.
- [Breathing and safe room](./breathing-and-safe-room.md) covers hold-to-breathe health recovery and the safe-room heal / spawn pause.
- [Adaptive difficulty](./adaptive-difficulty.md) covers the difficulty level, time windows, breathing scale, and `--adaptive=on|off`.
