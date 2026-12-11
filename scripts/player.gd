extends CharacterBody3D
## Souls-like player: stamina, light combo, heavy, dodge roll with i-frames, flasks.

signal died

const Factory = preload("res://scripts/sprite_factory.gd")
const Settings = preload("res://scripts/settings.gd")

enum S { FREE, ATTACK, DODGE, HITSTUN, HEAL, DEAD }

const ATTACKS := {
	"light1": {"cost": 14.0, "windup": 0.11, "active": 0.10, "recover": 0.30, "damage": 1, "poise": 1.0, "reach": 2.3, "arc": 110.0, "step": 3.0, "next": "light2", "hitstop": 0.05},
	"light2": {"cost": 14.0, "windup": 0.11, "active": 0.10, "recover": 0.30, "damage": 1, "poise": 1.0, "reach": 2.3, "arc": 110.0, "step": 3.0, "next": "light3", "hitstop": 0.05},
	"light3": {"cost": 18.0, "windup": 0.18, "active": 0.12, "recover": 0.45, "damage": 2, "poise": 2.0, "reach": 2.6, "arc": 60.0, "step": 6.0, "next": "", "hitstop": 0.07},
	"heavy": {"cost": 30.0, "windup": 0.40, "active": 0.14, "recover": 0.50, "damage": 3, "poise": 3.0, "reach": 2.8, "arc": 160.0, "step": 4.0, "next": "", "hitstop": 0.1},
	"air": {"cost": 16.0, "windup": 0.08, "active": 0.18, "recover": 0.30, "damage": 2, "poise": 2.0, "reach": 2.4, "arc": 150.0, "step": 0.0, "next": "", "hitstop": 0.06},
}

const DODGE_TIME := 0.5
const DODGE_COST := 22.0
const IFRAME_START := 0.04
const IFRAME_END := 0.30
# Fluid dodge (menu option): shorter, faster, chainable, fires on button press.
const FLUID_DODGE_TIME := 0.36
const FLUID_DODGE_SPEED := 13.0
const FLUID_IFRAME_END := 0.26
const FLUID_CHAIN_AT := 0.2
const WALK_SPEED := 4.6
const RUN_SPEED := 7.4
const GRAVITY := 22.0
const JUMP_VELOCITY := 8.0   # apex ~1.45 m: clears slams, Pebblit bites, and (barely) boar charges
const JUMP_COST := 12.0
const AIR_CONTROL := 0.85
const TAP_TIME := 0.22       # dodge button: released before this = roll, held longer = sprint
const BUFFER_WINDOW := 0.3
const FLASK_HEAL := 3
const STAMINA_REGEN := 38.0

var max_hp := 8
var hp := 8
var max_stamina := 100.0
var stamina := 100.0
var stamina_delay := 0.0
var max_flasks := 2
var flasks := 2
var jump_request := false
var dodge_hold := 0.0
var dodge_held := false
var shadow: MeshInstance3D
var orb_root: Node3D
var orbs: Array[MeshInstance3D] = []
var orb_full_mat: StandardMaterial3D
var orb_empty_mat: StandardMaterial3D
var shown_hp := -1

const ORB_HEIGHT := 2.05
const ORB_SPACING := 0.2

var state: S = S.FREE
var state_time := 0.0
var attack: Dictionary = {}
var attack_id := ""
var hit_list: Array = []
var buffered := ""
var buffer_time := 0.0
var facing := Vector3(0, 0, -1)
var dodge_dir := Vector3.ZERO
var invulnerable := false
var knock := Vector3.ZERO
var healed := false
var flash_time := 0.0
var flash_color := Color.WHITE
var cam_rig  # camera_rig.gd

var sprite: MeshInstance3D
var sprite_mat: StandardMaterial3D
var arrow: MeshInstance3D
var swing: MeshInstance3D
var swing_mat: StandardMaterial3D


func _ready() -> void:
	add_to_group("player")
	collision_layer = 2
	collision_mask = 1
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.6
	col.shape = cap
	col.position.y = 0.8
	add_child(col)

	sprite = Factory.make_billboard(Factory.creature_texture("cat", Color(0.6, 0.62, 0.7), Color(0.45, 0.9, 0.35)), 1.3, 1.7)
	sprite_mat = sprite.material_override as StandardMaterial3D
	add_child(sprite)
	shadow = Factory.make_shadow(0.55)
	shadow.top_level = true  # stays on the ground while jumping
	add_child(shadow)

	arrow = MeshInstance3D.new()
	arrow.mesh = Factory.arc_mesh(1.0, 30.0)
	arrow.material_override = Factory.flat_material(Color(0.6, 0.85, 1.0, 0.35))
	arrow.position.y = 0.03
	add_child(arrow)

	swing = MeshInstance3D.new()
	swing_mat = Factory.flat_material(Color(1, 1, 0.85, 0.0))
	swing.material_override = swing_mat
	swing.position.y = 0.06
	swing.visible = false
	add_child(swing)
	_build_health_orbs()


