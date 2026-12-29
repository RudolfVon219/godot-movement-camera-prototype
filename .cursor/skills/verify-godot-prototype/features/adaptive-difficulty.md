# Adaptive difficulty

Adaptive difficulty watches how well the survivor is coping and moves a level between easiest (-1) and hardest (+1). The combat HUD shows the level, the skill estimate, and the current relax and bleed-out multipliers. Struggling players get more time and stronger breathing; cruising players get modestly tighter windows. Enemy damage, attack windups, and survivor movement and dodge are not difficulty levers.

## Sub-features

- `diff-baseline` starts near level 0 with adaptation on.
- `diff-struggle` lowers the level when the survivor keeps taking damage or goes down.
- `diff-cruise` raises the level when the survivor stays healthy and advances.
- `diff-levers` changes spawn interval, gate wave size, and brute chance with the level.
- `diff-time` scales relax length, peak length, alarm peak length, and bleed-out time; post-hit grace is not scaled.
- `diff-breath` scales breathing rate and cap with the level, never above 4 HP/s or 80% of max health.
- `diff-respawn` keeps the difficulty level, its minimum and maximum, and the performance record when the survivor respawns. Proof: `verify.sh drive respawn`.
- `diff-off` holds baseline when adaptation is off (`--adaptive=off` or `Director.adaptive`).
- `diff-hud` shows `Difficulty:` and `Time: relax x..., bleed-out x...` on the combat HUD.

## How to get to it (user POV)

- Run `scenes/battlefield.tscn` (F6). Adaptation is on by default.
- Play the route. Taking hits and going down eases the level over time; walking on untouched raises it. Changes are gradual.
- Read the combat HUD for `Difficulty: +0.00 (skill est. ...)` and the time multipliers.
- There is no dedicated player key to set the level. The playthrough bot can pass `--adaptive=on|off`.

## Driving it with difficulty_test, director_test, and playthrough

Preconditions:

- `verify.sh launch` and `verify.sh doctor` have succeeded.
- `tests/difficulty_test.gd` and `tests/director_test.gd` are present.
- Playthrough `RESULT` includes `adaptive`, `difficulty_final`, `difficulty_mean`, `difficulty_min`, `difficulty_max`, `skill_estimate`, `relax_scale`, `bleed_out_scale`, `breath_rate`, and `breath_cap`.

- **Estimate and curves.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive difficulty`. The log contains passes that a fresh estimate asks for the baseline, damage lowers the estimate, progress raises it, going down costs skill, and every lever stays inside its bounds. Time-lever passes include more relax and bleed-out time when struggling. The log prints `ALL CHECKS PASSED`.
- **Director on the battlefield.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive director`. The log contains `PASS: a new director starts adaptive, at the baseline level`, `PASS: a survivor who keeps getting hurt pulls the level down`, `PASS: a survivor who walks on untouched pushes the level up`, and lever passes for spawn interval, gate size, and brute chance. The log prints `ALL CHECKS PASSED`.
- **Breathing scale.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive breathing`. The log contains `PASS baseline (level 0): 3 HP/s up to 70%`, struggling and cruising cap passes, and `PASS with adaptation off, breathing is the baseline 3 HP/s up to 70%`.
- **Adaptation off.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive playthrough-check`. The log contains `PASS: --adaptive=off keeps the baseline difficulty`.
- **Live RESULT.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive playthrough -- --scenario=walk --seed=1 --duration=12 --gateroute --adaptive=on`. `$VERIFY_EVIDENCE_DIR/playthrough.result.json` has `"adaptive": true` and numeric difficulty fields. Repeat with `--adaptive=off` and require `"adaptive": false` and difficulty min/max of 0.
- **Proof.** Keep `difficulty.log`, `director.log`, `breathing.log`, `playthrough-check.log`, and the playthrough RESULT files.

## Gotchas

- The level rises slowly (at most 0.01 per second) and falls faster (at most 0.08 per second). A 12-second playthrough may barely move `difficulty_final`. Use `director_test` for "struggling lowers / cruising raises", not a short bot run.
- `--adaptive=off` is a playthrough flag. A rendered F6 session uses `Director.adaptive` (default true) unless the project setting `game/difficulty/adaptive` exists. This repo's `project.godot` does not set that key.
- `tests/director_test.gd` steps the director by hand and applies damage or moves the survivor to create struggle/cruise. That is the repo's director harness. Pair it with playthrough `--adaptive=off` when the claim is that a run flag reached the live scene.
- Difficulty never changes enemy damage, windups, or the survivor dodge. A dodge-distance change is not an adaptive-difficulty effect.
- Breathing numbers in this feature are the scaled rates. The hold-B path itself is [breathing-and-safe-room](./breathing-and-safe-room.md).
- HUD proof of the level needs a rendered battlefield or the smoke/HUD string checks. Headless director and difficulty logs are the CI proof.
