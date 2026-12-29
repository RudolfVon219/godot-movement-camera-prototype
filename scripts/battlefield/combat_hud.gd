class_name CombatHud
extends CanvasLayer
## Debug HUD for the battlefield: survivor health and state, dodge cooldown,
## director phase and stress, how many enemies are alive, and the state of each ambush gate.

@export var survivor: Survivor
@export var director: Director
## Optional: shows the ally-revive prompt and progress.
@export var ally_revive: AllyRevive

@onready var _health_bar: ProgressBar = %HealthBar
@onready var _stress_bar: ProgressBar = %StressBar
@onready var _status: Label = %CombatStatus


func _process(_delta: float) -> void:
	_status.text = build_status_text()
	if survivor != null:
		_health_bar.max_value = survivor.health.max_health
		_health_bar.value = survivor.health.current
	if director != null:
		_stress_bar.value = director.stress


## The text shown in the status label (also used by the smoke test).
func build_status_text() -> String:
	var lines: PackedStringArray = []
	if survivor != null:
		lines.append("Health: %d / %d" % [ceili(survivor.health.current), int(survivor.health.max_health)])
		var state := survivor.get_state_name()
		if survivor.is_downed() and survivor.bleed_out_time > 0.0:
			state += " (bleed-out %.0f s)" % survivor.get_bleed_out_left()
		elif survivor.is_invulnerable():
			state += " (invulnerable)"
		lines.append("State: %s" % state)
		lines.append("Breath: %s%.1f HP/s, up to %.0f%%" % [("recovering, " if survivor.is_recovering_breath() else "catching breath..., ") if survivor.is_breathing() else "",
				survivor.breath_rate(), 100.0 * survivor.breath_cap_hp() / maxf(1.0, survivor.health.max_health)])
		var cooldown := survivor.get_dodge_cooldown_left()
		lines.append("Dodge: %s" % ("ready" if cooldown <= 0.0 else "%.1f s" % cooldown))
	if director != null:
		lines.append("Director: %s (%.0f s)%s" % [director.get_phase_name(), director.get_phase_time(),
				"" if director.active else " [off]"])
		lines.append("Stress: %.0f / 100" % director.stress)
		lines.append("Difficulty: %+.2f%s (skill est. %.2f)" % [director.difficulty_level,
				"" if director.adaptive else " [fixed]", director.performance.skill if director.performance != null else 0.0])
		lines.append("Time: relax x%.2f, bleed-out x%.2f" % [director.relax_time_scale(), survivor.bleed_out_scale if survivor != null else 1.0])
		lines.append("Enemies alive: %d" % director.alive_enemy_count())
	if ally_revive != null:
		if ally_revive.is_reviving():
			lines.append("Reviving ally: %d%%" % roundi(ally_revive.get_progress() * 100.0))
		elif ally_revive.prompt_available():
			lines.append("Downed ally nearby: press and hold %s to revive" % Hud.bindings_text(PackedStringArray(["interact"])))
	var gate_lines := _gate_lines()
	if not gate_lines.is_empty():
		lines.append("Gates:")
		for line in gate_lines:
			lines.append("  " + line)
	return "\n".join(lines)


func _gate_lines() -> PackedStringArray:
	var gates: Array[Gate] = []
	for node in get_tree().get_nodes_in_group(Gate.GROUP):
		gates.append(node as Gate)
	gates.sort_custom(func(a: Gate, b: Gate) -> bool: return a.name.naturalnocasecmp_to(b.name) < 0)
	var lines: PackedStringArray = []
	for gate in gates:
		lines.append(gate.get_status_text())
	return lines
