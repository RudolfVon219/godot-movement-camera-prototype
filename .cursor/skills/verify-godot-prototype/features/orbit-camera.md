# Orbit camera

The orbit camera lets a player look around with the mouse or the gamepad right stick, clamp pitch, zoom with the scroll wheel, and keep the camera in front of walls instead of clipping through them. The main HUD shows the current camera distance.

## Sub-features

- `cam-look` changes yaw from mouse look.
- `cam-pitch` clamps pitch to the rig's min and max.
- `cam-zoom` zooms in on wheel up and out on wheel down, and clamps to min/max distance.
- `cam-wall` pulls the camera in when a wall sits behind the player.
- `cam-hud` shows `Camera distance:` on the main HUD.

## How to get to it (user POV)

- Open the project and press F5 (`scenes/main.tscn`). The mouse is captured.
- Move the mouse to look around. Pitch stops at the configured limits.
- Push the right stick to look around (`camera_left/right/up/down`, `gamepad_look_speed` 2.5 rad/s). It works whether or not the mouse is captured.
- Zoom with D-pad up / down as well as the wheel.
- Scroll the mouse wheel up to zoom in and down to zoom out.
- Walk near the south boundary wall so the camera sits between the player and the wall; the camera moves closer instead of going through the wall.
- Press `Escape` to release the mouse; click to capture it again.

## Driving it with smoke_test

Preconditions:

- `verify.sh launch` and `verify.sh doctor` have succeeded.
- `scenes/camera_rig.tscn` and `Level/TestMarkers/SouthWallCameraTest` exist.
- The smoke harness is the camera driver: it calls `CameraRig.look` and sends mouse-wheel events, matching look and zoom.

- **Open space distance.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive smoke`. After the player stands at `OpenAreaA`, the log contains `PASS  camera at full distance in open space`.
- **Look and pitch.** The smoke drive applies look deltas. The log contains `PASS  mouse look changes the camera yaw`, `PASS  pitch is clamped to the minimum`, and `PASS  pitch is clamped to the maximum`.
- **Zoom.** The smoke drive sends wheel-up and wheel-down events, then zooms to the limits. The log contains `PASS  scroll wheel up zooms in`, `PASS  scroll wheel down zooms out`, `PASS  zoom is clamped to the minimum`, and `PASS  zoom is clamped to the maximum`.
- **Wall collision.** The smoke drive stands at `SouthWallCameraTest` with the camera behind the player. The log contains `PASS  camera is pulled in by a wall behind the player` and reports actual distance less than desired distance.
- **Start pitch.** The log contains `PASS  the camera starts at start_pitch_degrees`.
- **Proof.** `$VERIFY_EVIDENCE_DIR/smoke.log` contains those PASS lines, exit code `0`, and `ALL CHECKS PASSED`. The HUD camera distance is a rendered observation; headless smoke proves the same distances numerically.

## Gotchas

- Right-stick look is checked by `tests/respawn_revive_input_test.gd` (B-T8), which sends fake right-stick events.
- Mouse look only applies while `Input.MOUSE_MODE_CAPTURED`. After Escape, look deltas do nothing until the player clicks.
- Zoom is smoothed. Assert the desired distance after wheel events (`get_desired_distance`), and allow the spring arm time to settle before asserting actual distance.
- The south-wall check needs `SouthWallCameraTest`. If that marker is missing, report the missing precondition in this file; do not drop the wall-collision check.
- Headless Godot has no visible window. Camera proof on CI is the smoke log, not a screenshot. Use `verify.sh launch --rendered main` only when a display capture is required.
- On this VM the game window title is `Godot Movement and Camera Prototype (DEBUG)`. Wait for that title before capturing. A screenshot taken at engine-banner time can show the desktop instead of the level and HUD.
- Battlefield uses the same `CameraRig` scene. Gate closet visibility depends on camera facing; a camera that is not looking down the route changes ambush loads. See [battlefield-combat](./battlefield-combat.md).
