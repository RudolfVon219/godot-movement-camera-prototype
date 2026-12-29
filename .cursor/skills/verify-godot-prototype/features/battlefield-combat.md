# Battlefield combat

The battlefield slice lets a player survive a greybox route by moving: dodge incoming strikes, let allied fighters shoot enemies, watch the pacing director change pressure, trigger the alarm crescendo, pass ambush gates, and reach the safe room. The combat HUD shows health, state, dodge cooldown, director phase, stress, and gate states.

## Sub-features

- `bf-load` loads `scenes/battlefield.tscn`, bakes the navmesh, and stands the survivor on the floor.
- `bf-dodge` starts a dodge with i-frames, then a cooldown; a downed survivor cannot dodge.
- `bf-enemy` lets an enemy spot the survivor, chase on the navmesh, telegraph a strike, and deal damage.
- `bf-ally` lets allied fighters hit, stagger, and kill an enemy, and revive a downed survivor.
- `bf-director` runs BUILD_UP -> PEAK -> RELAX -> BUILD_UP, spawning in build-up and not while relaxing.
- `bf-crescendo` fires once when the survivor touches the alarm, forces PEAK, and sends a hunting wave.
- `bf-gates` loads dormant enemies out of camera view, strikes once per life at close range, unloads on backtrack, and stays idle during RELAX or in the safe room.
- `bf-respawn` restarts the encounter after bleed-out, pressing `R`, or falling out of the world: stress 0, BUILD_UP, level-placed enemies restored, spawned enemies removed and gates IDLE. Adaptive difficulty carries over. Reviving the survivor keeps the current encounter.
- `bf-ally-revive` lets the survivor revive the closest downed ally within 1.8 m by pressing `interact` (`E`) and holding it for 3.0 s while free. Each revive needs a fresh press; keeping `E` held never starts a revive by itself. The target locks at the start, and a revive works inside a safe room. Release, leaving range, a hit, a dodge, going down, a respawn, or the ally getting up on its own cancels it. The revived ally has `recover_health_fraction` of its health. Proof: `verify.sh drive respawn`.
- `bf-playthrough` walks or sprints the route headless and prints one `RESULT` JSON line.

## How to get to it (user POV)

- Open `scenes/battlefield.tscn` and press F6 (Run Current Scene).
- Move with the same walk/sprint/jump/Tab controls as the main scene.
- Press `C` or Right Mouse Button to dodge. Dodge exists only in this scene.
- Follow the route north: start, main route with a side branch, alarm prop, brute, three ambush gates, safe room.
- Read the combat HUD for health, DOWNED, dodge cooldown, `Director:`, Stress, and Gates.

## Driving it with smoke_test and playthrough

Preconditions:

- `verify.sh launch` and `verify.sh doctor` have succeeded.
- `scenes/battlefield.tscn` loads and `NavigationRegion3D` can bake.
- For a repeatable route, pass `--seed=1 --gateroute` to playthrough.

