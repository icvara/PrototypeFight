extends CharacterBody3D
## Data-driven monster.
## Behaviour: wander -> pick a target (the player OR a monster of another species) ->
## chase -> telegraphed attack (windup with ground marker) -> active -> recover (punish window).
## Same species = allies: they avoid hitting each other (friendly fire still happens by mistake).
## Monsters lose interest when the target gets too far, they stray too far from home,
## or nothing has been hit (either way) for a while.

signal died(enemy)

const Factory = preload("res://scripts/sprite_factory.gd")
const Projectile = preload("res://scripts/projectile.gd")
const Settings = preload("res://scripts/settings.gd")

enum S { WANDER, CHASE, WINDUP, ACTIVE, RECOVER, STAGGER, DEAD, DODGE }

const DODGE_TIME := 0.38
const DODGE_SPEED := 11.0
# player_like species use the player's fluid dodge numbers
const PL_DODGE_TIME := 0.36
const PL_DODGE_SPEED := 13.0
const PL_IFRAME_END := 0.26
const PL_CHAIN_AT := 0.2
const DODGE_REACT_RANGE := 3.8

const GRAVITY := 22.0
const MAX_ATTACKERS := 3  # at most N non-rare monsters attacking the PLAYER at once
const JUMP_CLEAR := 0.6   # player feet this high above the monster's = slam shockwave misses
const BAR_W := 0.9

# Targeting / interest
const HUNT_RANGE := 0.6       # other species are noticed at aggro * this (the player at full aggro)
const PLAYER_BIAS := 0.8      # the player counts as this much closer when picking a target
const INTEREST_TIME := 10.0   # seconds of chasing without any hit (given or taken) before giving up
const LEASH_MULT := 1.8       # give up when the target is farther than aggro * this
const HOME_LEASH := 30.0      # give up when this far from where it lives
const IGNORE_TIME := 6.0      # after giving up, ignore that target for this long

var species_id := ""
var data: Dictionary = {}
var player
var group_id := 0
var hp := 1
var max_hp := 1
var radius := 0.4
var height := 1.0
var hover := 0.0
var approach_dist := 2.0

var state: S = S.WANDER
var state_time := 0.0
var stagger_time := 0.5
var attack: Dictionary = {}
var attack_cd := 0.0
var facing := Vector3(0, 0, 1)
var home := Vector3.ZERO
var wander_target := Vector3.ZERO
var wander_wait := 0.0
var poise_acc := 0.0
var has_hit := false
var aggro := false
var flash_time := 0.0
var knock := Vector3.ZERO
var strafe_sign := 1.0
var bob_t := 0.0

var target = null            # player or another monster
var interest := 0.0
var ignore: Dictionary = {}  # node -> seconds left
var scan_t := 0.0
var last_hit_by_player := false

# One shared list of monsters per physics frame (instead of every monster querying the group).
static var _cache_frame := -1
static var _cache: Array = []
static var _cache_attackers := 0
static var friendly_fire_log: Dictionary = {}  # "species/attack" -> same-species hits, for tuning
static var grass_patches: Array = []           # [{pos, r}] tall grass, set by game.gd
static var pack_homes: Dictionary = {}         # group_id -> roaming centre shared by the pack

# Roaming: each pack wanders around a shared centre that drifts across the map over time.
const ROAM_RADIUS := 7.0          # members wander this far around the pack centre
const ROAM_MOVE_CHANCE := 0.3     # chance, each time a member picks a new spot, that the pack relocates
const ROAM_MOVE_DIST := Vector2(8.0, 16.0)
const ROAM_LIMIT := 40.0          # keep pack centres inside the walls

# Discretion mode: a monster that hasn't spotted you can't notice you behind cover or in tall grass.
const NOTICE_ALWAYS := 2.0  # bumping into a monster always gets you noticed
const EYE_HEIGHT := 0.8     # fraction of the monster's height its eyes are at

var ally_hits: Array = []    # monsters already hit by the current attack
var line_blocked := false    # an ally stands in the way of every attack option -> reposition
var invulnerable := false
var dodge_cd := 0.0
var dodge_dir := Vector3.ZERO
var jump_cd := 0.0
var jump_request := 0.0  # > 0: vertical launch speed to apply this frame

var sprite: MeshInstance3D
var sprite_mat: StandardMaterial3D
var col_shape: CollisionShape3D
var hp_bg: MeshInstance3D
var hp_fill: MeshInstance3D
var name_label: Label3D
var marker_root: Node3D
var marker_fill: Node3D
var marker_mat: StandardMaterial3D


