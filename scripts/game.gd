extends Node3D
## Builds the arena, the player, the camera and the HUD, and keeps the field populated
## with monster packs (commons often, rares seldom).

const InputSetup = preload("res://scripts/input_setup.gd")
const Species = preload("res://scripts/species.gd")
const Factory = preload("res://scripts/sprite_factory.gd")
const PlayerScript = preload("res://scripts/player.gd")
const CameraRig = preload("res://scripts/camera_rig.gd")
const Enemy = preload("res://scripts/enemy.gd")
const Hud = preload("res://scripts/hud.gd")

const ARENA_HALF := 45.0
const RANDOM_GROUPS := 10       # packs placed at start (plus one guaranteed rare)
const EXTRA_MOTH_SWARMS := 2    # guaranteed Sporemoth swarms on top of the random packs
const RESPAWN_INTERVAL := 12.0  # seconds between respawn checks
const RESPAWN_MIN_DIST := 28.0  # new packs appear at least this far from the player
const SAFE_RADIUS := 15.0       # no pack spawns this close to the player start
const PACK_SPACING := 9.0
const WALL_HEIGHT := 3.5

var species: Dictionary = {}
var defeated: Dictionary = {}
var player
var rig
var hud
var next_group := 1
var pack_centers: Array = []
var total_enemies := 0   # population the area refills to
var kills := 0           # monsters the player killed
var respawn_t := 0.0


func _ready() -> void:
	Engine.time_scale = 1.0
	randomize()
	InputSetup.setup()
	species = Species.all()
	for id in species:
		defeated[id] = 0

	_build_world()

	player = PlayerScript.new()
	player.position = Vector3(0, 0.2, 0)
	add_child(player)

	rig = CameraRig.new()
	rig.target = player
	add_child(rig)
	player.cam_rig = rig

	hud = Hud.new()
	hud.game = self
	hud.player = player
	add_child(hud)
	player.died.connect(hud.show_death)

	_populate()
	_warmup_shaders()


## Draw one of each effect material for a few frames at startup, in front of the camera,
## so their shaders compile during loading instead of hitching the first fight.
func _warmup_shaders() -> void:
	var root := Node3D.new()
	add_child(root)
	root.position = Vector3(0, 0.6, -3)
	var meshes: Array = [Factory.arc_mesh(1.0, 90.0), Factory.disc_mesh(0.5), BoxMesh.new()]
	for prio in [1, 2]:
		for m in meshes:
			var mi := MeshInstance3D.new()
			mi.mesh = m
			var mat := Factory.flat_material(Color(1, 0, 0, 0.3))
			mat.render_priority = prio
			mi.material_override = mat
			mi.scale = Vector3.ONE * 0.05
			root.add_child(mi)
	var orb := Factory.make_billboard(Factory.creature_texture("orb", Color(0.8, 0.4, 1.0), Color.WHITE, 32), 0.05, 0.05, true)
	root.add_child(orb)
	var shadow := Factory.make_shadow(0.05)
	root.add_child(shadow)
	get_tree().create_timer(0.5).timeout.connect(root.queue_free)


## Initial population. Dead monsters are replaced over time by new packs (see _physics_process).
func _populate() -> void:
	Enemy.pack_homes.clear()  # static: group ids restart at 1 after a scene reload
	_spawn_group("gloomhorn")
	_spawn_group("shadowcat")
	for i in EXTRA_MOTH_SWARMS:
		_spawn_group("sporemoth")
	for i in RANDOM_GROUPS:
		_spawn_group(_pick_species())
	total_enemies = get_tree().get_nodes_in_group("enemies").size()
	hud.announce("%d monsters roam this area, and they hunt each other too..." % total_enemies, Color(1.0, 0.85, 0.3))


## Respawn: when the population drops, a new pack wanders in far from the player.
func _physics_process(delta: float) -> void:
	respawn_t += delta
	if respawn_t < RESPAWN_INTERVAL:
		return
	respawn_t = 0.0
	var alive := get_tree().get_nodes_in_group("enemies").size()
	if alive >= total_enemies - 2:
		return
	var id := _pick_species()
	var g: Vector2i = species[id]["group"]
	if alive + g.x > total_enemies + 2:
		return
	_spawn_group(id, true)


# ---------------------------------------------------------------- spawning

func _pick_species() -> String:
	var total := 0.0
	for id in species:
		total += float(species[id]["weight"])
	var roll := randf() * total
	for id in species:
		roll -= float(species[id]["weight"])
		if roll <= 0.0:
			return id
	return species.keys()[0]


