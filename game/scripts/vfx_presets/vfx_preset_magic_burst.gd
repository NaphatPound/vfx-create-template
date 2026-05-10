class_name VFXPresetMagicBurst
extends RefCounted

static func defaults() -> Dictionary:
	return {
		"emission_color": Color(0.85, 0.55, 1.0, 1.0),
		"lifetime":       0.8,
		"start_scale":    0.3,
		"end_scale":      0.0,
		"gravity":        Vector3(0.0, 0.0, 0.0),
		"spread_radians": PI,
		"noise_strength": 0.0,
		"amount":         180,
		"damage":         28,
	}

static func build(uniforms: Dictionary) -> Node3D:
	var root := VFXPresetCommon.make_root("VFX_MagicBurst", float(uniforms.get("lifetime", 0.8)), int(uniforms.get("amount", 180)))
	var p: GPUParticles3D = root.get_node("Particles")
	var pm := VFXPresetCommon.get_or_make_process_material("magic_burst", uniforms)
	VFXPresetCommon.emission_shape_to_pm(pm, 2)
	p.process_material = pm
	var quad: QuadMesh = p.draw_pass_1
	quad.size = Vector2(0.3, 0.3)
	quad.material = VFXPresetCommon.get_or_make_quad_material("magic_burst", uniforms)
	VFXPresetCommon.add_damage_volume(root, 2.5, int(uniforms.get("damage", 28)), 0.35)
	p.emitting = true
	return root