func setup(id: String, d: Dictionary, p, gid: int) -> void:
	species_id = id
	data = d
	player = p
	group_id = gid
	max_hp = ceili(float(d["hp"]) * Settings.enemy_hp_mult)
	hp = max_hp
	var size: Vector2 = d["size"]
	radius = size.x * 0.32
	height = size.y
	hover = float(d.get("hover", 0.0))
	approach_dist = 99.0
	for key in d["attacks"]:
		var a: Dictionary = d["attacks"][key]
		if a.get("combo_only", false):
			continue
		var r: Vector2 = a["range"]
		approach_dist = minf(approach_dist, r.y * 0.8)


func _ready() -> void:
	add_to_group("enemies")
	collision_layer = 4
	collision_mask = 1 | 4

	col_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = radius
	cap.height = maxf(height, radius * 2.0 + 0.01)
	col_shape.shape = cap
	col_shape.position.y = cap.height * 0.5
	add_child(col_shape)

	var size: Vector2 = data["size"]
	sprite = Factory.make_billboard(Factory.creature_texture(data["shape"], data["color"], data["eye"]), size.x, size.y)
	sprite_mat = sprite.material_override as StandardMaterial3D
	add_child(sprite)
	add_child(Factory.make_shadow(radius * 1.5))

	var bar_y := height + hover + 0.3
	hp_bg = Factory.make_bar(Color(0, 0, 0, 0.6), BAR_W + 0.04, 0.12, 2)
	hp_bg.position.y = bar_y
	add_child(hp_bg)
	var fill_col := Color(0.9, 0.2, 0.2)
	match String(data["rarity"]):
		"uncommon": fill_col = Color(0.35, 0.7, 1.0)
		"rare": fill_col = Color(1.0, 0.8, 0.2)
	hp_fill = Factory.make_bar(fill_col, BAR_W, 0.08, 3)
	hp_fill.position.y = bar_y
	add_child(hp_fill)

	if data["rarity"] == "rare":
		name_label = Label3D.new()
		name_label.text = "* %s *" % data["name"]
		name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		name_label.no_depth_test = true
		name_label.font_size = 48
		name_label.outline_size = 10
		name_label.pixel_size = 0.005
		name_label.modulate = Color(1.0, 0.85, 0.3)
		name_label.position.y = bar_y + 0.3
		add_child(name_label)

	_update_hp_bar()
	if not pack_homes.has(group_id):
		pack_homes[group_id] = Vector3(global_position.x, 0, global_position.z)
	home = pack_homes[group_id]
	wander_target = global_position
	var ang := randf() * TAU
	facing = Vector3(sin(ang), 0, cos(ang))
	strafe_sign = 1.0 if randf() < 0.5 else -1.0
	wander_wait = randf_range(0.5, 2.5)
	bob_t = randf() * 10.0
	scan_t = randf_range(0.0, 0.5)


func is_alive() -> bool:
	return state != S.DEAD


func is_attacking() -> bool:
	return state == S.WINDUP or state == S.ACTIVE


# ---------------------------------------------------------------- main loop

