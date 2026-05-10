class_name VFXPresetSmoke
extends RefCounted

static func defaults() -> Dictionary:
	return {
		"emission_color": Color(0.55, 0.55, 0.55, 0.7),
		"lifetime":       2.5,
		"start_scale":    0.7,
		"end_scale":      1.4,
		"gravity":        Vector3(0.0, 0.6, 0.0),
		"spread_radians": 0.8,
		"noise_strength": 0.3,
		"amount":         110,
		"damage":         5,
	}

static func build(uniforms: Dictionary) -> Node3D:
	var root := VFXPresetCommon.make_root("VFX_Smoke", float(uniforms.get("lifetime", 2.5)), int(uniforms.get("amount", 110)))
	var p: GPUParticles3D = root.get_node("Particles")
	var pm := VFXPresetCommon.get_or_make_process_material("smoke", uniforms)
	VFXPresetCommon.emission_shape_to_pm(pm, 1)
	p.process_material = pm
	var quad: QuadMesh = p.draw_pass_1
	quad.size = Vector2(0.7, 0.7)
	quad.material = VFXPresetCommon.get_or_make_quad_material("smoke", uniforms)
	VFXPresetCommon.add_damage_volume(root, 1.8, int(uniforms.get("damage", 5)), 0.4)
	p.emitting = true
	return root
