# Breathing and safe room

On the battlefield the survivor can hold B to catch their breath and slowly regain health, and can stand in the safe room at the north end of the route to pause spawns and heal. The combat HUD shows breath rate and cap, and health.

## Sub-features

- `breath-windin` requires holding `breathe` through a 0.75 s wind-in before health returns.
- `breath-recover` restores health while `breathe` is held, the survivor is not sprinting, dodging, downed, or just hit, and health is below the cap.
- `breath-stop` ends recovery when the key is released, sprint is held, a dodge starts, or a hit lands.
- `breath-cap` stops at the current cap (baseline 70% of max health).
- `safe-enter` switches the director to SAFE, stops spawns, and drains stress.
- `safe-heal` restores health while standing in the safe room (not while downed).
- `safe-exit` leaves SAFE and returns pacing to RELAX.

## How to get to it (user POV)

- Run `scenes/battlefield.tscn` (F6).
- Hold `B` (gamepad Y / triangle) while not sprinting. The survivor slows to a near standstill. After a short wind-in, health comes back until the cap. The HUD Breath line shows the rate and cap. The README controls table does not list `B`; the binding lives in the Input Map (`breathe`) and the Adaptive difficulty / Breathing section of the README.
- Release `B`, sprint, dodge, or take a hit to stop breathing.
- Walk north into the green safe room behind the narrow doorway. Spawns pause and health slowly returns. Leave the room to hand pacing back.

## Driving it with breathing_test and smoke_test

Preconditions:

- `verify.sh launch` and `verify.sh doctor` have succeeded.
- Battlefield scene contains nodes `Survivor`, `Director`, and `SafeRoom`.
- Input Map action `breathe` is bound to physical key B.

- **Hold breathe.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive breathing`. The harness loads the battlefield, lowers health, and holds `Input.action_press("breathe")`. The log contains `PASS no health comes back during the wind-in` and `PASS holding breathe past the wind-in gives health back`.
- **Near standstill.** The same log contains `PASS breathing slows the survivor to a near standstill`.
- **Release and interrupt.** The log contains `PASS releasing breathe stops the regen`, `PASS taking a hit interrupts breathing`, `PASS no regen while still reeling from the hit, even with breathe held`, and `PASS breathe does nothing while sprint is held`.
- **Cap.** The log contains `PASS breathing stops at the cap`.
- **Safe room.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive smoke`. The log contains `PASS  entering the safe room switches the director to SAFE`, `PASS  no spawns while in the safe room`, `PASS  the safe room heals the survivor`, and `PASS  leaving the safe room hands pacing back (RELAX)`. The HUD pass includes `Director: SAFE`.
- **Playthrough breaths.** A profile playthrough may stop to breathe. `RESULT` reports `breaths`, `breath_hp`, `breath_rate`, and `breath_cap`. Drive with `.cursor/skills/verify-godot-prototype/verify.sh drive playthrough -- --scenario=walk --seed=1 --duration=12 --gateroute --profile=skilled` when breath counts are the claim. A 12-second walk with no profile often reports `breaths: 0`; that is not a breathing failure.
- **Proof.** `$VERIFY_EVIDENCE_DIR/breathing.log` prints `ALL CHECKS PASSED`. `$VERIFY_EVIDENCE_DIR/smoke.log` contains the safe-room PASS lines.

## Gotchas

- Breathing does nothing on `scenes/main.tscn`. The main player has no breathe handling.
- `tests/smoke_test.gd` checks the Input Map for move/jump/sprint/dodge and does **not** assert that `breathe` exists. Prove the hold-B path with `verify.sh drive breathing`, not with the smoke input-map loop.
- The README controls table omits `B`. Do not treat that omission as a missing action; confirm `breathe` in `project.godot`.
- Wind-in is 0.75 s. A tap of B is not enough for health to move.
- Sprint, dodge, downed, and post-hit grace all block breathing. Holding B while sprinting is not a regen proof.
- Breathing cannot refill to full health. Baseline cap is 70% of max. Safe-room heal is the path that can continue recovering.
- Adaptive difficulty changes breath rate and cap. Baseline numbers apply at level 0 and with adaptation off. See [adaptive-difficulty](./adaptive-difficulty.md).
- `tests/breathing_test.gd` disables enemies, allies, gates, and the director (`director.active = false`) so the breathe action can be observed in isolation. That is harness setup. The action under test is still `breathe`.
- Smoke heals in the safe room by placing the survivor inside after lowering health. If `SafeRoom` is missing from the scene, report that missing precondition; do not skip the heal check.
- Enemies can still walk into the safe room. A heal check is about health rising and director phase SAFE, not about an empty room.
