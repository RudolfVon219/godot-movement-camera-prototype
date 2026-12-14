class_name DifficultyTuning
extends Resource
## All the numbers behind the director's adaptive difficulty, in one place.
##
## The director keeps a difficulty level between -1 and +1. Level 0 is the baseline: the
## director's own exported values, unchanged. Each lever below gives a multiplier at level -1
## (easiest) and at level +1 (hardest); in between the multiplier is interpolated linearly
## through 1.0 at level 0. Only how many enemies come and when is tuned, plus how fast breathing
## gives health back. Enemy damage and attack windups, and the survivor's movement and dodge,
## are never touched.

@export_group("Level bounds")
## Lowest difficulty level the director may reach (-1 = the full "easy" multipliers).
@export_range(-1.0, 0.0, 0.05) var min_level: float = -1.0
## Highest difficulty level the director may reach (+1 = the full "hard" multipliers).
@export_range(0.0, 1.0, 0.05) var max_level: float = 1.0
## Fastest the level may rise (harder), in levels per second, so changes are gradual.
@export_range(0.001, 1.0, 0.001) var max_level_rise_rate: float = 0.01
## Fastest the level may fall (easier), in levels per second. Faster than rising: relief should
## arrive while it still helps, pressure can build slowly.
@export_range(0.001, 1.0, 0.001) var max_level_fall_rate: float = 0.08

@export_group("Performance model")
## Damage per second (smoothed) that counts as clearly struggling.
@export_range(0.1, 50.0, 0.1) var struggle_damage_rate: float = 3.0
## Seconds over which the damage rate is smoothed.
@export_range(1.0, 120.0, 0.5) var damage_window: float = 20.0
## Seconds for the skill estimate to rise toward better evidence while the survivor is engaged.
## Slow on purpose: a few quiet seconds in a fight are weak evidence of skill.
@export_range(1.0, 600.0, 1.0) var skill_rise_time: float = 150.0
## Seconds for the skill estimate to fall toward worse evidence (fast: struggling shows quickly).
@export_range(1.0, 300.0, 1.0) var skill_fall_time: float = 20.0
## Skill estimate lost at once when the survivor goes down.
@export_range(0.0, 1.0, 0.01) var down_penalty: float = 0.35
## Skill estimate gained per dodge that is not followed by a hit within dodge_clean_window.
@export_range(0.0, 0.2, 0.005) var clean_dodge_bonus: float = 0.01
## Seconds after a dodge in which a hit makes it count as a failed dodge.
@export_range(0.1, 3.0, 0.05) var dodge_clean_window: float = 0.6
## Approach speed toward the goal (m/s, smoothed) that counts as full progress.
@export_range(0.1, 10.0, 0.1) var full_progress_speed: float = 2.5
## Seconds over which the approach speed is smoothed.
@export_range(1.0, 120.0, 0.5) var progress_window: float = 15.0
## Weights of the evidence terms: avoiding damage, health left, progress toward the goal.
@export_range(0.0, 1.0, 0.05) var weight_avoid: float = 0.45
@export_range(0.0, 1.0, 0.05) var weight_health: float = 0.3
@export_range(0.0, 1.0, 0.05) var weight_progress: float = 0.25
## Skill estimate at which the target level is 0 (baseline difficulty).
@export_range(0.0, 1.0, 0.01) var neutral_skill: float = 0.85

@export_group("Levers: multiplier at level -1 / level +1")
## Time between spawns during build-up and peak (higher = fewer enemies).
@export var spawn_interval_easy: float = 1.8
@export var spawn_interval_hard: float = 0.85
## Length of a peak.
@export var peak_duration_easy: float = 0.5
@export var peak_duration_hard: float = 1.15
## Minimum relax time between peaks.
@export var relax_duration_easy: float = 2.0
@export var relax_duration_hard: float = 0.85
## Length of the forced peak after a crescendo alarm. Struggling players get a shorter one; the
## alarm itself and its wave of hunters are unchanged.
@export var crescendo_peak_easy: float = 0.7
@export var crescendo_peak_hard: float = 1.1
## How long a downed survivor has before bleeding out (time for an ally to revive them).
## Struggling players get up to 1.5x; cruising players slightly less.
@export var bleed_out_easy: float = 1.5
@export var bleed_out_hard: float = 0.9
## Most enemies alive at once.
@export var max_alive_easy: float = 0.6
@export var max_alive_hard: float = 1.125
## Enemies a gate sends.
@export var gate_size_easy: float = 0.5
@export var gate_size_hard: float = 1.25
## Chance a spawn is a brute.
@export var brute_chance_easy: float = 0.3
@export var brute_chance_hard: float = 1.4
## Scales on the survivor's baseline breathing rate and cap (Survivor.breath_heal_per_second,
## Survivor.breath_health_cap), by difficulty level:
##   level -1 (struggling): rate x1.33 = 4 HP/s, cap x1.143 = 80% of max health
##   level  0 (baseline):   3 HP/s, 70%
##   level +1 (cruising):   rate x0.75 = 2.25 HP/s, cap x0.82 = about 57%
## The survivor clamps the results to 4 HP/s and 80%. Never heals by itself: it only changes how
## much holding the breathe action gives back.
@export var breath_rate_easy: float = 1.3333
@export var breath_rate_hard: float = 0.75
@export var breath_cap_easy: float = 1.1429
@export var breath_cap_hard: float = 0.8214


## Multiplier for a lever at `level` (-1..1), given its easy and hard multipliers.
static func scale_at(level: float, easy: float, hard: float) -> float:
	var l := clampf(level, -1.0, 1.0)
	return lerpf(1.0, easy, -l) if l < 0.0 else lerpf(1.0, hard, l)
