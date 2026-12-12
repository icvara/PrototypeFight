extends CanvasLayer
## HP / stamina / flasks, field log (per-species kills), announcements, death screen, pause menu.

const Settings = preload("res://scripts/settings.gd")
const EnemyScript = preload("res://scripts/enemy.gd")

const HINT := "WASD / L-stick  move        Q E / arrows / R-stick flick  turn camera (mouse / U O in free camera)\n" \
	+ "J / LMB / RB  light attack (x3 combo, or air slash)        K / RMB / RT  heavy attack\n" \
	+ "Shift / L / B  tap = dodge roll (i-frames), hold = sprint        Space / A  jump (clears slams & low lunges)\n" \
	+ "F / X  drink flask        I / Tab / MMB / R3  lock-on (enable in menu) or recenter camera\n" \
	+ "Esc / Start  menu (camera style: fixed 45° or free)        R / Back  restart"

var game
var player
var hp_bar: ProgressBar
var hp_text: Label
var st_bar: ProgressBar
var flask_label: Label
var left_label: Label
var stealth_label: Label
var cleared := false
var msg_label: Label
var msg_time := 0.0
var death_label: Label
var dex_label: RichTextLabel
var pause_root: ColorRect
var resume_btn: Button
var is_dead := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# --- vitals (top-left)
	var top := VBoxContainer.new()
	top.position = Vector2(24, 20)
	top.add_theme_constant_override("separation", 6)
	root.add_child(top)
	hp_bar = _make_bar(Color(0.78, 0.16, 0.16), 340, 24)
	top.add_child(hp_bar)
	hp_text = _make_label(18)
	hp_text.set_anchors_preset(Control.PRESET_FULL_RECT)
	hp_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hp_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hp_bar.add_child(hp_text)
	st_bar = _make_bar(Color(0.3, 0.72, 0.3), 280, 12)
	top.add_child(st_bar)
	flask_label = _make_label(18)
	top.add_child(flask_label)
	left_label = _make_label(18)
	top.add_child(left_label)
	stealth_label = _make_label(20)
	top.add_child(stealth_label)

	# --- field log (top-right)
	var dex_panel := PanelContainer.new()
	dex_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	dex_panel.offset_left = -300
	dex_panel.offset_right = -20
	dex_panel.offset_top = 20
	dex_panel.add_theme_stylebox_override("panel", _panel_style())
	dex_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dex_panel)
	dex_label = RichTextLabel.new()
	dex_label.bbcode_enabled = true
	dex_label.fit_content = true
	dex_label.scroll_active = false
	dex_label.custom_minimum_size = Vector2(260, 0)
	dex_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dex_panel.add_child(dex_label)

	# --- announcements
	msg_label = _make_label(30)
	msg_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	msg_label.offset_top = 120
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_label.modulate.a = 0.0
	root.add_child(msg_label)

	# --- death
	death_label = _make_label(72)
	death_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	death_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	death_label.text = "YOU DIED"
	death_label.add_theme_color_override("font_color", Color(0.75, 0.1, 0.1))
	death_label.visible = false
	root.add_child(death_label)

	# --- controls hint (bottom-left)
	var hint := _make_label(14)
	hint.text = HINT
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = 20
	hint.offset_top = -110
	hint.offset_bottom = -12
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint.modulate = Color(1, 1, 1, 0.75)
	root.add_child(hint)

	_build_pause_menu(root)
	refresh_dex()