## One small sphere per HP point, floating above the player's head.
func _build_health_orbs() -> void:
	orb_full_mat = StandardMaterial3D.new()
	orb_full_mat.albedo_color = Color(0.95, 0.15, 0.15)
	orb_full_mat.emission_enabled = true
	orb_full_mat.emission = Color(0.9, 0.1, 0.1)
	orb_full_mat.emission_energy_multiplier = 0.6
	orb_empty_mat = StandardMaterial3D.new()
	orb_empty_mat.albedo_color = Color(0.1, 0.1, 0.12, 0.6)
	orb_empty_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var sphere := SphereMesh.new()
	sphere.radius = 0.075
	sphere.height = 0.15
	sphere.radial_segments = 16
	sphere.rings = 8
	orb_root = Node3D.new()
	add_child(orb_root)
	for i in max_hp:
		var o := MeshInstance3D.new()
		o.mesh = sphere
		o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		orb_root.add_child(o)
		orbs.append(o)


func _update_health_orbs() -> void:
	orb_root.visible = Settings.show_health_orbs and state != S.DEAD
	if not orb_root.visible:
		return
	if shown_hp != hp:
		shown_hp = hp
		for i in orbs.size():
			orbs[i].material_override = orb_full_mat if i < hp else orb_empty_mat
	# Lay the row out along the camera's right axis so it always reads left-to-right.
	var right := Vector3.RIGHT
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		right = cam.global_transform.basis.x
		right.y = 0
		right = right.normalized()
	var n := orbs.size()
	for i in n:
		orbs[i].position = right * (i - (n - 1) * 0.5) * ORB_SPACING + Vector3(0, ORB_HEIGHT, 0)


func is_alive() -> bool:
	return state != S.DEAD


func is_attacking() -> bool:
	return state == S.ATTACK


## True during an attack's windup: what dodging monsters react to.
func is_attack_starting() -> bool:
	return state == S.ATTACK and state_time < _windup()


# ---------------------------------------------------------------- responsive controls
# Settings.responsive_controls (default on) trims the "commitment" that made the cat feel heavy.
# Off = the classic, weightier souls-like timings.

const R_RECOVER_MULT := 0.7      # attack recovery 30% shorter
const R_HEAVY_WINDUP_MULT := 0.75
const R_MOVE_CANCEL_AT := 0.5    # walk out of an attack's recovery after this fraction
const R_HITSTUN := 0.25          # classic 0.4
const R_HEAL_TIME := 0.7         # classic 1.0 (heal lands at 0.4 instead of 0.55)
const R_HEAL_AT := 0.4
const R_HEAL_MOVE := 2.5         # classic 1.5
const R_WINDUP_STEER := 10.0     # turn rate toward the stick during a windup (classic: none)


func _windup() -> float:
	var w: float = attack["windup"]
	if Settings.responsive_controls and attack_id == "heavy":
		w *= R_HEAVY_WINDUP_MULT
	return w


func _recover() -> float:
	var r: float = attack["recover"]
	return r * R_RECOVER_MULT if Settings.responsive_controls else r


