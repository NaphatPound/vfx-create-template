class_name VFXPresetCommon
extends RefCounted

# Shared helpers + resource caches for VFX preset builders. Caching is
# critical for first-cast smoothness: GPU drivers compile shaders on first
# bind, and on web (gl_compatibility / WebGL) this stalls the main thread for
# 50–200 ms per material. By keeping one ParticleProcessMaterial + one quad
# StandardMaterial3D per preset, the shader compile happens once (during
# warmup) and every subsequent cast hits the cache.

# id -> ParticleProcessMaterial
static var _ppm_cache: Dictionary = {}
# id -> StandardMaterial3D (the billboard quad material)
static var _quad_mat_cache: Dictionary = {}
# color hex -> StandardMaterial3D (shard mesh material; shared across colors)
static var _shard_mat_cache: Dictionary = {}
# Single shared shard mesh (octahedron — same geometry for every preset that
# wants flying ice/crystal/fireball chunks).
static var _cached_shard_mesh: ArrayMesh = null
# Single shared soft-dot texture (used by every billboard quad material).
static var _cached_dot: ImageTexture = null

static func clear_caches() -> void:
	# Test-only: drop all cached resources so the next call rebuilds. Used by
	# headless tests that run without warmup.
	_ppm_cache.clear()
	_quad_mat_cache.clear()
	_shard_mat_cache.clear()
	_cached_shard_mesh = null
	_cached_dot = null

static func make_root(name: String, lifetime: float, amount: int) -> Node3D:
	var root := Node3D.new()
	root.name = name
	var p := GPUParticles3D.new()
	p.name = "Particles"
	p.lifetime = lifetime
	p.amount = amount
	p.one_shot = true
	p.explosiveness = 0.4
	p.randomness = 0.4
	p.emitting = false
	root.add_child(p)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.5, 0.5)
	p.draw_pass_1 = quad
	return root

static func get_or_make_process_material(preset_id: String, uniforms: Dictionary) -> ParticleProcessMaterial:
	if _ppm_cache.has(preset_id):
		# Live-update: keep the cached material in sync with current uniforms.
		var existing: ParticleProcessMaterial = _ppm_cache[preset_id]
		_apply_uniforms_to_ppm(existing, uniforms)
		return existing
	var pm := ParticleProcessMaterial.new()
	_apply_uniforms_to_ppm(pm, uniforms)
	# Animate scale via a curve. (The curve resource itself is per-preset
	# because end_scale differs.)
	var start_s: float = float(uniforms.get("start_scale", 0.5))
	var end_s: float = float(uniforms.get("end_scale", 0.05))
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(1.0, max(0.001, end_s / max(0.001, start_s))))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	# Color ramp: fade alpha to 0 at end of life.
	var col: Color = uniforms.get("emission_color", Color(1, 1, 1, 1))
	var grad := Gradient.new()
	grad.set_color(0, Color(col.r, col.g, col.b, col.a))
	grad.set_color(1, Color(col.r, col.g, col.b, 0.0))
	var gtex := GradientTexture1D.new()
	gtex.gradient = grad
	pm.color_ramp = gtex
	_ppm_cache[preset_id] = pm
	return pm

static func _apply_uniforms_to_ppm(pm: ParticleProcessMaterial, uniforms: Dictionary) -> void:
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = rad_to_deg(float(uniforms.get("spread_radians", 0.5)))
	pm.flatness = 0.0
	pm.initial_velocity_min = 1.5
	pm.initial_velocity_max = 3.0
	pm.gravity = uniforms.get("gravity", Vector3(0.0, 1.5, 0.0))
	var start_s: float = float(uniforms.get("start_scale", 0.5))
	pm.scale_min = start_s
	pm.scale_max = start_s
	var col: Color = uniforms.get("emission_color", Color(1, 1, 1, 1))
	pm.color = col
	var noise: float = float(uniforms.get("noise_strength", 0.5))
	pm.tangential_accel_min = -noise * 4.0
	pm.tangential_accel_max = noise * 4.0
	pm.damping_min = 0.0
	pm.damping_max = 0.5

# Backwards-compatibility wrapper for any code paths that don't have a
# preset_id handy. Returns a fresh non-cached material.
static func make_process_material(uniforms: Dictionary) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	_apply_uniforms_to_ppm(pm, uniforms)
	return pm

static func get_or_make_quad_material(preset_id: String, uniforms: Dictionary) -> StandardMaterial3D:
	if _quad_mat_cache.has(preset_id):
		var m: StandardMaterial3D = _quad_mat_cache[preset_id]
		m.albedo_color = uniforms.get("emission_color", Color(1, 1, 1, 1))
		return m
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.particles_anim_h_frames = 1
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	m.vertex_color_use_as_albedo = true
	m.disable_receive_shadows = true
	m.albedo_color = uniforms.get("emission_color", Color(1, 1, 1, 1))
	m.albedo_texture = get_soft_dot_texture()
	_quad_mat_cache[preset_id] = m
	return m

