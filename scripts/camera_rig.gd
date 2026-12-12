extends Node3D
## Third-person orbit camera with optional lock-on (toggle in pause menu).

const Settings = preload("res://scripts/settings.gd")
const Factory = preload("res://scripts/sprite_factory.gd")

var target  # player
var lock_target = null
var yaw := 0.0
var pitch := -0.35
var shake := 0.0
var spring: SpringArm3D
var cam: Camera3D
var lock_marker: MeshInstance3D
var recenter_time := 0.0
var recenter_yaw := 0.0
var fixed_yaw := 0.0     # target angle of the fixed camera (multiple of FIXED_STEP)
var stick_flicked := false
var manual_idle := 99.0  # seconds since the last manual camera input (mouse / stick / keys)

# Auto-follow (Settings.camera_auto_follow): while you move and leave the camera alone,
# it swings gently behind you, so keyboard-only play rarely needs the camera keys.
const FOLLOW_DELAY := 0.8      # wait this long after manual camera input
const FOLLOW_RATE := 1.6       # how fast it swings behind (per second, eased)
const FOLLOW_MAX_ANGLE := 2.4  # don't swing around when running toward the camera

# Fixed camera (Settings.fixed_camera): 2D-style view from a set 45-degree angle that just
# follows the player. No rotation, so W is always "up" on screen.
const FIXED_PITCH := -0.785    # 45 degrees down
const FIXED_DIST := 14.0
const FIXED_STEP := PI / 4.0   # Q/E (arrows, right stick flick) turn the view in 45-degree steps
const FIXED_TURN_RATE := 9.0
const FIXED_FOV := 50.0
const FREE_DIST := 5.5
const FREE_FOV := 70.0