func _physics_process(delta: float) -> void:
	if state == S.DEAD:
		return
	state_time += delta
	attack_cd = maxf(attack_cd - delta, 0.0)
	flash_time = maxf(flash_time - delta, 0.0)
	dodge_cd = maxf(dodge_cd - delta, 0.0)
	jump_cd = maxf(jump_cd - delta, 0.0)
	_tick_ignore(delta)

	# --- targeting
	if target != null and not _valid(target):
		target = null
	scan_t -= delta
	if scan_t <= 0.0:
		scan_t = randf_range(0.4, 0.6)
		if target == null and (state == S.WANDER or state == S.CHASE):
			var found = _scan()
			if found != null:
				_engage(found)
			elif state == S.CHASE:
				_give_up(false)

	var to_t := Vector3.ZERO
	var dist := 999.0
	if target != null:
		to_t = target.global_position - global_position
		to_t.y = 0
		dist = to_t.length()
	var dir_t := to_t / dist if target != null and dist > 0.001 else facing

	var speed: float = float(data["speed"]) * _m(Settings.enemy_speed_mult)
	if _pl() and dist > 5.0 and state == S.CHASE:
		speed = float(data.get("run_speed", speed))  # sprints to close distance, like the player
	var hvel := Vector3.ZERO

	# --- dodgers react to the player's swings
	if _valid(player):
		var to_pl: Vector3 = player.global_position - global_position
		to_pl.y = 0
		if _can_react_dodge(to_pl.length()):
			dodge_cd = float(data.get("dodge_cooldown", 1.0))
			if randf() < float(data.get("dodge_chance", 0.5)):
				_start_dodge(to_pl.normalized())

	# --- losing interest (never mid-swing)
	if target != null and (state == S.CHASE or state == S.RECOVER or state == S.STAGGER):
		interest -= delta
		if interest <= 0.0 or dist > float(data["aggro"]) * LEASH_MULT \
				or global_position.distance_to(home) > HOME_LEASH:
			_give_up(true)
			dist = 999.0
			dir_t = facing

	match state:
		S.WANDER:
			hvel = _wander(delta, speed)
			var esc_w := _escape_dir()
			if esc_w != Vector3.ZERO:
				hvel = esc_w * speed

		S.CHASE:
			if target == null:
				_set_state(S.WANDER)
			else:
				_turn_toward(dir_t, 14.0 if _pl() else 8.0, delta)
				# Standing in someone's telegraph? Get out first (dodgers roll out).
				var esc := _escape_dir()
				if esc != Vector3.ZERO:
					if data.get("dodger", false) and dodge_cd <= 0.0 and is_on_floor():
						dodge_cd = float(data.get("dodge_cooldown", 1.0))
						dodge_dir = esc
						_set_state(S.DODGE)
					else:
						hvel = esc * speed * 1.2
				else:
					var atk := _choose_attack(dist, dir_t)
					if not atk.is_empty():
						_start_attack(atk)
					else:
						hvel = _chase_move(dist, dir_t, speed)
						_try_hop(dist)

		S.WINDUP:
			var w := _windup_time()
			var track: float = attack.get("track", 0.9)
			if state_time < w * track and target != null:
				_turn_toward(dir_t, 14.0 if _pl() else 10.0, delta)
			_update_marker(state_time / w)
			# A friend stepped into the zone early in the windup: hold the attack.
			if state_time < w * 0.7 and _ally_in_zone(dist):
				_clear_marker()
				attack_cd = 0.25
				line_blocked = true
				_set_state(S.CHASE)
			elif state_time >= w:
				_begin_active(dist, dir_t)

		S.ACTIVE:
			hvel = _active_move()
			if state == S.ACTIVE and state_time >= float(attack["active"]):
				_set_state(S.RECOVER)

		S.RECOVER:
			if state_time >= _recover_time():
				var nxt: String = attack.get("next", "")
				# Combo follow-ups are re-checked too: stop the combo rather than hit a friend.
				if nxt != "" and target != null and not _blocks_ally(data["attacks"][nxt], dist, dir_t):
					_start_attack(data["attacks"][nxt])
				else:
					var cd: Vector2 = data["cooldown"]
					attack_cd = randf_range(cd.x, cd.y) * _m(Settings.enemy_cooldown_mult)
					strafe_sign = 1.0 if randf() < 0.5 else -1.0
					_set_state(S.CHASE if target != null else S.WANDER)

		S.STAGGER:
			if state_time >= stagger_time:
				_set_state(S.CHASE if target != null else S.WANDER)

		S.DODGE:
			var dt := PL_DODGE_TIME if _pl() else DODGE_TIME
			var k := clampf(state_time / dt, 0.0, 1.0)
			if _pl():
				# same ease-out burst as the player's fluid dodge
				hvel = dodge_dir * lerpf(PL_DODGE_SPEED, speed, 1.0 - (1.0 - k) * (1.0 - k))
			else:
				hvel = dodge_dir * lerpf(DODGE_SPEED, 2.0, k)
			invulnerable = state_time >= 0.02 and state_time <= (PL_IFRAME_END if _pl() else 0.3)
			if state_time >= dt:
				_set_state(S.CHASE if target != null else S.WANDER)
				if data.get("counter", false):
					attack_cd = 0.0  # punish the whiffed swing right away
				_turn_toward(dir_t, 100.0, 1.0)

	hvel += knock
	knock = knock.move_toward(Vector3.ZERO, 18.0 * delta)
	if not is_on_floor() and state == S.CHASE and target != null:
		hvel = dir_t * speed  # commit to the hop toward the target
	velocity.x = hvel.x
	velocity.z = hvel.z
	if jump_request > 0.0:
		velocity.y = jump_request
		jump_request = 0.0
	elif is_on_floor() and velocity.y <= 0.0:
		velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()

	# Charging into a wall/rock stuns the monster: a reward for baiting it.
	if state == S.ACTIVE and attack.get("bonk", false) and is_on_wall():
		_stagger(1.4)

	_update_visuals(delta)


# ---------------------------------------------------------------- targeting

func _valid(n) -> bool:
	return n != null and is_instance_valid(n) and n.is_alive()


func _hostile(n) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	if n == player:
		return true
	return n.species_id != species_id


func _flat_dist(n) -> float:
	var v: Vector3 = n.global_position - global_position
	return Vector2(v.x, v.z).length()


## Closest thing worth fighting: the player (slightly preferred) or another species.
func _scan():
	var best = null
	var best_score := INF
	var aggro_r := float(data["aggro"])
	if _valid(player) and not ignore.has(player):
		var d := _flat_dist(player)
		if d < aggro_r and can_see_player(d):
			best = player
			best_score = d * PLAYER_BIAS
	if data.get("hunts", true):
		var hunt_r := aggro_r * HUNT_RANGE
		for e in _others():
			if e == self or not is_instance_valid(e) or not e.is_alive() or e.species_id == species_id or ignore.has(e):
				continue
			var d := _flat_dist(e)
			if d < hunt_r and d < best_score:
				best = e
				best_score = d
	return best