# Same as before but kept for direct callers (warmup, shards) that don't have
# a preset id. Always returns the cached singleton.
static func make_quad_material(uniforms: Dictionary) -> StandardMaterial3D:
	# Map to a key derived from the color so we still cache.
	var col: Color = uniforms.get("emission_color", Color(1, 1, 1, 1))
	var key := "__color_%s" % col.to_html(true)
	if _quad_mat_cache.has(key):
		return _quad_mat_cache[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.disable_receive_shadows = true
	m.albedo_color = col
	m.albedo_texture = get_soft_dot_texture()
	_quad_mat_cache[key] = m
	return m

static func get_soft_dot_texture() -> ImageTexture:
	if _cached_dot != null:
		return _cached_dot
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var dx: float = (float(x) + 0.5) / float(size) - 0.5
			var dy: float = (float(y) + 0.5) / float(size) - 0.5
			var r: float = sqrt(dx * dx + dy * dy) * 2.0
			var a: float = clamp(1.0 - r, 0.0, 1.0)
			a = a * a
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_cached_dot = ImageTexture.create_from_image(img)
	return _cached_dot

# Legacy alias kept for any external callers.
static func _make_soft_dot_texture() -> ImageTexture:
	return get_soft_dot_texture()

static func get_shard_mesh() -> ArrayMesh:
	if _cached_shard_mesh != null:
		return _cached_shard_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0,  0.6, 0)
	var bot := Vector3(0, -0.6, 0)
	var px  := Vector3( 0.4, 0,  0)
	var nx  := Vector3(-0.4, 0,  0)
	var pz  := Vector3( 0,   0,  0.4)
	var nz  := Vector3( 0,   0, -0.4)
	var faces := [
		[top, px, pz], [top, pz, nx], [top, nx, nz], [top, nz, px],
		[bot, pz, px], [bot, nx, pz], [bot, nz, nx], [bot, px, nz],
	]
	for f in faces:
		var v0: Vector3 = f[0]
		var v1: Vector3 = f[1]
		var v2: Vector3 = f[2]
		var n: Vector3 = (v1 - v0).cross(v2 - v0).normalized()
		st.set_normal(n)
		st.add_vertex(v0)
		st.set_normal(n)
		st.add_vertex(v1)
		st.set_normal(n)
		st.add_vertex(v2)
	_cached_shard_mesh = st.commit()
	return _cached_shard_mesh

# Legacy alias.
static func make_shard_mesh() -> ArrayMesh:
	return get_shard_mesh()

static func get_shard_material(color: Color) -> StandardMaterial3D:
	var key := color.to_html(true)
	if _shard_mat_cache.has(key):
		return _shard_mat_cache[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.albedo_color = Color(color.r, color.g, color.b, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.metallic = 0.3
	m.roughness = 0.15
	m.emission_enabled = true
	m.emission = Color(color.r, color.g, color.b, 1.0)
	m.emission_energy_multiplier = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shard_mat_cache[key] = m
	return m

# Legacy alias.
static func make_shard_material(color: Color) -> StandardMaterial3D:
	return get_shard_material(color)

static func add_damage_volume(root: Node3D, radius: float, damage: int, lifetime_sec: float) -> void:
	var area := Area3D.new()
	area.name = "DamageVolume"
	area.collision_layer = 1 << 5
	area.collision_mask = 1 << 4
	area.monitoring = true
	var shape := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = radius
	shape.shape = s
	area.add_child(shape)
	root.add_child(area)
	area.body_entered.connect(func(b: Node) -> void:
		if b.has_method("take_damage"):
			var b3 := b as Node3D
			var dir: Vector3 = Vector3.ZERO
			if b3 != null:
				dir = (b3.global_position - root.global_position).normalized()
			b.call("take_damage", damage, dir)
	)
	area.area_entered.connect(func(a: Area3D) -> void:
		var parent_owner := a.get_parent()
		if parent_owner == null or not parent_owner.has_method("take_damage"):
			return
		var p3 := parent_owner as Node3D
		var dir: Vector3 = Vector3.ZERO
		if p3 != null:
			dir = (p3.global_position - root.global_position).normalized()
		parent_owner.call("take_damage", damage, dir)
	)
	var t := root.create_tween()
	t.tween_interval(lifetime_sec)
	t.tween_callback(func() -> void:
		if is_instance_valid(area):
			area.monitoring = false
	)

static func emission_shape_to_pm(pm: ParticleProcessMaterial, shape: int) -> void:
	match shape:
		0:
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			pm.emission_sphere_radius = 0.4
			pm.direction = Vector3(0, 1, 0)
		1:
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
			pm.direction = Vector3(0, 1, 0)
			pm.spread = rad_to_deg(0.45)
		2:
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
			pm.emission_sphere_radius = 0.3
			pm.direction = Vector3(0, 0, 0)
			pm.spread = 180.0
			pm.initial_velocity_min = 4.0
			pm.initial_velocity_max = 6.0
		_:
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