func _spawn_group(id: String, respawn: bool = false) -> void:
	var d: Dictionary = species[id]
	var g: Vector2i = d["group"]
	var count := randi_range(g.x, g.y)
	var lim := ARENA_HALF - 4.0

	# Spread packs over the whole area, away from the player and from each other.
	var center := Vector3.ZERO
	var avoid: Array = pack_centers
	if respawn:
		avoid = []
		for e in get_tree().get_nodes_in_group("enemies"):
			avoid.append(e.global_position)
	for attempt in 40:
		center = Vector3(randf_range(-lim, lim), 0, randf_range(-lim, lim))
		var from_p: Vector3 = center - Vector3(player.global_position.x, 0, player.global_position.z)
		if from_p.length() < (RESPAWN_MIN_DIST if respawn else SAFE_RADIUS):
			continue
		var ok := true
		for c in avoid:
			if Vector2(center.x - c.x, center.z - c.z).length() < PACK_SPACING:
				ok = false
				break
		if ok:
			break
	if not respawn:
		pack_centers.append(center)

	var gid := next_group
	next_group += 1
	for i in count:
		var e = Enemy.new()
		e.setup(id, d, player, gid)
		e.position = center + Vector3(randf_range(-2.5, 2.5), 0.3, randf_range(-2.5, 2.5))
		add_child(e)
		e.died.connect(_on_enemy_died)


func _on_enemy_died(e) -> void:
	if not e.last_hit_by_player:
		return  # killed by another monster: no dex entry, no flask
	kills += 1
	defeated[e.species_id] += 1
	hud.refresh_dex()
	var rarity: String = e.data["rarity"]
	if rarity != "common" and player.flasks < player.max_flasks:
		player.add_flask()
		hud.announce("+1 Flask", Color(0.6, 1.0, 0.6))
	if defeated[e.species_id] == 1:
		hud.announce("New entry: %s" % e.data["name"], Color(0.8, 0.9, 1.0))


# ---------------------------------------------------------------- world

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.48, 0.78)
	sky_mat.sky_horizon_color = Color(0.72, 0.78, 0.85)
	sky_mat.ground_horizon_color = Color(0.5, 0.55, 0.5)
	sky_mat.ground_bottom_color = Color(0.25, 0.3, 0.25)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.76, 0.82)
	env.fog_density = 0.006
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)

	# Ground
	var ground_size := ARENA_HALF * 2.0 + 60.0
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	add_child(ground)
	var gcol := CollisionShape3D.new()
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(ground_size, 1, ground_size)
	gcol.shape = gbox
	gcol.position.y = -0.5
	ground.add_child(gcol)
	var gmesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(ground_size, ground_size)
	gmesh.mesh = plane
	gmesh.material_override = _ground_material(ground_size)
	ground.add_child(gmesh)

	# Boundary walls. The visible part is a one-sided quad facing inward, so when the
	# camera swings outside the arena the wall turns see-through instead of blocking the view.
	var wall_mat := _wall_material()
	for side in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var face := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(ARENA_HALF * 2.0, WALL_HEIGHT)
		face.mesh = quad
		face.material_override = wall_mat
		face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(face)
		face.position = side * ARENA_HALF + Vector3(0, WALL_HEIGHT * 0.5, 0)
		face.basis = Basis.looking_at(side, Vector3.UP)  # quad front (+Z) faces the arena centre
	for side in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var wall := StaticBody3D.new()
		wall.collision_layer = 1
		var wc := CollisionShape3D.new()
		var wb := BoxShape3D.new()
		var s: Vector3 = side
		wb.size = Vector3(2, 8, ARENA_HALF * 2 + 4) if s.x != 0.0 else Vector3(ARENA_HALF * 2 + 4, 8, 2)
		wc.shape = wb
		wall.add_child(wc)
		wall.position = s * (ARENA_HALF + 1.0) + Vector3(0, 4, 0)
		add_child(wall)

	# Rocks / ruins (block movement, charges bonk into them)
	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.48, 0.47, 0.45)
	rock_mat.roughness = 1.0
	for i in 22:
		var p := _random_point(8.0, ARENA_HALF - 3.0)
		var sz := Vector3(randf_range(1.0, 3.5), randf_range(0.8, 3.0), randf_range(1.0, 3.5))
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.position = p + Vector3(0, sz.y * 0.5, 0)
		body.rotation.y = randf() * TAU
		var bc := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		bc.shape = bs
		body.add_child(bc)
		var bm := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = sz
		bm.mesh = box
		bm.material_override = rock_mat
		body.add_child(bm)
		add_child(body)

	# Billboard trees: a ring around the arena + a few inside
	var tree_tex := Factory.creature_texture("tree", Color(0.2, 0.5, 0.25), Color.WHITE)
	for i in 90:
		var ang := randf() * TAU
		var r := randf_range(ARENA_HALF + 1.0, ARENA_HALF + 18.0)
		var pos := Vector3(cos(ang) * r, 0, sin(ang) * r)
		pos.x = clampf(pos.x, -ground_size * 0.5, ground_size * 0.5)
		pos.z = clampf(pos.z, -ground_size * 0.5, ground_size * 0.5)
		_add_tree(tree_tex, pos, false)
	for i in 14:
		_add_tree(tree_tex, _random_point(10.0, ARENA_HALF - 4.0), true)

	_add_grass()