func _physics_process(delta: float) -> void:
	state_time += delta
	flash_time = maxf(flash_time - delta, 0.0)
	if not Settings.stamina_enabled:
		stamina = max_stamina  # stamina off: costs are refunded every frame
	_poll_buffer(delta)

	var move_dir := _get_move_dir()
	var hvel := Vector3.ZERO
	var sprinting := false

	match state:
		S.FREE:
			if not _consume_buffer(move_dir):
				var want_sprint := Input.is_action_pressed("sprint") or (dodge_held and dodge_hold >= TAP_TIME)
				sprinting = want_sprint and stamina > 0.0 and move_dir.length() > 0.2 and is_on_floor()
				hvel = move_dir * (RUN_SPEED if sprinting else WALK_SPEED)
				if not is_on_floor():
					# keep jump momentum, with some steering
					var cur := Vector3(velocity.x, 0, velocity.z)
					hvel = cur.lerp(move_dir * maxf(cur.length(), WALK_SPEED), AIR_CONTROL * 6.0 * delta)
				if sprinting:
					stamina -= 16.0 * delta
					stamina_delay = 0.4
				var tgt = _lock_target()
				if tgt != null and not sprinting:
					_turn_toward(_flat(tgt.global_position - global_position), 14.0, delta)
				elif move_dir.length() > 0.1:
					_turn_toward(move_dir, 12.0, delta)

		S.ATTACK:
			var w := _windup()
			var a: float = attack["active"]
			var r := _recover()
			var t := state_time
			# Responsive: steer the swing with the stick during its windup (no lock-on).
			if Settings.responsive_controls and t < w and move_dir.length() > 0.2 and _lock_target() == null:
				_turn_toward(move_dir, R_WINDUP_STEER, delta)
			if attack_id == "air" and not is_on_floor():
				hvel = Vector3(velocity.x, 0, velocity.z)  # air slash keeps momentum
			elif t < w + a:
				hvel = facing * float(attack["step"]) * clampf(1.0 - t / (w + a), 0.0, 1.0)
			if t >= w and t < w + a:
				_do_hits()
				_show_swing((t - w) / a)
			else:
				swing.visible = false
			# Cancel window into combo / dodge / heal during recovery.
			if t >= w + a + r * 0.35 and buffered != "":
				var nxt: String = attack["next"]
				if buffered == "attack_light" and nxt != "":
					buffered = ""
					_start_attack(nxt, move_dir)
				else:
					_set_state(S.FREE)
					_consume_buffer(move_dir)
			# Responsive: just walking away cancels the second half of the recovery.
			elif Settings.responsive_controls and t >= w + a + r * R_MOVE_CANCEL_AT \
					and move_dir.length() > 0.3 and is_on_floor():
				_set_state(S.FREE)
			if state == S.ATTACK and state_time >= w + a + r:
				_set_state(S.FREE)

		S.DODGE:
			if Settings.fluid_dodge:
				# Quick burst that eases out into running speed, steerable, and
				# cancellable into another dodge / attack / jump after CHAIN_AT.
				var k := clampf(state_time / FLUID_DODGE_TIME, 0.0, 1.0)
				var end_speed := RUN_SPEED if move_dir.length() > 0.2 else 1.5
				hvel = dodge_dir * lerpf(FLUID_DODGE_SPEED, end_speed, 1.0 - (1.0 - k) * (1.0 - k))
				if move_dir.length() > 0.2:
					var a := atan2(dodge_dir.x, dodge_dir.z)
					a = lerp_angle(a, atan2(move_dir.x, move_dir.z), minf(1.0, 5.0 * delta))
					dodge_dir = Vector3(sin(a), 0, cos(a))
				invulnerable = state_time >= 0.02 and state_time <= FLUID_IFRAME_END
				if state_time >= FLUID_CHAIN_AT and buffered != "":
					_set_state(S.FREE)
					_consume_buffer(move_dir)
				elif state_time >= FLUID_DODGE_TIME:
					_set_state(S.FREE)
			else:
				var k := state_time / DODGE_TIME
				hvel = dodge_dir * lerpf(11.0, 2.5, k)
				invulnerable = state_time >= IFRAME_START and state_time <= IFRAME_END
				if state_time >= DODGE_TIME:
					invulnerable = false
					_set_state(S.FREE)

		S.HITSTUN:
			hvel = knock
			knock = knock.move_toward(Vector3.ZERO, 20.0 * delta)
			if state_time >= (R_HITSTUN if Settings.responsive_controls else 0.4):
				_set_state(S.FREE)

		S.HEAL:
			var resp := Settings.responsive_controls
			hvel = move_dir * (R_HEAL_MOVE if resp else 1.5)
			if not healed and state_time >= (R_HEAL_AT if resp else 0.55):
				healed = true
				hp = mini(max_hp, hp + FLASK_HEAL)
				flash_time = 0.25
				flash_color = Color(0.7, 1.8, 0.8)
			if state_time >= (R_HEAL_TIME if resp else 1.0):
				_set_state(S.FREE)

		S.DEAD:
			hvel = Vector3.ZERO

	# Stamina regen (paused while attacking / rolling / sprinting).
	if state != S.ATTACK and state != S.DODGE and not sprinting:
		stamina_delay -= delta
		if stamina_delay <= 0.0:
			stamina = minf(max_stamina, stamina + STAMINA_REGEN * delta)
	stamina = maxf(stamina, 0.0)
	if not Settings.stamina_enabled:
		stamina = max_stamina

	velocity.x = hvel.x
	velocity.z = hvel.z
	if jump_request:
		jump_request = false
		velocity.y = JUMP_VELOCITY
	elif is_on_floor() and velocity.y <= 0.0:
		velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	_update_shadow()
	_update_visuals(delta)


