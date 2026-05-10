class_name VFXPresetIce
extends RefCounted

# Ice preset: spawns a small frosty burst at the cast point AND fires N solid
# 3D ice shards forward as projectiles. Each shard is a procedural octahedron
# mesh + tween animation (scale-up on summon, spin in flight, scale-down on
# detonate) + GPUParticles3D trail. This is the canonical example of the
# "3D model + animation + VFX" combination — copy this preset's shape to
# build fireball, magic missile, etc.

static func defaults() -> Dictionary:
	return {
		# --- Burst (existing area-of-effect at cast point) ---
		"emission_color":         Color(0.65, 0.85, 1.0, 1.0),
		"lifetime":               1.4,
		"start_scale":            0.5,
		"end_scale":              0.0,
		"gravity":                Vector3(0.0, -1.0, 0.0),
		"spread_radians":         1.2,
		"noise_strength":         0.2,
		"amount":                 120,
		"damage":                 20,
		# --- Shard projectiles (NEW) ---
		"shard_enabled":          true,
		"shard_count":            5,
		"shard_speed":            12.0,
		"shard_spread_radians":   0.3,
		"shard_lifetime":         1.5,
		"shard_gravity":          1.0,
		"shard_spin_speed":       8.0,
		"shard_size":             0.25,
	}

static func build(uniforms: Dictionary) -> Node3D:
	# Root is a VFXIceCaster (Node3D + script) — it reads its own xform in
	# _ready and launches the shards along its forward direction.
	var root := VFXIceCaster.new()
	root.name = "VFX_Ice"
	root.uniforms = uniforms.duplicate(true)
	# Burst particles at the cast point (cosmetic frost puff).
	var p := GPUParticles3D.new()
	p.name = "Particles"
	p.lifetime = float(uniforms.get("lifetime", 1.4))
	p.amount = int(uniforms.get("amount", 120))
	p.one_shot = true
	p.explosiveness = 0.5
	p.randomness = 0.4
	p.emitting = false
	root.add_child(p)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.5, 0.5)
	p.draw_pass_1 = quad
	var pm := VFXPresetCommon.get_or_make_process_material("ice", uniforms)
	VFXPresetCommon.emission_shape_to_pm(pm, 0)
	p.process_material = pm
	quad.material = VFXPresetCommon.get_or_make_quad_material("ice", uniforms)
	# Burst-area damage volume (small) at cast point.
	VFXPresetCommon.add_damage_volume(root, 1.2, int(uniforms.get("damage", 20)) / 2, 0.4)
	p.emitting = true
	return root