# ---------------------------------------------------------------- tall grass (stealth)

const GRASS_PATCHES := 18
const GRASS_HEIGHT := 1.15

## Tall grass patches: standing in one hides you from monsters that haven't spotted you yet.
## Each patch is one MultiMesh of crossed quads (cheap to draw); the hiding test is a plain
## circle check (Enemy.grass_patches).
func _add_grass() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _grass_texture()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.roughness = 1.0
	# Fade tufts out right in front of the camera so they never wall off the view.
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
	mat.distance_fade_min_distance = 1.2
	mat.distance_fade_max_distance = 3.0
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, GRASS_HEIGHT)
	quad.center_offset = Vector3(0, GRASS_HEIGHT * 0.5, 0)
	quad.material = mat
	var dark := Factory.flat_material(Color(0.13, 0.28, 0.1, 0.55))
	var patches: Array = []
	for i in GRASS_PATCHES:
		var c := _random_point(6.0, ARENA_HALF - 4.0)
		var r := randf_range(2.5, 4.5)
		patches.append({"pos": c, "r": r})
		# darker ground under the patch, so its edge reads clearly
		var under := MeshInstance3D.new()
		under.mesh = Factory.disc_mesh(r + 0.3)
		under.material_override = dark
		under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		under.position = c + Vector3(0, 0.03, 0)
		add_child(under)
		var count := int(r * r * 4.0)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = quad
		mm.instance_count = count * 2
		for k in count:
			var a := randf() * TAU
			var d := sqrt(randf()) * r
			var p := Vector3(cos(a) * d, 0, sin(a) * d)
			var s := randf_range(0.75, 1.15)
			var b := Basis(Vector3.UP, randf() * PI).scaled(Vector3(s, s, s))
			mm.set_instance_transform(k * 2, Transform3D(b, p))
			mm.set_instance_transform(k * 2 + 1, Transform3D(b.rotated(Vector3.UP, PI * 0.5), p))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.position = c
		add_child(mmi)
	Enemy.grass_patches = patches


func _grass_texture() -> ImageTexture:
	var w := 32
	var h := 40
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for blade in 9:
		var x0 := randf_range(2.0, w - 3.0)
		var lean := randf_range(-6.0, 6.0)
		var top := randi_range(0, 12)
		var col := Color(0.25, 0.5, 0.18).lerp(Color(0.5, 0.7, 0.25), randf())
		for y in range(top, h):
			var t := float(h - 1 - y) / float(h - 1 - top)  # 0 at the root, 1 at the tip
			var x := x0 + lean * t * t
			var half := lerpf(1.6, 0.4, t)
			for xi in range(int(x - half), int(x + half) + 1):
				if xi >= 0 and xi < w:
					img.set_pixel(xi, y, col.darkened(0.35 * (1.0 - t)))
	return ImageTexture.create_from_image(img)


func _add_tree(tex: Texture2D, pos: Vector3, solid: bool) -> void:
	var h := randf_range(3.5, 6.0)
	var root: Node3D
	if solid:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		var c := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.3
		cyl.height = 3.0
		c.shape = cyl
		c.position.y = 1.5
		body.add_child(c)
		root = body
	else:
		root = Node3D.new()
	root.position = pos
	root.add_child(Factory.make_billboard(tex, h * 0.85, h))
	root.add_child(Factory.make_shadow(h * 0.35))
	add_child(root)


func _random_point(min_r: float, max_half: float) -> Vector3:
	for i in 20:
		var p := Vector3(randf_range(-max_half, max_half), 0, randf_range(-max_half, max_half))
		if p.length() >= min_r:
			return p
	return Vector3(max_half, 0, 0)


func _wall_material() -> StandardMaterial3D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.frequency = 0.04
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(0.36, 0.34, 0.32), Color(0.58, 0.56, 0.52)])
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	tex.color_ramp = ramp
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_BACK
	m.uv1_scale = Vector3(ARENA_HALF * 2.0 / 6.0, WALL_HEIGHT / 6.0, 1)
	return m


func _ground_material(size: float) -> StandardMaterial3D:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(0.22, 0.38, 0.18), Color(0.36, 0.52, 0.24)])
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	tex.color_ramp = ramp
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = 1.0
	m.uv1_scale = Vector3(size / 12.0, size / 12.0, 1)
	return m