## Discretion mode: can this monster notice the player right now? Only used for NOTICING:
## a monster already chasing you keeps following, even into grass or behind a rock.
func can_see_player(d: float) -> bool:
	if not Settings.stealth_enabled or d < NOTICE_ALWAYS:
		return true
	# Tall grass hides you, unless you give yourself away by attacking.
	if not player.is_attacking() and is_in_grass(player.global_position):
		return false
	# Line of sight: rocks, trees and walls block the view.
	var eye := global_position + Vector3(0, hover + height * EYE_HEIGHT, 0)
	var q := PhysicsRayQueryParameters3D.create(eye, player.global_position + Vector3(0, 0.8, 0), 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


static func is_in_grass(pos: Vector3) -> bool:
	if pos.y > 1.0:
		return false  # jumping / standing on a rock above the grass
	for g in grass_patches:
		var c: Vector3 = g["pos"]
		var r: float = g["r"]
		if Vector2(pos.x - c.x, pos.z - c.z).length_squared() < r * r:
			return true
	return false


func _engage(t, from_pack: bool = false) -> void:
	if not _valid(t):
		return
	var was_idle := target == null
	target = t
	interest = INTEREST_TIME
	aggro = true
	if state == S.WANDER:
		attack_cd = randf_range(0.4, 1.2)
		_set_state(S.CHASE)
	# The pack joins in.
	if was_idle and not from_pack:
		for e in _others():
			if e != self and is_instance_valid(e) and e.is_alive() and e.group_id == group_id and e.target == null:
				e._engage(t, true)


## Lose interest: back to wandering around home, and ignore that target for a while.
func _give_up(remember: bool) -> void:
	if remember and target != null and is_instance_valid(target):
		ignore[target] = IGNORE_TIME
	target = null
	aggro = false
	line_blocked = false
	_clear_marker()
	wander_target = home
	wander_wait = 0.0
	_set_state(S.WANDER)


func _tick_ignore(delta: float) -> void:
	if ignore.is_empty():
		return
	for k in ignore.keys():
		ignore[k] -= delta
		if ignore[k] <= 0.0 or not is_instance_valid(k):
			ignore.erase(k)


## Kept for scripts/tests: make this monster (and its pack) go after the player.
func alert() -> void:
	if target == null:
		_engage(player)


# ---------------------------------------------------------------- movement

func _wander(delta: float, speed: float) -> Vector3:
	home = pack_homes.get(group_id, home)
	wander_wait -= delta
	var to_w := wander_target - global_position
	to_w.y = 0
	if to_w.length() < 0.5 or (is_on_wall() and state_time > 1.0):
		if wander_wait <= 0.0:
			# Sometimes the whole pack moves on to a new area.
			if randf() < ROAM_MOVE_CHANCE and _flat_to(home) < ROAM_RADIUS + 2.0:
				var a := randf() * TAU
				var d := randf_range(ROAM_MOVE_DIST.x, ROAM_MOVE_DIST.y)
				var h := home + Vector3(cos(a), 0, sin(a)) * d
				h.x = clampf(h.x, -ROAM_LIMIT, ROAM_LIMIT)
				h.z = clampf(h.z, -ROAM_LIMIT, ROAM_LIMIT)
				pack_homes[group_id] = h
				home = h
			var a2 := randf() * TAU
			wander_target = home + Vector3(cos(a2), 0, sin(a2)) * sqrt(randf()) * ROAM_RADIUS
			wander_wait = randf_range(0.6, 2.0)
			state_time = 0.0
		if to_w.length() < 0.5:
			return Vector3.ZERO
	_turn_toward(to_w.normalized(), 5.0, delta)
	# travel briskly when far from the pack (after a chase, or when the pack moved on)
	var pace := 0.7 if _flat_to(home) > ROAM_RADIUS + 2.0 else 0.45
	return to_w.normalized() * speed * pace


func _flat_to(p: Vector3) -> float:
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()


func _chase_move(dist: float, dir_t: Vector3, speed: float) -> Vector3:
	var side := dir_t.cross(Vector3.UP) * strafe_sign
	if line_blocked:
		# An ally is in the way: circle around the target to find a clear line.
		return (side * 0.9 + dir_t * (0.3 if dist > approach_dist else -0.2)).normalized() * speed * 0.8
	var keep: float = data.get("keep_range", 0.0)
	if keep > 0.0:
		if dist < keep - 1.5:
			return -dir_t * speed * 0.8
		elif dist > keep + 1.5:
			return dir_t * speed
		return side * speed * 0.5
	if dist > approach_dist:
		return dir_t * speed
	return side * speed * 0.35  # circle while waiting for the cooldown


func _active_move() -> Vector3:
	match String(attack["kind"]):
		"lunge":
			# Player contact. You can hop over a lunge if your feet clear the monster's height.
			if not has_hit and _valid(player) and _h(player) < height * 0.9 \
					and _flat_dist(player) < radius + 0.5 + float(attack.get("width", 1.0)) * 0.3:
				has_hit = player.take_hit(_damage(), global_position)
				if has_hit:
					interest = INTEREST_TIME
			# Monster contact: whatever is right in front of the dash (not packmates beside it).
			for e in _others():
				if e == self or not is_instance_valid(e) or not e.is_alive() or e in ally_hits:
					continue
				var to_e: Vector3 = e.global_position - global_position
				to_e.y = 0
				if _in_lane(to_e, facing, radius + e.radius + 0.3, float(attack.get("width", 1.0)) * 0.5 + e.radius * 0.5):
					_strike(e)
			return facing * float(attack["speed"]) * _m(Settings.enemy_speed_mult)
		"melee":
			return facing * float(attack.get("step", 0.0)) * (1.0 - state_time / float(attack["active"]))
	return Vector3.ZERO


# ---------------------------------------------------------------- attacks

func _choose_attack(dist: float, dir_t: Vector3) -> Dictionary:
	line_blocked = false
	if attack_cd > 0.0:
		return {}
	if target == player and data["rarity"] != "rare" and not _pl() and _attackers_count() >= MAX_ATTACKERS:
		return {}
	var options: Array = []
	var total := 0.0
	var in_range := 0
	for key in data["attacks"]:
		var a: Dictionary = data["attacks"][key]
		if a.get("combo_only", false):
			continue
		var r: Vector2 = a["range"]
		if dist >= r.x and dist <= r.y:
			in_range += 1
			if _blocks_ally(a, dist, dir_t):
				continue  # would hit a friend: pick something else or reposition
			options.append(a)
			total += float(a["weight"])
	if options.is_empty():
		line_blocked = in_range > 0
		return {}
	var roll := randf() * total
	for a in options:
		roll -= float(a["weight"])
		if roll <= 0.0:
			return a
	return options[-1]


## Monsters currently attacking the player (for the MAX_ATTACKERS fairness rule).
func _attackers_count() -> int:
	_others()
	return _cache_attackers - (1 if is_attacking() and target == player else 0)


## All monsters, refreshed once per physics frame and shared by every monster.
func _others() -> Array:
	var f := Engine.get_physics_frames()
	if f != _cache_frame:
		_cache_frame = f
		_cache = get_tree().get_nodes_in_group("enemies")
		_cache_attackers = 0
		for e in _cache:
			if e.is_attacking() and e.target != null and e.target == e.player:
				_cache_attackers += 1
	return _cache


# ---------------------------------------------------------------- zones / friendly fire

## Would attack `a`, launched from `origin` toward `fwd`, hit something at `pos`?
## `pad` widens the zone (target radius + safety margin).
func _zone_hits(a: Dictionary, origin: Vector3, fwd: Vector3, pos: Vector3, pad: float, lane_len: float) -> bool:
	var to := pos - origin
	to.y = 0
	var d := to.length()
	match String(a["kind"]):
		"melee":
			if d > float(a["reach"]) + pad:
				return false
			return d < 0.5 or fwd.angle_to(to) <= deg_to_rad(float(a["arc"])) * 0.5
		"slam":
			return d <= float(a["radius"]) + pad
		"lunge":
			var length := float(a["speed"]) * _m(Settings.enemy_speed_mult) * float(a["active"]) + radius
			return _in_lane(to, fwd, length, float(a.get("width", 1.0)) * 0.5 + pad)
		"projectile":
			return _in_lane(to, fwd, lane_len, 0.4 + pad)
	return false


func _in_lane(to: Vector3, fwd: Vector3, length: float, half_width: float) -> bool:
	var along := to.dot(fwd)
	if along < 0.0 or along > length:
		return false
	return (to - fwd * along).length() <= half_width


## Is this monster's current (telegraphed or ongoing) attack about to hit `pos`?
func threatens(pos: Vector3, pad: float) -> bool:
	if state == S.WINDUP or (state == S.ACTIVE and attack.get("kind", "") == "lunge"):
		return _zone_hits(attack, global_position, facing, pos, pad, 12.0)
	return false


func _is_ally(e) -> bool:
	return e != self and is_instance_valid(e) and e.is_alive() and e.species_id == species_id


## Planning: would this attack, aimed at the target, also hit a same-species ally?
func _blocks_ally(a: Dictionary, dist: float, dir_t: Vector3) -> bool:
	for e in _others():
		if not _is_ally(e) or e.global_position.distance_squared_to(global_position) > 256.0:
			continue
		if _zone_hits(a, global_position, dir_t, e.global_position, e.radius + 0.2, dist + 1.0):
			return true
	return false


func _ally_in_zone(dist: float) -> bool:
	for e in _others():
		if not _is_ally(e) or e.global_position.distance_squared_to(global_position) > 256.0:
			continue
		if _zone_hits(attack, global_position, facing, e.global_position, e.radius, dist + 1.0):
			return true
	return false


## If anyone's telegraph (ally or enemy) covers us, the direction that gets out fastest.
func _escape_dir() -> Vector3:
	for e in _others():
		if e == self or not is_instance_valid(e) or not e.is_alive():
			continue
		if e.global_position.distance_squared_to(global_position) > 196.0:
			continue
		if e.threatens(global_position, radius + 0.3):
			var away: Vector3 = global_position - e.global_position
			away.y = 0
			if away.length() < 0.01:
				away = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
			if e.attack["kind"] == "slam":
				return away.normalized()
			var side: Vector3 = e.facing.cross(Vector3.UP)
			return (side if side.dot(away) >= 0.0 else -side).normalized()
	return Vector3.ZERO


## Deal this attack's damage to another monster (enemy species or, by mistake, an ally).
func _strike(e) -> void:
	ally_hits.append(e)
	if e.species_id == species_id:
		friendly_fire_log["%s/%s" % [species_id, attack["kind"]]] = int(friendly_fire_log.get("%s/%s" % [species_id, attack["kind"]], 0)) + 1
	else:
		interest = INTEREST_TIME
	e.take_hit(_damage(), 1.0, global_position, self)


func _hit_monsters_in_zone() -> void:
	for e in _others():
		if e == self or not is_instance_valid(e) or not e.is_alive() or e in ally_hits:
			continue
		if _zone_hits(attack, global_position, facing, e.global_position, e.radius, 0.0):
			_strike(e)


func _start_attack(a: Dictionary) -> void:
	attack = a
	has_hit = false
	ally_hits.clear()
	_set_state(S.WINDUP)
	_make_marker()


## Dodgers watch the player's swings: when one starts near them, they may roll.
## They can't roll mid-attack or during the first half of their recovery (punish window).
func _can_react_dodge(dist: float) -> bool:
	if not data.get("dodger", false) or dodge_cd > 0.0 or not is_on_floor():
		return false
	if dist > DODGE_REACT_RANGE or not player.is_attack_starting():
		return false
	if state == S.CHASE or state == S.WANDER:
		return true
	if _pl():
		# player rules: chain dodge after 0.2 s, cancel recovery into a dodge after 35%
		if state == S.DODGE:
			return state_time >= PL_CHAIN_AT
		return state == S.RECOVER and state_time > _recover_time() * 0.35
	return state == S.RECOVER and state_time > _recover_time() * 0.5


func _start_dodge(dir_away_from: Vector3) -> void:
	_clear_marker()
	if target == null:
		_engage(player)
	var side := dir_away_from.cross(Vector3.UP) * (1.0 if randf() < 0.5 else -1.0)
	dodge_dir = (side - dir_away_from * randf_range(0.3, 0.9)).normalized()  # sideways + away
	_set_state(S.DODGE)


## Jumpers hop when the target stands on something above them (not mid-jump),
## or when a rock blocks their path to a higher target.
func _try_hop(dist: float) -> void:
	if not data.get("jumper", false) or jump_cd > 0.0 or not is_on_floor() or target == null:
		return
	var dh := _h(target)
	if dh < 0.5 or not target.is_on_floor():
		return
	if dist < 3.5 or is_on_wall():
		jump_request = _launch_speed(dh + 0.6)
		jump_cd = 1.0


func _launch_speed(rise: float) -> float:
	return sqrt(2.0 * GRAVITY * clampf(rise, 0.5, 4.0))


func _begin_active(_dist: float, _dir_t: Vector3) -> void:
	_clear_marker()
	_set_state(S.ACTIVE)
	# Jumping attacks always leave the ground.
	if attack.get("leap", false) and is_on_floor():
		jump_request = _launch_speed(1.2)
	# Leaping bite: a jumper's lunge arcs up when the target stands above it
	# (not when the player is mid-jump: jumping over bites still works).
	elif attack["kind"] == "lunge" and data.get("jumper", false) and is_on_floor() \
			and target != null and target.is_on_floor() and _h(target) > 0.4:
		jump_request = _launch_speed(_h(target) + 0.5)
	var p_ok := _valid(player)
	match String(attack["kind"]):
		"melee":
			if p_ok and _zone_hits(attack, global_position, facing, player.global_position, 0.35, 0.0) \
					and _h(player) < height + 0.5:
				if player.take_hit(_damage(), global_position):
					interest = INTEREST_TIME
			_hit_monsters_in_zone()
		"slam":
			# Ground shockwave: jump over it.
			var rad: float = attack["radius"]
			if p_ok and _flat_dist(player) <= rad + 0.3 and _h(player) < JUMP_CLEAR:
				if player.take_hit(_damage(), global_position):
					interest = INTEREST_TIME
			_hit_monsters_in_zone()
			_slam_pulse(rad, attack["tell"])
		"projectile":
			_fire()


func _fire() -> void:
	var count: int = attack.get("count", 1)
	var spread := deg_to_rad(float(attack.get("spread", 0.0)))
	# Fire from the body and aim at the target's centre, so shots follow it
	# up onto rocks or into the air (pitch is locked at release time).
	var origin := global_position + Vector3(0, hover + height * 0.5, 0) + facing * 0.5
	var aim := origin + facing * 8.0
	if target != null:
		var centre_y: float = 0.9 if target == player else target.hover + target.height * 0.5
		aim = target.global_position + Vector3(0, centre_y, 0)
	var to_t := aim - origin
	var flat_dist := maxf(Vector2(to_t.x, to_t.z).length(), 0.5)
	for i in count:
		var off := 0.0 if count == 1 else lerpf(-spread, spread, float(i) / (count - 1))
		var p = Projectile.new()
		p.dir = (facing.rotated(Vector3.UP, off) * flat_dist + Vector3(0, to_t.y, 0)).normalized()
		p.speed = float(attack["proj_speed"]) * _m(Settings.enemy_speed_mult)
		p.damage = _damage()
		p.player = player
		p.shooter = self
		p.color = attack["tell"]
		get_parent().add_child(p)
		p.global_position = origin


func _damage() -> int:
	return ceili(float(attack["damage"]) * _m(Settings.enemy_damage_mult))


func _pl() -> bool:
	return data.get("player_like", false)


## Difficulty multiplier, or 1.0 for player_like species (they use the player's raw numbers).
func _m(value: float) -> float:
	return 1.0 if _pl() else value


## Height of `n`'s feet above ours.
func _h(n) -> float:
	return n.global_position.y - global_position.y


func _windup_time() -> float:
	var w: float = float(attack["windup"]) * _m(Settings.enemy_windup_mult)
	if _enraged():
		w *= 0.8
	return w


func _recover_time() -> float:
	var r: float = float(attack["recover"]) * _m(Settings.enemy_recover_mult)
	if _enraged():
		r *= 0.8
	return r


func _enraged() -> bool:
	return data["rarity"] == "rare" and hp * 2 <= max_hp


# ---------------------------------------------------------------- telegraphs

func _make_marker() -> void:
	_clear_marker()
	var kind: String = attack["kind"]
	var col: Color = attack["tell"]
	marker_root = Node3D.new()
	marker_root.position.y = 0.05
	add_child(marker_root)
	marker_fill = Node3D.new()
	marker_root.add_child(marker_fill)

	var mesh: Mesh
	var offset := Vector3.ZERO
	match kind:
		"melee":
			mesh = Factory.arc_mesh(float(attack["reach"]), float(attack["arc"]))
		"slam":
			mesh = Factory.disc_mesh(float(attack["radius"]))
		"lunge":
			var length := float(attack["speed"]) * _m(Settings.enemy_speed_mult) * float(attack["active"]) + radius
			var b := BoxMesh.new()
			b.size = Vector3(float(attack["width"]), 0.01, length)
			mesh = b
			offset = Vector3(0, 0, -length * 0.5)
		"projectile":
			var b := BoxMesh.new()
			b.size = Vector3(0.25, 0.01, 8.0)
			mesh = b
			offset = Vector3(0, 0, -4.0)

	var bg := MeshInstance3D.new()
	bg.mesh = mesh
	bg.position = offset
	bg.material_override = Factory.flat_material(Color(col.r, col.g, col.b, 0.15))
	bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker_root.add_child(bg)

	marker_mat = Factory.flat_material(Color(col.r, col.g, col.b, 0.3))
	marker_mat.render_priority = 2
	var fill := MeshInstance3D.new()
	fill.mesh = mesh
	fill.position = offset + Vector3(0, 0.01, 0)
	fill.material_override = marker_mat
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker_fill.add_child(fill)
	_update_marker(0.0)


## The filled part grows during the windup: when it's full, the hit lands.
func _update_marker(t: float) -> void:
	if marker_root == null:
		return
	marker_root.basis = Basis.looking_at(facing, Vector3.UP)
	t = clampf(t, 0.02, 1.0)
	var kind: String = attack["kind"]
	if kind == "lunge" or kind == "projectile":
		marker_fill.scale = Vector3(1, 1, t)
	else:
		marker_fill.scale = Vector3(t, 1, t)
	var c := marker_mat.albedo_color
	c.a = lerpf(0.25, 0.6, t)
	marker_mat.albedo_color = c


func _clear_marker() -> void:
	if marker_root != null:
		marker_root.queue_free()
		marker_root = null
		marker_fill = null


func _slam_pulse(rad: float, col: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = Factory.disc_mesh(rad)
	var m := Factory.flat_material(Color(col.r, col.g, col.b, 0.7))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(mi)
	mi.global_position = global_position + Vector3(0, 0.08, 0)
	mi.scale = Vector3(0.6, 1, 0.6)
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(1.1, 1, 1.1), 0.3)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.3)
	tw.chain().tween_callback(mi.queue_free)


