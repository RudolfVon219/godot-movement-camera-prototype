# Movement and profiles

Movement lets a player walk, sprint, jump, climb stairs and ramps, switch between a heavy and a light feel with Tab, and respawn after falling out of the world. The HUD status line shows the active profile, speed, and walking or sprinting state.

## Sub-features

- `move-walk` reaches the active profile's walk speed while `move_forward` is held.
- `move-sprint` reaches the active profile's sprint speed while `sprint` is held with move.
- `move-jump` leaves the ground; the light profile jumps higher than the heavy profile.
- `move-toggle` switches heavy and light with `toggle_profile` (Tab) and changes top speed, turn speed, and jump height.
- `move-terrain` walks up the gentle ramp and the stairs, and is blocked by the tall box.
- `move-respawn` returns the player to the start after falling below `kill_height`, or when `respawn` (R) is pressed.
- `move-hud` shows `Profile:`, `Speed:`, and walking/sprinting on the main HUD.

## How to get to it (user POV)

- Open the project and press F5. The main scene is `scenes/main.tscn`.
- Move with `W/Up, S/Down, A/Left, D/Right` relative to the camera.
- Hold `Shift` to sprint, press `Space` to jump, press `Tab` to toggle heavy / light, press `R` to respawn. On the battlefield, the survivor's respawn also restarts the encounter; see [battlefield combat](./battlefield-combat.md).
- Read the on-screen HUD help and the live status line.

## Driving it with smoke_test

Preconditions:

- `verify.sh launch` has imported the project and `verify.sh doctor` printed `DOCTOR PASSED`.
- `scenes/main.tscn`, `scenes/level.tscn`, `resources/heavy_profile.tres`, and `resources/light_profile.tres` are present.
- `Level/TestMarkers` in `scenes/level.tscn` still contains `OpenAreaA`, `OpenAreaB`, `OpenAreaC`, `RampApproach`, `StairsApproach`, and `BlockingBoxApproach`.

- **Load and stand.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive smoke`. The log contains `PASS  main scene loads`, `PASS  player lands and stands on the floor`, and `PASS  starts with the heavy profile`.
- **Walk and sprint.** The same smoke drive holds `move_forward`, then `move_forward` plus `sprint`, at `OpenAreaA`. The log contains `PASS  heavy walk reaches top speed` and `PASS  heavy sprint reaches top speed` with measured speeds next to the profile values (heavy walk `3.5`, heavy sprint `5.5` in the current resources).
- **Toggle profiles.** The smoke drive taps `toggle_profile`. The log contains `PASS  toggle_profile switches to the light profile`, `PASS  light walks faster than heavy`, `PASS  light turns faster than heavy`, `PASS  light jumps higher than heavy`, and `PASS  toggle_profile switches back to heavy`.
- **Terrain.** The smoke drive walks from `RampApproach` and `StairsApproach` and pushes into the tall box from `BlockingBoxApproach`. The log contains `PASS  player can walk up the gentle ramp`, `PASS  heavy player walks up the 7 stairs without jumping`, and `PASS  tall box blocks the player`.
- **Respawn.** The smoke drive places the player below the world. The log contains `PASS  falling out of the world respawns the player`.
- **HUD help.** The log contains `PASS  the HUD help label shows the generated help` and lists Move, Sprint, Jump, and Toggle heavy / light movement from the Input Map.
- **Proof.** Keep `$VERIFY_EVIDENCE_DIR/smoke.log` and `$VERIFY_EVIDENCE_DIR/smoke.exit`. Exit code is `0` and the log ends with `ALL CHECKS PASSED`.

Battlefield dodge is a different scene and a different action. Drive it from [battlefield-combat](./battlefield-combat.md), not from this main-scene recipe.

## Gotchas

- The player starts on the **heavy** profile. A light-speed assertion before Tab is the wrong profile.
- `Tab` is `toggle_profile`. The smoke test taps it with `Input.parse_input_event`; assigning `Player.profile` is not proof that Tab works. The smoke log does contain a separate `assigning Player.profile emits profile_changed exactly once` check; that line does not replace the Tab tap checks.
- Smoke places the body at named markers, then holds Input Map actions. If a marker is missing, the harness fails; do not weaken the check by hard-coding a `Vector3` in `tests/smoke_test.gd` (CI forbids that).
- Dodge (`C` / Right Mouse) is defined on the battlefield survivor, not on the main-scene player. Pressing C on `scenes/main.tscn` does not dodge.
- The heavy dodge slide on the battlefield is intentional. Do not retune `dodge_speed` or `dodge_duration` to make a movement check pass.
- `tests/run_godot_test.sh smoke_test.gd` takes about 45 seconds of simulated gameplay. Do not treat a truncated log as a pass.