# ---------------------------------------------------------------- input

func _get_move_dir() -> Vector3:
	if cam_rig == null or state == S.DEAD:
		return Vector3.ZERO
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var b: Basis = cam_rig.get_flat_basis()
	var dir := b.x * input.x + b.z * input.y
	dir.y = 0
	return dir.limit_length(1.0)


func _poll_buffer(delta: float) -> void:
	if state == S.DEAD:
		buffered = ""
		return
	for act in ["attack_light", "attack_heavy", "heal", "jump"]:
		if Input.is_action_just_pressed(act):
			buffered = act
			buffer_time = BUFFER_WINDOW
	# Dodge button: tap = roll (fires on release), hold = sprint.
	if Input.is_action_just_pressed("dodge"):
		dodge_held = true
		dodge_hold = 0.0
		if Settings.fluid_dodge:
			buffered = "dodge"  # fluid: roll right on press, keep holding to sprint after
			buffer_time = BUFFER_WINDOW
	if dodge_held:
		dodge_hold += delta
		if not Input.is_action_pressed("dodge"):
			dodge_held = false
			if dodge_hold < TAP_TIME and not Settings.fluid_dodge:
				buffered = "dodge"
				buffer_time = BUFFER_WINDOW
	if buffered != "":
		buffer_time -= delta
		if buffer_time <= 0.0:
			buffered = ""


func _consume_buffer(move_dir: Vector3) -> bool:
	if buffered == "":
		return false
	var act := buffered
	if act != "heal" and stamina <= 1.0:
		return false  # keep it buffered until stamina comes back (or it times out)
	var grounded := is_on_floor()
	if not grounded and act != "attack_light" and act != "attack_heavy":
		return false  # stays buffered: lets you queue a roll/jump right before landing
	buffered = ""
	if not grounded:
		_start_attack("air", move_dir)
		return true
	match act:
		"jump":
			stamina = maxf(stamina - JUMP_COST, 0.0)
			stamina_delay = 0.5
			jump_request = true
			return false  # keep moving this frame
		"attack_light":
			_start_attack("light1", move_dir)
		"attack_heavy":
			_start_attack("heavy", move_dir)
		"dodge":
			_start_dodge(move_dir)
		"heal":
			if flasks <= 0:
				return false
			flasks -= 1
			healed = false
			_set_state(S.HEAL)
	return true


# ---------------------------------------------------------------- actions

func _start_attack(id: String, move_dir: Vector3) -> void:
	attack = ATTACKS[id]
	attack_id = id
	hit_list.clear()
	stamina = maxf(stamina - float(attack["cost"]), 0.0)
	stamina_delay = 0.6
	var tgt = _lock_target()
	if tgt != null:
		var to := _flat(tgt.global_position - global_position)
		if to.length() > 0.01:
			facing = to.normalized()
	else:
		if move_dir.length() > 0.2:
			facing = move_dir.normalized()
		var soft = _soft_target()
		if soft != null:
			facing = _flat(soft.global_position - global_position).normalized()
	swing.mesh = Factory.arc_mesh(float(attack["reach"]), float(attack["arc"]))
	_set_state(S.ATTACK)


func _start_dodge(move_dir: Vector3) -> void:
	stamina = maxf(stamina - DODGE_COST, 0.0)
	stamina_delay = 0.6
	if move_dir.length() > 0.2:
		dodge_dir = move_dir.normalized()
		if _lock_target() == null:
			facing = dodge_dir
	else:
		dodge_dir = -facing  # backstep
	_set_state(S.DODGE)


func _do_hits() -> void:
	var reach: float = attack["reach"]
	var half := deg_to_rad(float(attack["arc"])) * 0.5
	var landed := false
	for e in get_tree().get_nodes_in_group("enemies"):
		if e in hit_list or not e.is_alive():
			continue
		var to_e := _flat(e.global_position - global_position)
		var d := to_e.length()
		if d > reach + e.radius:
			continue
		if d > 0.6 and facing.angle_to(to_e) > half:
			continue
		hit_list.append(e)
		e.take_hit(int(attack["damage"]), float(attack["poise"]), global_position, self)
		landed = true
	if landed:
		if cam_rig != null:
			cam_rig.add_shake(0.35)
		if Settings.hitstop_enabled:
			_hitstop(float(attack["hitstop"]))