# ---------------------------------------------------------------- damage

## `attacker`: the player, another monster, or null. Hostile attackers get retaliated against.
func take_hit(dmg: int, poise: float, from: Vector3, attacker = null) -> void:
	if state == S.DEAD or invulnerable:
		return
	hp -= dmg
	flash_time = 0.1
	last_hit_by_player = attacker != null and attacker == player
	_update_hp_bar()
	if _hostile(attacker) and _valid(attacker):
		ignore.erase(attacker)
		if target == null:
			_engage(attacker)
		elif attacker == target:
			interest = INTEREST_TIME
		elif randf() < 0.5:
			target = attacker  # turn on whoever is hitting us
			interest = INTEREST_TIME
	var push := global_position - from
	push.y = 0
	if hp <= 0:
		_die()
		return
	poise_acc += poise
	if poise_acc >= float(data["poise"]):
		poise_acc = 0.0
		knock = push.normalized() * (5.0 if radius < 0.6 else 2.5)
		_stagger(0.5)


func _stagger(t: float) -> void:
	_clear_marker()
	stagger_time = t
	_set_state(S.STAGGER)


func _die() -> void:
	_clear_marker()
	state = S.DEAD
	remove_from_group("enemies")
	col_shape.set_deferred("disabled", true)
	hp_bg.visible = false
	hp_fill.visible = false
	if name_label != null:
		name_label.visible = false
	sprite_mat.albedo_color = Color(3, 3, 3)
	died.emit(self)
	var tw := create_tween()
	tw.tween_property(sprite, "scale", Vector3(1.6, 0.05, 1.0), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_callback(queue_free)


# ---------------------------------------------------------------- visuals

func _update_hp_bar() -> void:
	var ratio := clampf(float(hp) / max_hp, 0.0, 1.0)
	var q := hp_fill.mesh as QuadMesh
	q.size = Vector2(BAR_W * ratio, 0.08)
	q.center_offset = Vector3(-BAR_W * (1.0 - ratio) * 0.5, 0, 0)


func _update_visuals(delta: float) -> void:
	bob_t += delta
	var base_y := hover + (sin(bob_t * 4.0) * 0.12 if hover > 0.0 else 0.0)
	var sc := Vector3(1, 1, 1)
	var col := Color.WHITE
	var jitter := 0.0
	match state:
		S.WINDUP:
			var t := clampf(state_time / _windup_time(), 0.0, 1.0)
			var tell: Color = attack["tell"]
			col = Color.WHITE.lerp(Color(tell.r * 2.2, tell.g * 2.2, tell.b * 2.2), t)
			sc = Vector3(1.0 + 0.12 * t, 1.0 - 0.15 * t, 1)
			jitter = 0.04 * t
		S.ACTIVE:
			sc = Vector3(0.9, 1.12, 1)
		S.RECOVER:
			col = Color(0.75, 0.75, 0.8)  # visibly "open" = punish window
		S.DODGE:
			sc = Vector3(1.3, 0.55, 1)
			if invulnerable:
				col = Color(0.6, 0.85, 1.6)
		S.STAGGER:
			col = Color(0.6, 0.6, 1.2)
			sc = Vector3(1.1, 0.85, 1)
			jitter = 0.05
	if _enraged() and state != S.WINDUP:
		col = col * Color(1.4, 0.8, 0.8)
	if flash_time > 0.0:
		col = Color(4, 4, 4)

	var sx := signf(sprite.scale.x) if sprite.scale.x != 0.0 else 1.0
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var side := facing.dot(cam.global_transform.basis.x)
		if side > 0.2:
			sx = 1.0
		elif side < -0.2:
			sx = -1.0
	sprite.scale = Vector3(sc.x * sx, sc.y, 1)
	sprite.position = Vector3(randf_range(-jitter, jitter), base_y, 0)
	col.a = 1.0
	sprite_mat.albedo_color = col


func _set_state(s: S) -> void:
	state = s
	state_time = 0.0
	if s != S.DODGE:
		invulnerable = false


func _turn_toward(dir: Vector3, rate: float, delta: float) -> void:
	if dir.length() < 0.001:
		return
	var a := atan2(facing.x, facing.z)
	var b := atan2(dir.x, dir.z)
	a = lerp_angle(a, b, minf(1.0, rate * delta))
	facing = Vector3(sin(a), 0, cos(a))
