class_name VFXPresetFire
extends RefCounted

static func defaults() -> Dictionary:
	return {
		"emission_color": Color(1.0, 0.45, 0.05, 1.0),
		"lifetime":       1.1,
		"start_scale":    0.6,
		"end_scale":      0.05,
		"gravity":        Vector3(0.0, 1.5, 0.0),
		"spread_radians": 0.5,
		"noise_strength": 0.7,
		"amount":         140,
		"damage":         25,
	}

static func build(uniforms: Dictionary) -> Node3D:
	var root := VFXPresetCommon.make_root("VFX_Fire", float(uniforms.get("lifetime", 1.1)), int(uniforms.get("amount", 140)))
	var p: GPUParticles3D = root.get_node("Particles")
	var pm := VFXPresetCommon.get_or_make_process_material("fire", uniforms)
	VFXPresetCommon.emission_shape_to_pm(pm, 1)
	p.process_material = pm
	var quad: QuadMesh = p.draw_pass_1
	quad.material = VFXPresetCommon.get_or_make_quad_material("fire", uniforms)
	VFXPresetCommon.add_damage_volume(root, 1.4, int(uniforms.get("damage", 25)), 0.45)
	p.emitting = true
	return root
