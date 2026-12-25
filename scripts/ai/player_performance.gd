class_name PlayerPerformance
extends RefCounted
## A smoothed estimate of how well the survivor is coping, from what the game can observe:
## damage taken (smoothed rate), current health, going down, progress toward the goal, and
## dodges that do or do not get punished. It knows nothing about who is playing; the director
## feeds it game events.
##
## skill runs from 0 (struggling badly) to 1 (cruising). It rises slowly (a few quiet seconds are
## weak evidence of skill) and falls fast (struggling shows quickly).

var tuning: DifficultyTuning
## 0..1 estimate of how well the survivor copes.
var skill: float = 0.85
## Smoothed damage taken per second.
var damage_rate: float = 0.0
## Smoothed approach speed toward the goal (m/s; negative while retreating).
var progress_speed: float = 0.0
var downs: int = 0
var clean_dodges: int = 0
var punished_dodges: int = 0

var _since_dodge: float = INF


func _init(config: DifficultyTuning = null) -> void:
	tuning = config if config != null else DifficultyTuning.new()
	skill = tuning.neutral_skill


func note_damage(amount: float) -> void:
	# Spread the hit over the smoothing window, so the rate is an average, not a spike.
	damage_rate += amount / tuning.damage_window
	if _since_dodge <= tuning.dodge_clean_window:
		punished_dodges += 1
		_since_dodge = INF


func note_down() -> void:
	downs += 1
	skill = clampf(skill - tuning.down_penalty, 0.0, 1.0)


func note_dodge() -> void:
	_resolve_dodge()
	_since_dodge = 0.0


## Advances the estimate by delta seconds. health_fraction is current / max health;
## approach_speed is how fast the survivor closed on the goal this step (m/s, negative when
## moving away). Pass NAN when there is no goal; progress is then left out.
func step(delta: float, health_fraction: float, approach_speed: float = NAN) -> void:
	damage_rate = maxf(0.0, damage_rate - damage_rate * delta / tuning.damage_window)
	if _since_dodge != INF:
		_since_dodge += delta
		if _since_dodge > tuning.dodge_clean_window:
			_resolve_dodge()
	var e := evidence(health_fraction, approach_speed, delta)
	var follow := tuning.skill_rise_time if e > skill else tuning.skill_fall_time
	skill = clampf(skill + (e - skill) * minf(1.0, delta / follow), 0.0, 1.0)


## The current evidence (0..1): weighted damage avoidance, health and progress.
func evidence(health_fraction: float, approach_speed: float = NAN, delta: float = 0.0) -> float:
	var avoid := 1.0 - clampf(damage_rate / tuning.struggle_damage_rate, 0.0, 1.0)
	var total := tuning.weight_avoid * avoid + tuning.weight_health * clampf(health_fraction, 0.0, 1.0)
	var weights := tuning.weight_avoid + tuning.weight_health
	if not is_nan(approach_speed):
		if delta > 0.0:
			progress_speed += (approach_speed - progress_speed) * minf(1.0, delta / tuning.progress_window)
		total += tuning.weight_progress * clampf(progress_speed / tuning.full_progress_speed, 0.0, 1.0)
		weights += tuning.weight_progress
	return total / maxf(0.001, weights)


## Difficulty level (-1..1) this estimate asks for: 0 at tuning.neutral_skill.
func target_level() -> float:
	var n := tuning.neutral_skill
	# neutral_skill is exported 0..1; 0 or 1 would divide by zero on one side of the split.
	var span := (1.0 - n) if skill >= n else n
	var level := 0.0 if span <= 0.0 else (skill - n) / span
	return clampf(level, tuning.min_level, tuning.max_level)


func _resolve_dodge() -> void:
	if _since_dodge != INF and _since_dodge > tuning.dodge_clean_window:
		clean_dodges += 1
		skill = clampf(skill + tuning.clean_dodge_bonus, 0.0, 1.0)
	_since_dodge = INF
