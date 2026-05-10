class_name VFXPresetPoison
extends RefCounted

static func defaults() -> Dictionary:
	return {
		"emission_color": Color(0.4, 0.85, 0.3, 1.0),
		"lifetime":       1.6,
		"start_scale":    0.45,
		"end_scale":      0.15,
		"gravity":        Vector3(0.0, -2.0, 0.0),
		"spread_radians": 1.5,
		"noise_strength": 0.4,
		"amount":         100,
		"damage":         18,
	}

static func build(uniforms: Dictionary) -> Node3D:
	var root := VFXPresetCommon.make_root("VFX_Poison", float(uniforms.get("lifetime", 1.6)), int(uniforms.get("amount", 100)))
	var p: GPUParticles3D = root.get_node("Particles")
	var pm := VFXPresetCommon.get_or_make_process_material("poison", uniforms)
	VFXPresetCommon.emission_shape_to_pm(pm, 0)
	p.process_material = pm
	var quad: QuadMesh = p.draw_pass_1
	quad.material = VFXPresetCommon.get_or_make_quad_material("poison", uniforms)
	VFXPresetCommon.add_damage_volume(root, 2.0, int(uniforms.get("damage", 18)), 0.7)
	p.emitting = true
	return root