func _ready() -> void:
	spring = SpringArm3D.new()
	spring.spring_length = 5.5
	spring.collision_mask = 0  # no camera collision: fixed distance, passes through rocks/walls
	add_child(spring)

	cam = Camera3D.new()
	cam.fov = 70.0
	cam.far = 300.0
	spring.add_child(cam)
	cam.current = true

	lock_marker = Factory.make_billboard(Factory.creature_texture("orb", Color(1.0, 0.25, 0.2), Color.WHITE, 16), 0.3, 0.3, true)
	(lock_marker.material_override as StandardMaterial3D).no_depth_test = true
	lock_marker.top_level = true
	lock_marker.visible = false
	add_child(lock_marker)

	if Settings.fixed_camera:  # start in place, no zoom-in animation
		spring.spring_length = FIXED_DIST
		cam.fov = FIXED_FOV
		yaw = fixed_yaw
		pitch = FIXED_PITCH
	if target != null:
		global_position = target.global_position + Vector3(0, 1.5, 0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if lock_target == null and not Settings.fixed_camera:
			if event.relative.length() > 1.0:
				manual_idle = 0.0
			var inv := -1.0 if Settings.invert_y else 1.0
			yaw -= event.relative.x * Settings.mouse_sensitivity
			pitch -= event.relative.y * Settings.mouse_sensitivity * inv
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event.is_action_pressed("lock_on"):
		_toggle_lock()
	# Q / E: turn the view a step (fixed camera) or snap it 45 degrees (free camera).
	if event.is_action_pressed("cam_turn_left"):
		_turn_step(1.0)
	elif event.is_action_pressed("cam_turn_right"):
		_turn_step(-1.0)
	# In the fixed view, the arrow keys turn it in steps too.
	elif Settings.fixed_camera and event is InputEventKey and event.pressed and not event.echo:
		if event.is_action("cam_left"):
			_turn_step(1.0)
		elif event.is_action("cam_right"):
			_turn_step(-1.0)


func _turn_step(dir: float) -> void:
	if Settings.fixed_camera:
		fixed_yaw = wrapf(fixed_yaw + dir * FIXED_STEP, -PI, PI)
	elif lock_target == null:
		recenter_yaw = yaw + dir * FIXED_STEP
		recenter_time = 0.25
		manual_idle = 0.0


func _toggle_lock() -> void:
	if lock_target != null:
		lock_target = null
		return
	if Settings.lock_on_enabled:
		lock_target = _find_target()
	if lock_target == null and target != null and not Settings.fixed_camera:
		# No lock: recenter camera behind the player (classic souls behaviour).
		var f: Vector3 = target.facing
		recenter_yaw = atan2(-f.x, -f.z)
		recenter_time = 0.25


func _find_target():
	var best = null
	var best_score := -INF
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	for e in get_tree().get_nodes_in_group("enemies"):
		if not e.is_alive():
			continue
		var to: Vector3 = e.global_position - target.global_position
		to.y = 0
		var d := to.length()
		if d > 22.0 or d < 0.01:
			continue
		var facing_score := fwd.dot(to / d)
		if facing_score < 0.4:
			continue
		var score := facing_score * 2.0 - d * 0.05
		if score > best_score:
			best_score = score
			best = e
	return best


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return

	var fixed: bool = Settings.fixed_camera
	var zoom_k := minf(1.0, 6.0 * delta)
	spring.spring_length = lerpf(spring.spring_length, FIXED_DIST if fixed else FREE_DIST, zoom_k)
	cam.fov = lerpf(cam.fov, FIXED_FOV if fixed else FREE_FOV, zoom_k)

	var look := Input.get_vector("cam_left", "cam_right", "cam_up", "cam_down")
	if fixed:
		# gamepad: flick the right stick left/right to turn a step
		var sx := Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)  # stick only: arrow keys step via _unhandled_input
		if absf(sx) > 0.7:
			if not stick_flicked:
				stick_flicked = true
				_turn_step(-signf(sx))
		elif absf(sx) < 0.3:
			stick_flicked = false
		yaw = lerp_angle(yaw, fixed_yaw, minf(1.0, FIXED_TURN_RATE * delta))
		pitch = lerpf(pitch, FIXED_PITCH, zoom_k)
	elif lock_target == null:
		var inv := -1.0 if Settings.invert_y else 1.0
		yaw -= look.x * 2.6 * delta
		pitch -= look.y * 1.8 * delta * inv
		manual_idle = 0.0 if look.length() > 0.1 else manual_idle + delta
		_auto_follow(delta)

	if lock_target != null:
		if not Settings.lock_on_enabled or not is_instance_valid(lock_target) or not lock_target.is_alive() \
				or lock_target.global_position.distance_to(target.global_position) > 25.0:
			lock_target = null

	if lock_target != null:
		if not fixed:  # fixed view keeps its angle; lock-on just aims the player
			var d: Vector3 = lock_target.global_position - global_position
			yaw = lerp_angle(yaw, atan2(-d.x, -d.z), minf(1.0, 8.0 * delta))
			pitch = lerpf(pitch, -0.4, minf(1.0, 4.0 * delta))
		lock_marker.visible = true
		lock_marker.global_position = lock_target.global_position + Vector3(0, lock_target.height * 0.55 + lock_target.hover, 0)
	else:
		lock_marker.visible = false

	if recenter_time > 0.0:
		recenter_time -= delta
		yaw = lerp_angle(yaw, recenter_yaw, minf(1.0, 14.0 * delta))

	if not fixed:
		pitch = clampf(pitch, -1.2, 0.4)
	global_position = global_position.lerp(target.global_position + Vector3(0, 1.5, 0), minf(1.0, 12.0 * delta))
	rotation = Vector3(pitch, yaw, 0)

	if shake > 0.0:
		shake = maxf(0.0, shake - delta * 3.0)
		cam.h_offset = randf_range(-1.0, 1.0) * shake * 0.12
		cam.v_offset = randf_range(-1.0, 1.0) * shake * 0.12
	else:
		cam.h_offset = 0.0
		cam.v_offset = 0.0


func _auto_follow(delta: float) -> void:
	if not Settings.camera_auto_follow or manual_idle < FOLLOW_DELAY or recenter_time > 0.0:
		return
	var v: Vector3 = target.velocity
	var speed := Vector2(v.x, v.z).length()
	if speed < 1.0:
		return
	var behind := atan2(-v.x, -v.z)
	var diff := angle_difference(yaw, behind)
	if absf(diff) > FOLLOW_MAX_ANGLE:
		return  # running toward the camera: don't spin around
	# faster when sprinting / rolling, eased in
	var k := minf(1.0, FOLLOW_RATE * delta * clampf(speed / 4.6, 0.5, 1.5))
	yaw += diff * k
	# drift pitch back to a comfortable default too
	pitch = lerpf(pitch, -0.35, minf(1.0, 0.8 * delta))


func add_shake(amount: float) -> void:
	shake = maxf(shake, amount)


## Yaw-only basis used for camera-relative movement.
func get_flat_basis() -> Basis:
	return Basis(Vector3.UP, yaw)
