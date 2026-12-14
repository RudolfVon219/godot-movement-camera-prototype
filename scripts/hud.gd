class_name Hud
extends CanvasLayer
## On-screen help text and a live status line.

## Each help line is the label followed by the Input Map actions whose keys it shows. A line with
## no actions is shown under MOUSE_KEYS (mouse look is not an action).
static var help_lines: Array[PackedStringArray] = [
	PackedStringArray(["Move", "move_forward", "move_back", "move_left", "move_right"]),
	PackedStringArray(["Sprint", "sprint"]),
	PackedStringArray(["Jump", "jump"]),
	PackedStringArray(["Toggle heavy / light movement", "toggle_profile"]),
	PackedStringArray(["Look around"]),
	PackedStringArray(["Zoom camera", "zoom_in", "zoom_out"]),
	PackedStringArray(["Respawn", "respawn"]),
	PackedStringArray(["Release mouse (click to capture)", "ui_cancel"]),
]
const MOUSE_KEYS: String = "Mouse"

@export var player: Player
@export var camera_rig: CameraRig

@onready var _status: Label = %StatusLabel
@onready var _help: Label = %HelpLabel


func _ready() -> void:
	_help.text = build_help_text()


## One "<keys>  <label>" line per help_lines entry, with the keys read from the Input Map.
func build_help_text() -> String:
	var lines := PackedStringArray()
	for line in help_lines:
		var actions := line.slice(1)
		var keys := keys_text(actions) if not actions.is_empty() else MOUSE_KEYS
		lines.append("%s  %s" % [keys, line[0]])
	return "\n".join(lines)


## The keyboard and mouse-button bindings of `actions`: one group per action, alternatives joined
## with "/" and groups with ", " (for example "W/Up, S/Down").
static func keys_text(actions: PackedStringArray) -> String:
	var groups := PackedStringArray()
	for action: String in actions:
		var names := PackedStringArray()
		for event in InputMap.action_get_events(action):
			var event_name := _event_name(event)
			if event_name != "":
				names.append(event_name)
		groups.append("/".join(names))
	return ", ".join(groups)


static func _event_name(event: InputEvent) -> String:
	if event is InputEventKey:
		var key := event as InputEventKey
		return key.as_text_physical_keycode() if key.physical_keycode != KEY_NONE else key.as_text_keycode()
	if event is InputEventMouseButton:
		return event.as_text()
	return ""


func _process(_delta: float) -> void:
	if player == null or player.profile == null:
		return
	var state := "sprinting" if player.is_sprinting() else "walking"
	var text := "Profile: %s\nSpeed: %.1f m/s (%s)" % [
		player.profile.display_name, player.get_horizontal_speed(), state]
	if camera_rig != null:
		text += "\nCamera distance: %.1f m" % camera_rig.get_actual_distance()
	_status.text = text
