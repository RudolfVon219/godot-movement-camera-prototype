class_name Hud
extends CanvasLayer
## On-screen help text and a live status line.

## Each help line is the label followed by the Input Map actions whose keys it shows. A line with
## no actions is shown under MOUSE_KEYS (mouse look is not an action).
const help_lines: Array = [
	["Move", "move_forward", "move_back", "move_left", "move_right"],
	["Sprint", "sprint"],
	["Jump", "jump"],
	["Toggle heavy / light movement", "toggle_profile"],
	["Look around"],
	["Zoom camera", "zoom_in", "zoom_out"],
	["Revive ally (battlefield)", "interact"],
	["Respawn", "respawn"],
	["Release mouse (click to capture)", "ui_cancel"],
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
	for line: Array in help_lines:
		var actions := PackedStringArray(line.slice(1))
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


## Like keys_text, followed by the gamepad bindings of the same actions ("E / X"), if any.
static func bindings_text(actions: PackedStringArray) -> String:
	var text := keys_text(actions)
	var pads := PackedStringArray()
	for action: String in actions:
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadButton:
				pads.append(_pad_button_name((event as InputEventJoypadButton).button_index))
	return text if pads.is_empty() else "%s / %s" % [text, "/".join(pads)]


## Short Xbox-layout name of a joypad button.
static func _pad_button_name(button: JoyButton) -> String:
	match button:
		JOY_BUTTON_A:
			return "A"
		JOY_BUTTON_B:
			return "B"
		JOY_BUTTON_X:
			return "X"
		JOY_BUTTON_Y:
			return "Y"
		JOY_BUTTON_BACK:
			return "Back"
		JOY_BUTTON_START:
			return "Start"
		JOY_BUTTON_LEFT_SHOULDER:
			return "LB"
		JOY_BUTTON_RIGHT_SHOULDER:
			return "RB"
		JOY_BUTTON_DPAD_UP:
			return "D-pad Up"
		JOY_BUTTON_DPAD_DOWN:
			return "D-pad Down"
		JOY_BUTTON_DPAD_LEFT:
			return "D-pad Left"
		JOY_BUTTON_DPAD_RIGHT:
			return "D-pad Right"
	return "Button %d" % button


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
