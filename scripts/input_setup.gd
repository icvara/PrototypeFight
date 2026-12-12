extends RefCounted
## Registers all input actions in code (keyboard + mouse + gamepad),
## so the project works without touching the Input Map UI.

static func setup() -> void:
	if InputMap.has_action("jump"):
		return

	# Keyboard-only layout: left hand WASD + Space/Shift/F/Q, right hand J/K/L for actions
	# and U/O (or the arrow keys) for the camera. Mouse and gamepad work alongside.
	_add("move_left"); _key("move_left", KEY_A); _joy_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
	_add("move_right"); _key("move_right", KEY_D); _joy_axis("move_right", JOY_AXIS_LEFT_X, 1.0)
	_add("move_forward"); _key("move_forward", KEY_W); _joy_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_add("move_back"); _key("move_back", KEY_S); _joy_axis("move_back", JOY_AXIS_LEFT_Y, 1.0)

	_add("cam_left", 0.15); _key("cam_left", KEY_LEFT); _key("cam_left", KEY_U); _joy_axis("cam_left", JOY_AXIS_RIGHT_X, -1.0)
	_add("cam_right", 0.15); _key("cam_right", KEY_RIGHT); _key("cam_right", KEY_O); _joy_axis("cam_right", JOY_AXIS_RIGHT_X, 1.0)
	_add("cam_up", 0.15); _key("cam_up", KEY_UP); _joy_axis("cam_up", JOY_AXIS_RIGHT_Y, -1.0)
	_add("cam_down", 0.15); _key("cam_down", KEY_DOWN); _joy_axis("cam_down", JOY_AXIS_RIGHT_Y, 1.0)

	_add("attack_light"); _key("attack_light", KEY_J); _mouse("attack_light", MOUSE_BUTTON_LEFT); _joy_btn("attack_light", JOY_BUTTON_RIGHT_SHOULDER)
	_add("attack_heavy"); _key("attack_heavy", KEY_K); _mouse("attack_heavy", MOUSE_BUTTON_RIGHT); _joy_axis("attack_heavy", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_add("jump"); _key("jump", KEY_SPACE); _joy_btn("jump", JOY_BUTTON_A)
	# Souls-style: tap = dodge roll, hold = sprint (handled in player.gd)
	_add("dodge"); _key("dodge", KEY_SHIFT); _key("dodge", KEY_L); _joy_btn("dodge", JOY_BUTTON_B)
	_add("sprint"); _key("sprint", KEY_CTRL); _joy_btn("sprint", JOY_BUTTON_LEFT_STICK)
	_add("heal"); _key("heal", KEY_F); _joy_btn("heal", JOY_BUTTON_X)
	_add("cam_turn_left"); _key("cam_turn_left", KEY_Q)
	_add("cam_turn_right"); _key("cam_turn_right", KEY_E)
	_add("lock_on"); _key("lock_on", KEY_I); _key("lock_on", KEY_TAB); _mouse("lock_on", MOUSE_BUTTON_MIDDLE); _joy_btn("lock_on", JOY_BUTTON_RIGHT_STICK)
	_add("pause"); _key("pause", KEY_ESCAPE); _joy_btn("pause", JOY_BUTTON_START)
	_add("restart"); _key("restart", KEY_R); _joy_btn("restart", JOY_BUTTON_BACK)

	# Menu navigation on gamepad: A = press button / toggle checkbox, B = close menu,
	# D-pad or left stick = move focus (left/right also drags sliders).
	_joy_btn("ui_accept", JOY_BUTTON_A)
	_joy_btn("ui_cancel", JOY_BUTTON_B)
	_joy_btn("ui_up", JOY_BUTTON_DPAD_UP); _joy_axis("ui_up", JOY_AXIS_LEFT_Y, -1.0)
	_joy_btn("ui_down", JOY_BUTTON_DPAD_DOWN); _joy_axis("ui_down", JOY_AXIS_LEFT_Y, 1.0)
	_joy_btn("ui_left", JOY_BUTTON_DPAD_LEFT); _joy_axis("ui_left", JOY_AXIS_LEFT_X, -1.0)
	_joy_btn("ui_right", JOY_BUTTON_DPAD_RIGHT); _joy_axis("ui_right", JOY_AXIS_LEFT_X, 1.0)
	for a in ["ui_up", "ui_down", "ui_left", "ui_right"]:
		InputMap.action_set_deadzone(a, 0.5)


static func _add(action: String, deadzone: float = 0.25) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, deadzone)


static func _has_event(action: String, e: InputEvent) -> bool:
	for existing in InputMap.action_get_events(action):
		if existing.is_match(e):
			return true
	return false


static func _key(action: String, key: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = key
	InputMap.action_add_event(action, e)


static func _mouse(action: String, button: MouseButton) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	InputMap.action_add_event(action, e)


static func _joy_btn(action: String, button: JoyButton) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	if not _has_event(action, e):  # built-in ui_* actions may already have it
		InputMap.action_add_event(action, e)


static func _joy_axis(action: String, axis: JoyAxis, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	if not _has_event(action, e):
		InputMap.action_add_event(action, e)