func _build_pause_menu(root: Control) -> void:
	pause_root = ColorRect.new()
	pause_root.color = Color(0, 0, 0, 0.55)
	pause_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_root.visible = false
	root.add_child(pause_root)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_root.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(380, 0)
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var title := _make_label(32)
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var pad_hint := _make_label(14)
	pad_hint.text = "Gamepad:  D-pad / L-stick move   A select   B back"
	pad_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pad_hint.modulate = Color(1, 1, 1, 0.7)
	vb.add_child(pad_hint)

	var lock := CheckBox.new()
	lock.text = "Enable lock-on  (Q / Middle mouse / R3)"
	lock.button_pressed = Settings.lock_on_enabled
	lock.toggled.connect(func(on: bool) -> void: Settings.lock_on_enabled = on)
	vb.add_child(lock)

	var inv := CheckBox.new()
	inv.text = "Invert camera Y"
	inv.button_pressed = Settings.invert_y
	inv.toggled.connect(func(on: bool) -> void: Settings.invert_y = on)

	var stam := CheckBox.new()
	stam.text = "Use stamina (attacks / rolls / jumps / sprint cost stamina)"
	stam.button_pressed = Settings.stamina_enabled
	stam.toggled.connect(func(on: bool) -> void: Settings.stamina_enabled = on)
	vb.add_child(stam)

	var hs := CheckBox.new()
	hs.text = "Hit-stop (brief freeze when you land a hit)"
	hs.button_pressed = Settings.hitstop_enabled
	hs.toggled.connect(func(on: bool) -> void: Settings.hitstop_enabled = on)
	vb.add_child(hs)

	var fixedcam := CheckBox.new()
	fixedcam.text = "Fixed 45° camera (2D-style; off = free orbit camera)"
	fixedcam.button_pressed = Settings.fixed_camera
	fixedcam.toggled.connect(func(on: bool) -> void: Settings.fixed_camera = on)
	vb.add_child(fixedcam)

	var follow := CheckBox.new()
	follow.text = "Camera swings behind you (free camera only)"
	follow.button_pressed = Settings.camera_auto_follow
	follow.toggled.connect(func(on: bool) -> void: Settings.camera_auto_follow = on)
	vb.add_child(follow)

	var resp := CheckBox.new()
	resp.text = "Responsive controls (off = classic heavy souls-like timing)"
	resp.button_pressed = Settings.responsive_controls
	resp.toggled.connect(func(on: bool) -> void: Settings.responsive_controls = on)
	vb.add_child(resp)

	var stealth := CheckBox.new()
	stealth.text = "Discretion mode (cover and tall grass hide you until spotted)"
	stealth.button_pressed = Settings.stealth_enabled
	stealth.toggled.connect(func(on: bool) -> void: Settings.stealth_enabled = on)
	vb.add_child(stealth)

	var fluid := CheckBox.new()
	fluid.text = "Fluid dodge (instant, chainable rolls)"
	fluid.button_pressed = Settings.fluid_dodge
	fluid.toggled.connect(func(on: bool) -> void: Settings.fluid_dodge = on)
	vb.add_child(fluid)

	var orbs := CheckBox.new()
	orbs.text = "Show health spheres above player"
	orbs.button_pressed = Settings.show_health_orbs
	orbs.toggled.connect(func(on: bool) -> void: Settings.show_health_orbs = on)
	vb.add_child(orbs)
	vb.add_child(inv)

	var sens_label := _make_label(16)
	sens_label.text = "Mouse sensitivity"
	vb.add_child(sens_label)
	var sens := HSlider.new()
	sens.min_value = 0.0005
	sens.max_value = 0.008
	sens.step = 0.0001
	sens.value = Settings.mouse_sensitivity
	sens.value_changed.connect(func(v: float) -> void: Settings.mouse_sensitivity = v)
	vb.add_child(sens)

	var wind_label := _make_label(16)
	var wind_text := func(v: float) -> String:
		return "Enemy attack warning length: x%.2f  (lower = harder)" % v
	wind_label.text = wind_text.call(Settings.enemy_windup_mult)
	vb.add_child(wind_label)
	var wind := HSlider.new()
	wind.min_value = 0.3
	wind.max_value = 1.5
	wind.step = 0.05
	wind.value = Settings.enemy_windup_mult
	wind.value_changed.connect(func(v: float) -> void:
		Settings.enemy_windup_mult = v
		wind_label.text = wind_text.call(v))
	vb.add_child(wind)

	resume_btn = Button.new()
	resume_btn.text = "Resume"
	resume_btn.pressed.connect(func() -> void: _set_paused(false))
	vb.add_child(resume_btn)
	var restart := Button.new()
	restart.text = "Restart"
	restart.pressed.connect(_restart)
	vb.add_child(restart)
	var quit := Button.new()
	quit.text = "Quit"
	quit.pressed.connect(func() -> void: get_tree().quit())
	vb.add_child(quit)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if not is_dead:
			_set_paused(not get_tree().paused)
		get_viewport().set_input_as_handled()
	elif get_tree().paused and event.is_action_pressed("ui_cancel"):
		_set_paused(false)  # B on gamepad closes the menu
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("restart") and (is_dead or cleared or get_tree().paused):
		_restart()