- **Scene and navmesh.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive smoke`. The log contains `PASS  battlefield scene loads`, a navmesh polygon-count pass, and `PASS  survivor stands on the battlefield floor`.
- **Chase and strike.** The smoke drive lets the first enemy notice the survivor. The log contains `PASS  enemy spots the survivor and reaches CHASE`, `PASS  enemy strike damages the survivor`, and a post-hit grace pass.
- **Dodge.** The smoke drive calls the survivor dodge after a strike setup. The log contains `PASS  survivor can dodge`, `PASS  dodge grants invulnerability frames`, `PASS  i-frames end after the dodge`, and `PASS  dodge has a cooldown`. Player input for dodge is `C` / Right Mouse; the survivor reads `event.is_action_pressed("dodge")`.
- **Downed and revive.** The log contains `PASS  lethal damage downs the survivor`, `PASS  HUD shows the downed state`, and `PASS  an ally walks over and revives the downed survivor`.
- **Allies.** The log contains `PASS  allied fighters hit an enemy with hitscan fire` and `PASS  allied fire kills the enemy`.
- **Director.** The log contains `PASS  director starts in BUILD_UP`, `PASS  director spawns enemies during BUILD_UP`, `PASS  high stress moves the director to PEAK`, `PASS  PEAK fades to RELAX after peak_duration`, `PASS  no spawns while relaxing`, and `PASS  RELAX returns to BUILD_UP`.
- **Crescendo.** The log contains `PASS  walking into the alarm sets off the crescendo trigger`, `PASS  crescendo noise forces a PEAK`, and `PASS  a one-shot crescendo trigger fires only once`.
- **Safe room hand-off.** The log contains `PASS  entering the safe room switches the director to SAFE` and `PASS  leaving the safe room hands pacing back (RELAX)`. Healing details are in [breathing-and-safe-room](./breathing-and-safe-room.md).
- **Gates.** The log contains passes for three ambush gates, load on approach, dormant enemies out of camera view, strike once with full windups, no reload after fire, no load during RELAX or SAFE, backtrack unload, and same-seed gate plans. The HUD pass includes `Gate1: FIRED`.
- **Respawn reset.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive respawn`. The log contains passes for bleed-out, manual `R`, manual `R` while downed, falling out of the world, restored dead level enemies, repeated resets, unchanged adaptive difficulty and revival without a reset. It also contains the `B4` and `B-T7` passes for the survivor reviving a downed ally: the hold completes, release and leaving range cancel, and so do a dodge, a hit, going down, the ally's own recovery and a respawn. The log prints `ALL CHECKS PASSED`.
- **Playthrough route.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive playthrough -- --scenario=walk --seed=1 --duration=12 --gateroute`. The log contains one `RESULT` JSON line. `$VERIFY_EVIDENCE_DIR/playthrough.result.json` includes `scenario`, `seed`, `hits`, `dodges`, `end_time`, `gates_live`, and `safe_time`.
- **Playthrough contracts.** Run `.cursor/skills/verify-godot-prototype/verify.sh drive playthrough-check`. The log contains `ALL PLAYTHROUGH CHECKS PASSED`, including no-profile inactivity, each named profile, flag echo, repeatable RESULT, and unknown profile exit.
- **Proof.** Keep `smoke.log`, `playthrough.log`, and `playthrough.result.json`. Smoke must print `ALL CHECKS PASSED`. Playthrough must exit 0 and print `RESULT`.

## Gotchas

- Dodge is battlefield-only. The main scene has no `dodge` handling on `Player`.
- The survivor's heavy dodge slide is intentional. Do not change dodge distance or duration to make a route or smoke check pass.
- Smoke places the survivor at gate approaches and sometimes sets `health.invulnerable` during the gate strike observation. Those are harness setup steps. The observable results are still gate state, enemy state, health, and HUD text.
- Gate loads depend on camera facing and `SightCheck`. Closets the camera can see are not used. A playthrough without `--gateroute` may miss gate openings.
- `--seed=0` is not a playthrough flag default; playthrough `--seed` defaults to `1`. Director `gate_seed` `0` derives the gate plan from `spawn_seed`; when `spawn_seed` is also `0`, each rendered run picks a new random seed, so two F6 sessions can arm different gates.
- `tests/check_playthrough.sh` already runs many Godot processes. Do not start a second copy in the same checkout.
- The safe-room door barrier (enemy-only physics layer 9) keeps enemies out of the safe room, and enemies drop a target that is inside. Safe-room proof also includes `verify.sh drive door`.
- `Spawn3` is at (6, 0.1, -42.5), clear of `Gate1WallR`, and every spawn marker and gate closet fits a brute capsule. Enemies and allies that fall below `kill_height` (-25) are handled: the enemy dies, the ally returns to its leader. Proof: `verify.sh drive spawn`.
- There is no finale set piece. Do not fail verification for that missing piece.
