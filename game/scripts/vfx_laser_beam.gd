class_name VFXLaserBeam
extends Node3D

# Caster node for the "laser beam" preset. On _ready (after spawn placed us
# at the cast transform), constructs a cylinder mesh extending forward along
# +Z, attaches a damage capsule along the same axis, and tweens the material
# emission from `bright_color` (default white) to `emission_color` (default
# purple) over `fade_duration`, holds, then fades alpha+energy to 0.
#
# Same "3D mesh + animation + damage" composition as VFXIceCaster — copy this
# shape for any "fire-and-forget straight-line attack" preset (rail-gun,
# arrow trail, etc.).

var uniforms: Dictionary = {}

# Magic circles spinning at the cast origin (perpendicular to the beam).
# Each runs at its own angular velocity for the layered "swirling sigil" look.
var _circles: Array[MeshInstance3D] = []
var _circle_speeds: Array[float] = []   # rad/sec per circle
var _circle_mats: Array[StandardMaterial3D] = []

func _ready() -> void:
	var beam_length: float    = float(uniforms.get("beam_length", 10.0))
	var beam_radius: float    = float(uniforms.get("beam_radius", 0.18))
	var lifetime: float       = float(uniforms.get("lifetime", 1.0))
	var fade_duration: float  = clamp(float(uniforms.get("fade_duration", 0.4)), 0.05, lifetime - 0.05)
	var bright: Color         = uniforms.get("bright_color", Color(1, 1, 1, 1))
	var purple: Color         = uniforms.get("emission_color", Color(0.7, 0.3, 1.0, 1.0))
	var damage: int           = int(uniforms.get("damage", 40))
	# 1) Build mesh: a cylinder with default Y-up height, then rotate +90° on
	#    X so its length axis points along +Z (forward). Center at length/2.
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "BeamMesh"
	var cyl := CylinderMesh.new()
	cyl.top_radius = beam_radius
	cyl.bottom_radius = beam_radius
	cyl.height = beam_length
	cyl.radial_segments = 16
	cyl.rings = 1
	mesh_inst.mesh = cyl
	mesh_inst.rotation = Vector3(deg_to_rad(90.0), 0.0, 0.0)
	mesh_inst.position = Vector3(0.0, 0.0, beam_length * 0.5)
	# 2) Material: unshaded, additive, with emission. We'll tween its
	#    albedo_color (so the surface itself shifts hue) and emission +
	#    emission_energy together.
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(bright.r, bright.g, bright.b, 1.0)
	mat.emission_enabled = true
	mat.emission = bright
	mat.emission_energy_multiplier = 5.0
	mesh_inst.material_override = mat
	add_child(mesh_inst)
	# 3) Optional core inside the beam — a thinner mesh that stays bright
	#    longer to give the visual that "molten core" feel.
	var core := MeshInstance3D.new()
	core.name = "BeamCore"
	var core_cyl := CylinderMesh.new()
	core_cyl.top_radius = beam_radius * 0.45
	core_cyl.bottom_radius = beam_radius * 0.45
	core_cyl.height = beam_length
	core_cyl.radial_segments = 12
	core.mesh = core_cyl
	core.rotation = Vector3(deg_to_rad(90.0), 0.0, 0.0)
	core.position = Vector3(0.0, 0.0, beam_length * 0.5)
	var core_mat := StandardMaterial3D.new()
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	core_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	core_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	core_mat.albedo_color = Color(1, 1, 1, 1)
	core_mat.emission_enabled = true
	core_mat.emission = Color(1, 1, 1, 1)
	core_mat.emission_energy_multiplier = 8.0
	core.material_override = core_mat
	add_child(core)
	# 3b) Magic circles at the cast origin (perpendicular to the beam).
	# Three layers (small/medium/large) that fade in fast, spin at their own
	# rates, and fade out with the beam. The circle plane is the local XY
	# plane (QuadMesh default normal +Z aligns with the beam direction —
	# the beam shoots straight out of the centre of the circles, exactly
	# the "spell-cast portal" trope).
	var circle_frames: Array[Texture2D] = []
	for ci in range(1, 9):
		var cp := "res://assets/textures/magic_circle_%02d.png" % ci
		if ResourceLoader.exists(cp):
			var ctex: Texture2D = load(cp)
			if ctex != null:
				circle_frames.append(ctex)
	if not circle_frames.is_empty():
		# [radius, base_alpha, spin_rad_per_sec, frame_index]
		var circle_specs := [
			[0.45, 0.95, 0.9,  0],   # innermost — brightest, medium spin
			[0.85, 0.75, -1.4, 1],   # middle    — opposite spin
			[1.35, 0.55, 0.55, 2],   # outermost — slowest spin same dir as inner
		]
		var spawn_alpha: Array[float] = []
		for spec in circle_specs:
			var radius: float = float(spec[0])
			var alpha: float = float(spec[1])
			var spin: float = float(spec[2])
			var frame_idx: int = int(spec[3])
			var circle := MeshInstance3D.new()
			circle.name = "MagicCircle_%d" % _circles.size()
			var cquad := QuadMesh.new()
			cquad.size = Vector2(radius * 2.0, radius * 2.0)
			circle.mesh = cquad
			# Position at the cast origin (which is the caster's local 0,0,0).
			# Tiny forward offset per layer so the rings don't z-fight.
			circle.position = Vector3(0, 0, -0.02 - 0.01 * float(_circles.size()))
			var cmat := StandardMaterial3D.new()
			cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			cmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
			cmat.albedo_color = Color(bright.r, bright.g, bright.b, 0.0)   # invisible at spawn
			cmat.emission_enabled = true
			cmat.emission = bright
			cmat.emission_energy_multiplier = 3.0
			cmat.albedo_texture = circle_frames[frame_idx % circle_frames.size()]
			circle.material_override = cmat
			add_child(circle)
			_circles.append(circle)
			_circle_speeds.append(spin)
			_circle_mats.append(cmat)
			spawn_alpha.append(alpha)
		# Fade-in the rings quickly (faster than the beam's main tween) so
		# they appear AROUND the cast moment, not gradually.
		for i in _circles.size():
			var ct := _circles[i].create_tween()
			ct.tween_property(_circle_mats[i], "albedo_color:a", spawn_alpha[i], 0.08)
	# 4) Damage volume — capsule along the beam length, slightly wider than
	#    the outer mesh so the hit feel is generous.
	var area := Area3D.new()
	area.name = "DamageVolume"
	area.collision_layer = 1 << 5
	area.collision_mask = 1 << 4
	area.monitoring = true
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = max(0.2, beam_radius * 2.0)
	cap.height = beam_length
	shape.shape = cap
	shape.rotation = Vector3(deg_to_rad(90.0), 0.0, 0.0)
	shape.position = Vector3(0.0, 0.0, beam_length * 0.5)
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(func(b: Node) -> void:
		if b.has_method("take_damage"):
			var b3 := b as Node3D
			var dir: Vector3 = global_transform.basis.z
			if b3 != null:
				dir = (b3.global_position - global_position).normalized()
			b.call("take_damage", damage, dir)
	)
	area.area_entered.connect(func(a: Area3D) -> void:
		var parent_owner := a.get_parent()
		if parent_owner == null or not parent_owner.has_method("take_damage"):
			return
		var p3 := parent_owner as Node3D
		var dir: Vector3 = global_transform.basis.z
		if p3 != null:
			dir = (p3.global_position - global_position).normalized()
		parent_owner.call("take_damage", damage, dir)
	)
	# 5) Color animation:
	#    Phase 1: bright → purple over fade_duration (3 properties parallel)
	#    Phase 2: hold purple for (lifetime - fade_duration - 0.3) seconds
	#    Phase 3: fade alpha + emission_energy → 0 over 0.3 s
	#    Phase 4: queue_free
	var t := create_tween()
	t.tween_property(mat, "albedo_color", Color(purple.r, purple.g, purple.b, 1.0), fade_duration)
	t.parallel().tween_property(mat, "emission", purple, fade_duration)
	t.parallel().tween_property(mat, "emission_energy_multiplier", 2.0, fade_duration)
	# core fades from white to purple-tinted-white more slowly so it stays
	# brighter and contributes to the "core glow" feel.
	t.parallel().tween_property(core_mat, "emission", Color(
		(purple.r + 1.0) * 0.5, (purple.g + 1.0) * 0.5, (purple.b + 1.0) * 0.5, 1.0), fade_duration * 1.2)
	t.parallel().tween_property(core_mat, "emission_energy_multiplier", 4.0, fade_duration * 1.2)
	# Circles also tween white -> purple in parallel.
	for cmat in _circle_mats:
		t.parallel().tween_property(cmat, "emission", purple, fade_duration)
		t.parallel().tween_property(cmat, "emission_energy_multiplier", 1.5, fade_duration)
	# Hold.
	var hold: float = max(0.05, lifetime - fade_duration - 0.3)
	t.tween_interval(hold)
	# Fade out — disable damage after the hold so the beam doesn't keep
	# tagging zombies during its fade-tail.
	t.tween_callback(func() -> void:
		if is_instance_valid(area):
			area.monitoring = false
	)
	# Alpha fade in parallel with emission energy fade.
	t.tween_property(mat, "albedo_color:a", 0.0, 0.3)
	t.parallel().tween_property(mat, "emission_energy_multiplier", 0.0, 0.3)
	t.parallel().tween_property(core_mat, "albedo_color:a", 0.0, 0.3)
	# Circles fade alpha + energy in parallel.
	for cmat in _circle_mats:
		t.parallel().tween_property(cmat, "albedo_color:a", 0.0, 0.3)
		t.parallel().tween_property(cmat, "emission_energy_multiplier", 0.0, 0.3)
	t.parallel().tween_property(core_mat, "emission_energy_multiplier", 0.0, 0.3)
	t.tween_callback(queue_free)

func _process(delta: float) -> void:
	# Spin each magic circle around its forward axis (perpendicular to the
	# beam) at its own rate. Different speeds = layered swirl feel.
	for i in _circles.size():
		if is_instance_valid(_circles[i]):
			_circles[i].rotate_z(_circle_speeds[i] * delta)
