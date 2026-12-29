# Godot Movement and Camera Prototype

A small, generic third-person movement and orbit-camera test for **Godot 4**, written in GDScript. It is a starting point for character controllers: a capsule player, a camera that does not clip into walls, and a test level built entirely from primitive shapes.

![Screenshot of the test level with the HUD](docs/screenshot.png)

## Features

- **Character controller** (`CharacterBody3D`): camera-relative walk, sprint, jump and gravity, plus automatic step-up over low ledges such as stairs.
- **Two movement feels** from one script. Press `Tab` to switch between a *heavy* profile (slow, stiff, low jump, little air control) and a *light* profile (fast, agile, high jump). Each feel is a `MovementProfile` resource with exported parameters, so you can tune it in the Inspector:
  - top speed (walk and sprint)
  - acceleration and deceleration
  - turn rate
  - air control
  - jump velocity and gravity scale
- **Orbit camera** on a `SpringArm3D`: mouse look and right-stick look with pitch limits, scroll-wheel zoom with smoothing, and collision so the camera moves in front of walls instead of going through them.
- **Test level** from primitives: floor and boundary walls, boxes of different sizes for scale, stairs, a gentle and a steep ramp, a raised platform, jump blocks of increasing height, a tunnel and some pillars for camera-collision testing. A small grid shader makes speed and scale easy to read.
- **On-screen HUD** with the controls and a live status line (active profile, speed, camera distance).
- **Combat and pacing slice** in a separate greybox scene, `scenes/battlefield.tscn` (see [Battlefield slice](#battlefield-slice)). The playable character survives by moving, not fighting: creature enemies hunt them, armed NPC allies fight back, and a pacing director decides when the pressure comes.
- **Headless test** that checks the behaviour above automatically.

## Controls

| Keyboard / mouse | Gamepad (Xbox / PlayStation) | Action |
| --- | --- | --- |
| `W/Up, S/Down, A/Left, D/Right` | Left stick | Move (relative to the camera) |
| `Shift` | Left shoulder (LB / L1) | Sprint |
| `Space` | A / cross | Jump |
| `C/Right Mouse Button` | B / circle | Dodge (battlefield scene only) |
| `B` | Y / triangle | Catch breath (battlefield scene only) |
| `E` | X / square (press, then hold) | Revive a downed ally nearby: press, then hold (battlefield scene only) |
| `Tab` | Back / share (View / Create) | Toggle heavy / light movement |
| Mouse | Right stick | Look around |
| `Mouse Wheel Up, Mouse Wheel Down` | D-pad up / D-pad down | Zoom camera in / out |
| `R` | Start / options (Menu / Options) | Respawn at the start and restart the battlefield encounter |
| `Escape` | none | Release the mouse (click to capture it again) |

Gamepad sticks use a deadzone of 0.2. The right stick turns the camera at `gamepad_look_speed` (2.5 rad/s at full deflection, set on the CameraRig) and works whether or not the mouse is captured.

All actions are defined in `project.godot` under the Input Map, so they can be rebound in *Project > Project Settings > Input Map*. The on-screen help is built from the Input Map at startup, and `tests/smoke_test.gd` fails when a key in this table no longer matches it.

## How to run

1. Install **Godot 4.4 or newer** (standard build, no .NET needed) from <https://godotengine.org/download>.
2. Clone this repository:
   ```
   git clone https://github.com/RudolfVon219/godot-movement-camera-prototype.git
   ```
3. Open Godot, choose **Import**, and select `project.godot` in the cloned folder.
4. Press **F5** (Run Project). The main scene is `scenes/main.tscn`.

The project uses the **Compatibility** renderer so it runs on almost any GPU.

### Godot version

Developed and tested with **Godot 4.7.2 stable** (Linux). The project does not use anything newer than Godot 4.4 as far as I know (script `.uid` files and physics interpolation), so 4.4 and later should work, but versions other than 4.7.2 have not been tested.

### Run the automated test

From the project root, with a Godot 4 binary on your path (or substitute the path to it):

```
godot --headless --path . --import
godot --headless --path . --script res://tests/smoke_test.gd
```

CI runs that smoke test through `tests/run_godot_test.sh`, plus `profile_test.gd`, `difficulty_test.gd`, `director_test.gd`, `breathing_test.gd`, `route_test.gd`, `crowd_arena_test.gd`, `safe_room_door_test.gd`, `spawn_kill_test.gd`, `seeded_rng_test.gd`, `respawn_revive_input_test.gd` and `tests/check_playthrough.sh`.

The test runs about 45 seconds of simulated gameplay in real time and prints `PASS` or `FAIL` per check. The exit code is `0` when everything passes. It checks that:

- all input actions exist
- the main scene loads
- walk and sprint reach their configured speeds
- the heavy and light profiles differ in top speed, turn speed and jump height
- the player can climb the stairs and the ramp, and a tall box blocks the player
- mouse look and pitch limits work
- the camera actions for right-stick look exist
- scroll-wheel zoom works and is clamped
- a wall behind the player pulls the camera in
- falling out of the world respawns the player
- the Health component, dodge timing and director spawn-distance invariants hold
- the battlefield scene loads and its navmesh bakes
- an enemy spots the survivor, reaches CHASE and closes in on the navmesh
- a telegraphed strike damages and staggers the survivor; post-hit grace blocks a second hit
- dodge i-frames block damage (a direct hit and a real enemy strike), then end; dodge has a cooldown
- lethal damage downs the survivor and an ally revives them
- allied fire hits, staggers and kills an enemy
- the director goes BUILD_UP -> PEAK -> RELAX -> BUILD_UP, spawns during build-up and not while relaxing
- the crescendo trigger forces a PEAK and sends a hunting wave; the safe room pauses spawns and heals
- the debug HUD shows the downed state, director phase and stress
- ambush gates: dormant enemies load out of the camera's view, nothing attacks before the strike trigger, a strike fires once with full windups, no gates run during RELAX or in the safe room, backtracking unloads, and the same seed picks the same live gates

## Battlefield slice

Open `scenes/battlefield.tscn` and press **F6** (Run Current Scene). Everything is greybox and generic.

The route runs from the start (south) to a safe room (north):

1. **Start**: the survivor and two allied fighters (blue). An enemy patrols the first stretch.
2. **Main route** with low walls, crates and pillars for cover, and a **short side branch** (green walls) that leaves and rejoins the main route.
3. **Alarm prop** (red box): touching it sets off a loud noise, which is a **crescendo**. The director forces a PEAK and sends a wave of hunters.
4. A heavier **Brute** guards the last stretch.
5. **Ambush gates**: three wall-and-lintel gates across the route (the last one just before the safe room). Which ones are live this run is decided by the director.
6. **Safe room** (green, behind a narrow doorway): no spawns while inside, stress drains and health slowly returns.

How the pieces work:

- **Health / Hitbox / Hurtbox** (`scripts/combat/`): `Health` holds hit points and emits `damaged`, `died`, `healed` and `health_changed`. A `Hitbox` (Area3D) damages each overlapping `Hurtbox` once per swing while `active`. A `Hurtbox` forwards the hit to its `Health` and emits `hit_received` so its owner can react. Hitscan weapons call `Hurtbox.take_hit()` directly.
- **Survivor** (`scripts/survivor.gd`) extends `Player` without changing it: dodge with i-frames and a cooldown, stagger or knockdown when hit, a short grace period after a hit, a downed state with a slow crawl and a bleed-out timer, and loud footstep noise while sprinting (14 m by default, rebalanced from 26 m; walking is silent).
- **Enemy** (`scripts/ai/enemy.gd`): chases at `chase_speed` (6.0), or 0.8x of that (`sprint_chase_factor`) while the target is sprinting, so a sprinter can hold distance but a walker is caught. IDLE / PATROL, INVESTIGATE (noises), CHASE, WINDUP -> STRIKE -> RECOVER, STAGGER, DEAD, on a `NavigationAgent3D`. During the windup an orange orb grows over its head and the strike area lights up red on the ground. It stops turning halfway through, so a sideways dodge works. The **Brute** (`scenes/brute.tscn`) is the same script with bigger, slower values.
- **AllyFighter** (`scripts/ai/ally_fighter.gd`): follows the survivor, shoots the closest visible enemy (hitscan, with a tracer), revives the downed survivor when no enemy is close, and gets back up a while after being downed. The survivor can also revive a downed ally (see Ally revive).
- **Director** (`scripts/ai/director.gd`): BUILD_UP -> PEAK -> RELAX, plus SAFE. Stress rises with damage taken and with enemies chasing nearby, and falls otherwise. Spawns come from `SpawnPoints` markers inside a distance window that `SightCheck` finds hidden from the camera at three heights. `Spawn3` sits on the approach side of Gate1 at (6, 0.1, -42.5), clear of `Gate1WallR`. Any noise at least `crescendo_loudness` wide starts a crescendo. During BUILD_UP every sprint footstep also pulls the next spawn closer by `noise_spawn_pull` seconds, so sprinting brings the threat sooner while walking does not (0.3 s by default). The director draws spawn points, brute rolls and the gate plan from its own `RandomNumberGenerator`, seeded by `spawn_seed` (0 = a new random seed each run). The same `spawn_seed` gives the same spawns, brutes, gate plan and closet order, whatever the global RNG does. Each gate shuffles its closets with its own generator seeded from that plan, and a gate without a director makes its own. Assigning `spawn_seed` during a run replans the gates and removes their dormant enemies; awakened enemies and gates that already fired or were skipped stay as they are. Gate and closet seeds use the fixed mixer in `scripts/seed_mix.gd`. `tests/seeded_rng_test.gd` checks this, and CI fails if gameplay scripts call the global `randf()`, `randfn()`, `randi()`, `randomize()`, `seed()`, `pick_random()` or `.shuffle()`.
- **Gate** (`scripts/battlefield/gate.gd`): a gate across the route with two exported trigger distances. When the survivor is on the approach side and within `load_distance` (about 30 m), the gate fills its hidden `Closets` markers with dormant enemies (`Enemy.AMBUSH`: crouched, ignoring noise and sight, growling every few seconds as a hint). A closet is used only if it is at least `min_load_distance` away and `SightCheck` finds it hidden from the camera at three heights, so the gate keeps retrying until one is. At `strike_distance` (about 6 m) the enemies spring: after a short `spring_delay` they chase and attack through the normal windups, so there is no unavoidable hit. If the survivor backs off beyond `unload_distance` the dormant enemies are removed and the gate resets. A gate that has fired is done until the survivor respawns. Shooting a dormant enemy wakes it.
- **Gate planning**: at the start of a run the director draws which gates are live (`min_live_gates`..`max_live_gates`, 2 to 3 of the 3 gates by default) and how many enemies each sends (`gate_min_enemies`..`gate_max_enemies`) from a seeded RNG (`gate_seed`: a nonzero value overrides `spawn_seed`; 0 derives it from `spawn_seed` through the director's own RNG). The same seed gives the same plan. At load time the count is scaled down with stress (`gate_stress_scale`) and capped by `max_alive`, and nothing loads or strikes during RELAX or in a safe room. The debug HUD lists each gate's state.
- **Respawn reset**: after bleed-out, pressing `R`, or falling out of the world, the survivor emits `Survivor.respawned` and the director restarts the encounter. Stress returns to 0, the director starts a fresh BUILD_UP with the initial spawn delay, enemies spawned by the director and gates are removed, level-placed enemies return to their starting positions with full health (including enemies that died), and gates return to IDLE with this run's gate plan. The director then emits `run_reset`. Adaptive difficulty and the performance record carry over. Reviving a downed survivor does not reset the encounter. Allies, the one-shot alarm and the safe-room door are not reset by the director. `tests/respawn_revive_input_test.gd` checks this.
- **Ally revive** (`scripts/battlefield/ally_revive.gd`): press `interact` (`E`, gamepad X / square) while the survivor is free and a downed ally is within `radius` (1.8 m, flat distance) to start reviving the closest such ally, then keep holding `E`. Each revive needs its own fresh press: a press made out of range or while not free is used up, and keeping `E` held never starts a revive later, such as when walking into range, after a respawn, or after a revive completes or is cancelled. The ally picked at the start stays the target until the revive ends, even if another downed ally is closer. A revive also works inside a safe room. After `hold_time` (3.0 s) the ally gets up with `recover_health_fraction` of its health (the same as its own recovery), stands upright and follows again. Releasing the key, leaving range, being hit, dodging, staggering, going down, respawning (bleed-out, `R` or falling out of the world) or the ally getting up on its own cancels the revive and resets its progress. A respawn leaves allies where they are, so a downed ally stays downed, and a hit, a dodge or a respawn cancels a revive at once, before the next physics tick. Holding `interact` does not stop breathing. Allies still get up on their own after `recover_time`, so a solo survivor is never stuck. The combat HUD shows a prompt when a downed ally is in range and `Reviving ally: NN%` during a revive. `tests/respawn_revive_input_test.gd` checks this.
- **NoiseBus** (`scripts/combat/noise_bus.gd`): `NoiseBus.emit(tree, origin, radius, source)` tells every listener in range. Enemies investigate; the director listens for crescendos.
- The navmesh is baked from the level's static colliders when the scene starts (`scripts/battlefield/battlefield.gd`).

Physics layers (also named in *Project Settings > Layer Names > 3D Physics*): 1 world, 2 player, 3 enemy, 4 ally, 5 player hurtbox, 6 enemy hurtbox, 7 ally hurtbox, 8 trigger. `scripts/combat/layers.gd` has the same values as constants.

### Playthrough bot and human-like profiles

`tests/playthrough.gd` drives the survivor through the battlefield headless and prints one `RESULT` JSON line (hits, downs, `wipe`, `safe_time`, gate and profile metrics):

```
godot --headless --path . --fixed-fps 60 --script res://tests/playthrough.gd -- --scenario=walk --seed=1 --gateroute
```

Flags: `--scenario=sprint|walk|hold`, `--seed=N`, `--duration=S`, `--nododge`, `--smartdodge`, `--gateroute`, `--via=x,z`, `--replan`, `--trace[=N]`, `--set=Node:prop=value`, `--eset=prop=value`, and:

- `--profile=novice|casual|competent|skilled` makes the bot and the allies play more like people of that skill (ranges in `tests/bot_profiles.gd`; many are inferred starting values):
  1. a reaction delay (about 1-3 s) after a threat is first seen (on screen with a clear line, or within 3 m) before the bot dodges it, and before an ally's first shot at a new target;
  2. hesitation before gate openings and sharp corners, and a cautious mood after the bot goes down or both allies are down at once (no sprinting, stop-and-go advance, more hesitation);
  3. allies wait before starting a revive (longer when far away or fighting), the bot sometimes strays off the line once per route section, waits for the team to close up while cautious, and the skilled bot pushes on to the goal instead of waiting (abandonment).
- `--profile-stage=1..6` enables only the features up to that stage (default 5). Stage 6 is opt-in spacing discipline: allies follow closer and the bot waits up to 3 s for a standing ally, tighter for higher skill. In 2x45 runs it made the profiles more alike, so it is off by default. Stage 5 adds ally callouts: when an ally targets a threat the bot has not seen, it calls it out with a per-profile chance after a per-profile delay, and the bot then counts it as seen. Stage 4 adds awareness: off-screen threats inside a per-profile hearing radius are noticed with a per-profile chance and an extra delay, and check-behind glances (rare for novice, frequent for skilled) spot nearby threats in the open.
- `--botseed=N` seeds the profile RNG (default derived from `--seed`).

Without `--profile` the bot is unchanged: the profile code draws no random numbers and sets no node property, and the new `AllyFighter` timing exports (`reaction_delay`, `revive_delay_near`, `revive_delay_busy`) default to zero. A run is repeatable: the same flags give the same RESULT line, including when many runs share the CPU, because the harness turns off the async navigation iterations (map and region) so the baked navmesh reaches the map on the same physics frame; RESULT reports the map iteration ids of the first frames as `nav_iterations`. Different seeds still differ a lot, so compare arms over at least 2x45 seeds and treat about 5 downs per 45 runs as noise. A flag given twice takes its last value.

`tests/profile_test.gd` and `tests/check_playthrough.sh` check the profiles, that a run without a profile reports no profile activity, that the flags a case passes reach the run, and that runs repeat exactly (two in a row, and 32 at once, 8 at a time). `tests/route_test.gd` checks the helpers (`tests/route_follow.gd`) the bot uses to skip waypoints a dodge or knockback carried it past: the route direction is measured over 8 m of path, not over the leg to the next point, which can be centimetres long. The same helpers drop a stray target the survivor has been carried past, and pick the dodge side that returns toward the route line when both sides are across the route. CI runs all three.

### Adaptive difficulty

The director estimates how well the survivor is coping and moves a difficulty level between -1 (easiest) and +1 (hardest); 0 is the baseline, the director's exported values unchanged.

- **Signals** (`scripts/ai/player_performance.gd`): smoothed damage taken per second, current health, progress toward the safe room, going down, and dodges that are or are not followed by a hit. The estimate rises slowly and falls fast. While the survivor is in a safe room, the director keeps the goal-distance baseline current without changing the performance estimate.
- **Levers** (`scripts/ai/difficulty_tuning.gd`, one resource with every number): spawn interval, peak length, relax length, the alarm's forced peak length, enemies alive at once, gate size and brute chance (enemy count and timing only), the downed bleed-out time, plus how fast breathing gives health back and how far it can refill. Enemy damage, attack windups and the survivor's movement and dodge are never touched, and the director never heals.
- **Breathing** (`Survivor`, Breathing group): hold **B** (gamepad Y / triangle) while not sprinting, dodging, downed or just hit. The survivor slows to a near standstill (0.6 m/s); after a 0.75 s wind-in it regains health, up to a cap. Both depend on performance through the director's difficulty level: 3 HP/s up to 70% of max health at level 0 (and with adaptation off), 4 HP/s up to 80% for struggling players (level -1), and 2.25 HP/s up to about 57% for players cruising (level +1), interpolated in between and never above 4 HP/s or 80%. Releasing, sprinting, dodging or taking a hit stops it. The HUD shows the current rate and cap; the playthrough RESULT reports `breath_rate` and `breath_cap`. Signals `breathing_started`, `breathing_recovering` and `breathing_stopped` are the hooks for a breathing sound (none yet).
- **Time for struggling players:** the level also buys time, never extra enemies. At level -1 the minimum relax pause between waves is x2.0, normal peaks are x0.5, the alarm's forced peak is x0.7 and a downed survivor bleeds out after 1.5x as long (67.5 s instead of 45 s). At level 0, and with adaptation off, all of these are x1. At level +1 they move modestly the other way: relax x0.85, peaks x1.15, alarm peak x1.1, bleed-out x0.9. The post-hit grace window is not scaled, because it would act as damage avoidance rather than time. The HUD shows the current relax and bleed-out multipliers; RESULT reports `relax_scale` and `bleed_out_scale`.
- **Bounds:** the level is clamped to `min_level`..`max_level`. It rises by at most 0.01 per second and falls by at most 0.08 per second, so changes are gradual.
- **Switch:** `Director.adaptive` (export), or the project setting `game/difficulty/adaptive` when present. The playthrough bot takes `--adaptive=on|off`, and RESULT reports `adaptive`, `difficulty_final`, `difficulty_mean`, `difficulty_min`, `difficulty_max` and `skill_estimate`. The combat HUD shows the level and the estimate.
- **Checks:** `godot --headless --path . --script res://tests/difficulty_test.gd` tests the estimate and the tuning resource. `tests/director_test.gd` tests the director itself: a struggling survivor lowers the level and a cruising one raises it, and that level moves the spawn interval, the gate wave size and the brute chance. It fails if the director ignores performance or any of those three levers is disconnected. CI runs both.

## Project layout

```
project.godot            Project settings and input map
scenes/
  main.tscn              Entry scene: environment, light, level, player, camera, HUD
  level.tscn             Test level built from primitive boxes
  player.tscn            CharacterBody3D with a capsule and a facing marker
  camera_rig.tscn        Node3D -> SpringArm3D -> Camera3D
  hud.tscn               Help text and status label
  battlefield.tscn       Greybox combat and pacing test route
  survivor.tscn          player.tscn plus Health, Hurtbox and the Survivor script
  enemy.tscn             Creature enemy with hitbox, hurtbox and windup tell
  brute.tscn             Heavier enemy variant (inherits enemy.tscn)
  ally_fighter.tscn      Armed NPC ally
  combat_hud.tscn        Debug HUD: health, state, dodge, director phase and stress
scripts/
  player.gd              Movement, jumping, step-up, profile switching
  movement_profile.gd    Resource with the tunable movement parameters
  camera_rig.gd          Mouse look, zoom, follow, collision setup
  hud.gd                 Status label updates
  survivor.gd            Player + dodge, hit reactions, downed state, breathing
  combat/                Health, Hitbox, Hurtbox, HitData, NoiseBus, Layers
  ai/                    Enemy, AllyFighter, Director, PlayerPerformance, DifficultyTuning
  battlefield/           Battlefield (navmesh bake), CrescendoTrigger, SafeRoom, CombatHud, Gate, SightCheck
resources/
  heavy_profile.tres     "Heavy" parameters
  light_profile.tres     "Light" parameters
shaders/grid.gdshader    World-space grid material for the level
tests/                   Headless harnesses: smoke, breathing, difficulty, director, profiles, route, playthrough
.cursor/skills/verify-godot-prototype/  Launch, doctor and drive helpers for the harnesses above
docs/screenshot.png      Screenshot used in this README
```

## Tuning tips

- Select `resources/heavy_profile.tres` or `resources/light_profile.tres` in the FileSystem dock and edit the values in the Inspector. Changes apply the next time you run the project.
- `Player` exports `gravity`, `max_step_height` and `kill_height`. Enemies and allies also export `kill_height` (default -25): an enemy that falls below it dies through its normal death path, and an ally is moved back to its leader, or to its spawn point if the leader has fallen too, keeping its state and health.
- `CameraRig` exports mouse sensitivity, pitch limits, zoom range and step, and follow smoothing.
- Combat tuning is exported with ranges, grouped in the Inspector: `Survivor` (Evade, Hit reactions, Downed, Noise), `Enemy` (Movement, Perception, Patrol, Attack, Stagger), `Hitbox` (damage, knockback), `AllyFighter` (Movement, Weapon, Support) and `Director` (Stress, Phases, Spawning, Crescendo, Noise, Safe room, Gates), `Gate` (distances, closets, enemy count) and the `Enemy` Ambush group.
- To add a third feel, create another `MovementProfile` resource and extend `Player._unhandled_input` to cycle through it.

## Known limitations

- Step-up is a simple approach: the body lifts over a low ledge and the floor snap settles it, so you may see a small bob on stairs.
- There are no animations or sound. The player is a capsule with a red box that shows which way it faces.
- Every gameplay action has a gamepad binding (see [Controls](#controls)). `Escape` (release the mouse) has no gamepad binding, and gamepad look has no keyboard binding.
- Battlefield: there is no finale set piece. The survivor revives a downed ally by pressing and holding `E` (gamepad X / square) nearby; allies also still get up on their own. Placeholder visuals and no animation or sound.

## License

[MIT](LICENSE), copyright 2026 RudolfVon219.