func _hitstop(duration: float) -> void:
	Engine.time_scale = 0.05
	await get_tree().create_timer(duration, true, false, true).timeout
	Engine.time_scale = 1.0


## Returns true if the hit connected (false while rolling through it).
func take_hit(damage: int, from: Vector3) -> bool:
	if state == S.DEAD or invulnerable:
		return false
	hp -= damage
	flash_time = 0.15
	flash_color = Color(3.0, 0.5, 0.5)
	swing.visible = false
	if cam_rig != null:
		cam_rig.add_shake(0.6)
	if hp <= 0:
		hp = 0
		_die()
		return true
	knock = _flat(global_position - from).normalized() * 6.0
	_set_state(S.HITSTUN)
	return true


func add_flask() -> void:
	flasks = mini(flasks + 1, max_flasks)


func _die() -> void:
	_set_state(S.DEAD)
	invulnerable = false
	arrow.visible = false
	var tw := create_tween()
	tw.tween_property(sprite, "scale", Vector3(1.5, 0.15, 1.0), 0.4)
	died.emit()


# ---------------------------------------------------------------- helpers

func _set_state(s: S) -> void:
	state = s
	state_time = 0.0
	if s != S.ATTACK:
		swing.visible = false
	if s != S.DODGE:
		invulnerable = false


func _lock_target():
	if cam_rig != null and cam_rig.lock_target != null and is_instance_valid(cam_rig.lock_target):
		return cam_rig.lock_target
	return null


## Light aim-assist when not locked on: snap to the nearest enemy roughly in front.
func _soft_target():
	var best = null
	var best_d := 3.6
	for e in get_tree().get_nodes_in_group("enemies"):
		if not e.is_alive():
			continue
		var to := _flat(e.global_position - global_position)
		var d := to.length()
		if d < best_d and (d < 0.5 or facing.angle_to(to) < deg_to_rad(70.0)):
			best_d = d
			best = e
	return best


func _turn_toward(dir: Vector3, rate: float, delta: float) -> void:
	if dir.length() < 0.001:
		return
	var a := atan2(facing.x, facing.z)
	var b := atan2(dir.x, dir.z)
	a = lerp_angle(a, b, minf(1.0, rate * delta))
	facing = Vector3(sin(a), 0, cos(a))


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)


func _update_shadow() -> void:
	var from := global_position + Vector3(0, 0.2, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -20, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var gy: float = hit["position"].y if not hit.is_empty() else 0.0
	shadow.global_position = Vector3(global_position.x, gy + 0.02, global_position.z)
	var h := clampf(global_position.y - gy, 0.0, 3.0)
	shadow.scale = Vector3.ONE * (1.0 - h * 0.2)


func _show_swing(k: float) -> void:
	swing.visible = true
	swing.basis = Basis.looking_at(facing, Vector3.UP)
	swing_mat.albedo_color = Color(1, 1, 0.85, 0.55 * (1.0 - k))


func _update_visuals(delta: float) -> void:
	_update_health_orbs()
	if state == S.DEAD:
		return
	arrow.basis = Basis.looking_at(facing, Vector3.UP)

	var sx := signf(sprite.scale.x) if sprite.scale.x != 0.0 else 1.0
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var side := facing.dot(cam.global_transform.basis.x)
		if side > 0.15:
			sx = 1.0
		elif side < -0.15:
			sx = -1.0

	var sc := Vector3(1, 1, 1)
	var lean := 0.0
	match state:
		S.ATTACK:
			if state_time < _windup():
				sc = Vector3(1.1, 0.9, 1)
				lean = -0.1
			else:
				sc = Vector3(0.92, 1.08, 1)
				lean = 0.3
		S.DODGE:
			sc = Vector3(1.3, 0.55, 1)
		S.HITSTUN:
			sc = Vector3(1.1, 0.9, 1)
		S.HEAL:
			sc = Vector3(1.0, 0.95, 1)
		S.FREE:
			if not is_on_floor():
				sc = Vector3(0.9, 1.12, 1)
	var target_scale := Vector3(sc.x * sx, sc.y, 1)
	sprite.scale = sprite.scale.lerp(target_scale, minf(1.0, 25.0 * delta))
	sprite.position = sprite.position.lerp(facing * lean, minf(1.0, 20.0 * delta))

	var col := Color.WHITE
	if invulnerable:
		col = Color(0.6, 0.85, 1.6)
	elif state == S.HEAL:
		col = Color(0.8, 1.3, 0.85)
	if flash_time > 0.0:
		col = flash_color
	sprite_mat.albedo_color = col
