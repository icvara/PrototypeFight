extends RefCounted
## Procedural placeholder art: pixel sprites drawn into textures at runtime,
## Y-axis billboard quads, ground decals and telegraph meshes.

static var _tex_cache: Dictionary = {}
static var _mesh_cache: Dictionary = {}
static var _shadow_mat: StandardMaterial3D


# ---------------------------------------------------------------- billboards

static func make_billboard(tex: Texture2D, w: float, h: float, centered: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(w, h)
	if not centered:
		q.center_offset = Vector3(0, h * 0.5, 0)
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.billboard_keep_scale = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Camera-facing flat bar (used for enemy HP bars).
static func make_bar(color: Color, w: float, h: float, priority: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(w, h)
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = color
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = true
	m.render_priority = priority
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func make_shadow(radius: float) -> MeshInstance3D:
	if _shadow_mat == null:
		var g := Gradient.new()
		g.colors = PackedColorArray([Color(0, 0, 0, 0.55), Color(0, 0, 0, 0.0)])
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		_shadow_mat = StandardMaterial3D.new()
		_shadow_mat.albedo_texture = gt
		_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mi := MeshInstance3D.new()
	var p := PlaneMesh.new()
	p.size = Vector2(radius * 2.0, radius * 2.0)
	mi.mesh = p
	mi.material_override = _shadow_mat
	mi.position.y = 0.02
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# ---------------------------------------------------------------- flat decals

static func flat_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = color
	m.render_priority = 1
	return m


## Flat wedge on the XZ plane pointing toward -Z (Godot forward).
static func arc_mesh(radius: float, arc_deg: float) -> Mesh:
	var key := "arc_%.2f_%.1f" % [radius, arc_deg]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 20
	var half := deg_to_rad(arc_deg) * 0.5
	for i in seg:
		var a0 := -half + (2.0 * half) * float(i) / seg
		var a1 := -half + (2.0 * half) * float(i + 1) / seg
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(sin(a0), 0, -cos(a0)) * radius)
		st.add_vertex(Vector3(sin(a1), 0, -cos(a1)) * radius)
	var mesh := st.commit()
	_mesh_cache[key] = mesh
	return mesh


static func disc_mesh(radius: float) -> Mesh:
	var key := "disc_%.2f" % radius
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = 0.01
	c.radial_segments = 40
	c.rings = 1
	_mesh_cache[key] = c
	return c


# ---------------------------------------------------------------- textures

static func creature_texture(shape: String, body: Color, eye: Color = Color.WHITE, size: int = 64) -> ImageTexture:
	var key := "%s_%s_%s_%d" % [shape, body.to_html(), eye.to_html(), size]
	if _tex_cache.has(key):
		return _tex_cache[key]

	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var mask := PackedByteArray()
	mask.resize(size * size)
	for y in size:
		for x in size:
			var u := (x + 0.5) / size
			var v := (y + 0.5) / size
			mask[y * size + x] = 1 if _inside(shape, u, v) else 0

	var outline := body.darkened(0.7)
	for y in size:
		for x in size:
			if mask[y * size + x] == 0:
				continue
			var edge := false
			for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = x + o.x
				var ny: int = y + o.y
				if nx < 0 or ny < 0 or nx >= size or ny >= size or mask[ny * size + nx] == 0:
					edge = true
					break
			var u := (x + 0.5) / size
			var v := (y + 0.5) / size
			var c: Color
			if edge:
				c = outline
			else:
				# simple top-lit shading
				if v < 0.6:
					c = body.lightened(clampf(0.3 - v * 0.45, 0.0, 0.3))
				else:
					c = body.darkened((v - 0.6) * 0.7)
				var d := _detail(shape, u, v, eye, body)
				if d.a > 0.0:
					c = d
			c.a = 1.0
			img.set_pixel(x, y, c)

	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


static func _ell(u: float, v: float, cx: float, cy: float, rx: float, ry: float) -> bool:
	var a := (u - cx) / rx
	var b := (v - cy) / ry
	return a * a + b * b <= 1.0


static func _inside(shape: String, u: float, v: float) -> bool:
	match shape:
		"blob":
			return _ell(u, v, 0.5, 0.64, 0.42, 0.33) or _ell(u, v, 0.3, 0.34, 0.08, 0.13) or _ell(u, v, 0.7, 0.34, 0.08, 0.13)
		"moth":
			return _ell(u, v, 0.5, 0.5, 0.1, 0.3) or _ell(u, v, 0.27, 0.36, 0.22, 0.2) \
				or _ell(u, v, 0.73, 0.36, 0.22, 0.2) or _ell(u, v, 0.32, 0.66, 0.15, 0.13) or _ell(u, v, 0.68, 0.66, 0.15, 0.13)
		"boar":
			var legs := v > 0.75 and v < 0.96 and (absf(u - 0.28) < 0.06 or absf(u - 0.72) < 0.06)
			var bristles := v > 0.24 and v < 0.36 and absf(u - 0.5) < 0.26 and int(u * 40.0) % 2 == 0
			return _ell(u, v, 0.5, 0.57, 0.46, 0.27) or legs or bristles
		"horn":
			if _ell(u, v, 0.5, 0.62, 0.4, 0.36):
				return true
			if v >= 0.04 and v <= 0.34:
				var t := (v - 0.04) / 0.30
				var hw := 0.01 + 0.07 * t
				return absf(u - (0.2 + 0.12 * t)) < hw or absf(u - (0.8 - 0.12 * t)) < hw
			return false
		"knight":
			var helmet := _ell(u, v, 0.5, 0.22, 0.17, 0.16)
			var torso := absf(u - 0.5) < 0.2 and v > 0.34 and v < 0.8
			var legs := v >= 0.8 and v < 0.97 and (absf(u - 0.41) < 0.07 or absf(u - 0.59) < 0.07)
			var sword := absf(u - 0.82) < 0.025 and v > 0.08 and v < 0.62
			var guard := absf(u - 0.82) < 0.08 and absf(v - 0.6) < 0.025
			return helmet or torso or legs or sword or guard
		"cat":
			var head := _ell(u, v, 0.47, 0.32, 0.2, 0.17)
			var ears := false
			if v >= 0.07 and v <= 0.25:
				var t := (v - 0.07) / 0.18
				var hw := 0.075 * t
				ears = absf(u - lerpf(0.3, 0.34, t)) < hw or absf(u - lerpf(0.64, 0.6, t)) < hw
			var body := _ell(u, v, 0.47, 0.66, 0.18, 0.22)
			var feet := _ell(u, v, 0.38, 0.9, 0.075, 0.05) or _ell(u, v, 0.56, 0.9, 0.075, 0.05)
			# curled tail on the left
			var td := Vector2(u - 0.2, v - 0.64).length()
			var tail := (td > 0.1 and td < 0.155 and u < 0.23 and v > 0.5) or _ell(u, v, 0.24, 0.5, 0.035, 0.035)
			var arm := _ell(u, v, 0.66, 0.64, 0.1, 0.04)
			# whiskers: 1px lines, drawn in outline colour
			var whiskers := (absf(v - 0.39) < 0.008 or absf(v - 0.43) < 0.008) and ((u > 0.2 and u < 0.33) or (u > 0.61 and u < 0.74))
			var sword := absf(u - 0.82) < 0.025 and v > 0.12 and v < 0.66
			var guard := absf(u - 0.82) < 0.08 and absf(v - 0.64) < 0.025
			var paw := _ell(u, v, 0.76, 0.68, 0.05, 0.045)
			return head or ears or body or feet or tail or arm or whiskers or sword or guard or paw
		"tree":
			return _ell(u, v, 0.5, 0.36, 0.42, 0.33) or (absf(u - 0.5) < 0.07 and v > 0.6 and v < 0.99)
		"orb":
			return _ell(u, v, 0.5, 0.5, 0.4, 0.4)
	return false


## Returns a colour for special pixels (eyes, visor, ...) or transparent for "use body colour".
static func _detail(shape: String, u: float, v: float, eye: Color, body: Color = Color.WHITE) -> Color:
	var none := Color(0, 0, 0, 0)
	var eyes: Array = []
	var r := 0.06
	match shape:
		"cat":
			# sword
			if (absf(u - 0.82) < 0.025 and v > 0.12 and v < 0.66) or (absf(u - 0.82) < 0.08 and absf(v - 0.64) < 0.025):
				return Color(0.85, 0.87, 0.92)
			# eyes with vertical slit pupils
			for ex in [0.4, 0.54]:
				if _ell(u, v, ex, 0.31, 0.045, 0.045):
					return Color(0.05, 0.05, 0.05) if absf(u - ex) < 0.012 else eye
			# pink inner ears
			if v >= 0.11 and v <= 0.23:
				var t := (v - 0.07) / 0.18
				var hw := 0.035 * t
				if absf(u - lerpf(0.3, 0.34, t)) < hw or absf(u - lerpf(0.64, 0.6, t)) < hw:
					return Color(0.95, 0.6, 0.7)
			# whiskers (also drawn where they cross the face)
			if (absf(v - 0.39) < 0.008 or absf(v - 0.43) < 0.008) and ((u > 0.2 and u < 0.36) or (u > 0.58 and u < 0.74)):
				return body.darkened(0.7)
			# nose + white muzzle
			if _ell(u, v, 0.47, 0.375, 0.022, 0.016):
				return Color(0.95, 0.5, 0.6)
			if _ell(u, v, 0.47, 0.41, 0.085, 0.05):
				return Color(0.96, 0.95, 0.92)
			# forehead and tail stripes
			if v > 0.17 and v < 0.25 and (absf(u - 0.43) < 0.012 or absf(u - 0.47) < 0.012 or absf(u - 0.51) < 0.012):
				return body.darkened(0.45)
			var td := Vector2(u - 0.2, v - 0.64).length()
			if td > 0.1 and td < 0.155 and u < 0.23 and int(atan2(v - 0.64, u - 0.2) * 6.0) % 2 == 0:
				return body.darkened(0.4)
			# white belly and paws
			if _ell(u, v, 0.47, 0.7, 0.1, 0.15) or _ell(u, v, 0.38, 0.91, 0.06, 0.035) or _ell(u, v, 0.56, 0.91, 0.06, 0.035) \
					or _ell(u, v, 0.76, 0.68, 0.04, 0.035):
				return Color(0.96, 0.95, 0.92)
			# body stripes
			if v > 0.5 and v < 0.8 and absf(u - 0.47) > 0.1 and int(v * 30.0) % 3 == 0:
				return body.darkened(0.4)
			return none
		"blob":
			eyes = [Vector2(0.38, 0.6), Vector2(0.62, 0.6)]
		"moth":
			eyes = [Vector2(0.45, 0.33), Vector2(0.55, 0.33)]
			r = 0.035
		"boar":
			if (absf(u - 0.37) < 0.02 or absf(u - 0.63) < 0.02) and v > 0.64 and v < 0.76:
				return Color(0.95, 0.92, 0.8)
			eyes = [Vector2(0.38, 0.5), Vector2(0.62, 0.5)]
			r = 0.045
		"horn":
			eyes = [Vector2(0.38, 0.56), Vector2(0.62, 0.56)]
		"knight":
			if absf(v - 0.22) < 0.025 and absf(u - 0.5) < 0.12:
				return Color(0.05, 0.05, 0.1)
			if (absf(u - 0.82) < 0.025 and v > 0.08 and v < 0.62) or (absf(u - 0.82) < 0.08 and absf(v - 0.6) < 0.025):
				return Color(0.85, 0.87, 0.92)
			if absf(v - 0.58) < 0.025 and absf(u - 0.5) < 0.2:
				return Color(0.4, 0.25, 0.1)
			return none
		"tree":
			if absf(u - 0.5) < 0.07 and v > 0.62:
				return Color(0.4, 0.27, 0.15)
			return none
		"orb":
			if _ell(u, v, 0.4, 0.4, 0.12, 0.12):
				return Color(1.0, 1.0, 1.0)
			return none
	for e in eyes:
		var ep: Vector2 = e
		if _ell(u, v, ep.x, ep.y + r * 0.35, r * 0.5, r * 0.5):
			return Color(0.05, 0.05, 0.05)
		if _ell(u, v, ep.x, ep.y, r, r):
			return eye
	return none