func _set_paused(p: bool) -> void:
	get_tree().paused = p
	pause_root.visible = p
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if p else Input.MOUSE_MODE_CAPTURED
	if p:
		resume_btn.grab_focus()


func _restart() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()


func _process(delta: float) -> void:
	if player != null and is_instance_valid(player):
		hp_bar.max_value = player.max_hp
		hp_bar.value = player.hp
		_set_text(hp_text, "HP  %d / %d" % [player.hp, player.max_hp])
		st_bar.max_value = player.max_stamina
		st_bar.value = player.stamina
		st_bar.visible = Settings.stamina_enabled
		_set_text(flask_label, "Flasks: %d / %d    (F / X)" % [player.flasks, player.max_flasks])
	if game != null:
		_set_text(left_label, "Monsters around: %d   Your kills: %d" % [get_tree().get_nodes_in_group("enemies").size(), game.kills])
		_update_stealth()
	if msg_time > 0.0:
		msg_time -= delta
		msg_label.modulate.a = clampf(msg_time, 0.0, 1.0)


## Discretion status: SPOTTED while any monster is after you, HIDDEN in tall grass.
func _update_stealth() -> void:
	var s := ""
	var col := Color.WHITE
	if Settings.stealth_enabled and player != null and is_instance_valid(player) and player.is_alive():
		var spotted := false
		for e in get_tree().get_nodes_in_group("enemies"):
			if e.target == player:
				spotted = true
				break
		if spotted:
			s = "SPOTTED"
			col = Color(1.0, 0.4, 0.3)
		elif EnemyScript.is_in_grass(player.global_position) and not player.is_attacking():
			s = "HIDDEN"
			col = Color(0.5, 1.0, 0.5)
	_set_text(stealth_label, s)
	stealth_label.modulate = col


## Only touch a Label when its text actually changes (avoids re-shaping text every frame).
func _set_text(l: Label, s: String) -> void:
	if l.text != s:
		l.text = s


func announce(text: String, color: Color = Color.WHITE) -> void:
	msg_label.text = text
	msg_label.modulate = color
	msg_time = 3.0


func show_death() -> void:
	is_dead = true
	death_label.text = "YOU DIED"
	death_label.visible = true
	death_label.modulate.a = 0.0
	create_tween().tween_property(death_label, "modulate:a", 1.0, 1.2)
	announce("Press R / Back to try again", Color(1, 1, 1))
	msg_time = 9999.0


func show_victory() -> void:
	cleared = true
	death_label.text = "AREA CLEARED"
	death_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	death_label.visible = true
	death_label.modulate.a = 0.0
	create_tween().tween_property(death_label, "modulate:a", 1.0, 1.2)
	announce("Press R / Back to play again", Color(1, 1, 1))
	msg_time = 9999.0


func refresh_dex() -> void:
	if game == null:
		return
	var text := "[b]FIELD LOG[/b]\n"
	var colors := {"common": "#d0d0d0", "uncommon": "#7fc8ff", "rare": "#ffd24d"}
	for id in game.species:
		var d: Dictionary = game.species[id]
		var n: int = game.defeated[id]
		var c: String = colors[d["rarity"]]
		var nm: String = d["name"] if n > 0 else "???"
		text += "[color=%s]%s[/color]  [i]%s[/i]  x%d\n" % [c, nm, d["rarity"], n]
	dex_label.text = text


# ---------------------------------------------------------------- ui helpers

func _make_bar(color: Color, w: float, h: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(w, h)
	bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	bg.border_color = Color(0, 0, 0, 0.8)
	bg.set_border_width_all(2)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", bg)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


func _make_label(font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.08, 0.75)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(14)
	return sb
