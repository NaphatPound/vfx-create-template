class_name VFXPresetLightning
extends RefCounted

# Lightning is the odd one out — instead of a particle blob, we draw a
# procedural zig-zag mesh from the origin to a point 8m forward, plus a small
# impact sparkle at the origin point.

static func defaults() -> Dictionary:
	return {
		"emission_color": Color(0.7, 0.9, 1.0, 1.0),
		"lifetime":       0.4,
		"start_scale":    0.18,
		"end_scale":      0.05,
		"gravity":        Vector3(0.0, 0.0, 0.0),
		"spread_radians": 0.4,
		"noise_strength": 1.5,
		"amount":         60,
		"damage":         35,
	}

static func build(uniforms: Dictionary) -> Node3D:
	var root := VFXPresetCommon.make_root("VFX_Lightning", float(uniforms.get("lifetime", 0.4)), int(uniforms.get("amount", 60)))
	var p: GPUParticles3D = root.get_node("Particles")
	var pm := VFXPresetCommon.get_or_make_process_material("lightning", uniforms)
	VFXPresetCommon.emission_shape_to_pm(pm, 0)
	p.process_material = pm
	var quad: QuadMesh = p.draw_pass_1
	quad.size = Vector2(0.25, 0.25)
	quad.material = VFXPresetCommon.get_or_make_quad_material("lightning", uniforms)
	# Bolt mesh
	var bolt := MeshInstance3D.new()
	bolt.name = "Bolt"
	bolt.mesh = _build_bolt_mesh(8.0, 8)
	var bolt_mat := StandardMaterial3D.new()
	bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bolt_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bolt_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bolt_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bolt_mat.albedo_color = uniforms.get("emission_color", Color(0.7, 0.9, 1.0, 1.0))
	bolt.material_override = bolt_mat
	root.add_child(bolt)
	var lt: float = float(uniforms.get("lifetime", 0.4))
	var t := root.create_tween()
	t.tween_property(bolt_mat, "albedo_color:a", 0.0, lt).from(1.0)
	# Damage volume — capsule along the bolt path (local +Z forward, length 8m).
	var area := Area3D.new()
	area.name = "DamageVolume"
	area.collision_layer = 1 << 5
	area.collision_mask = 1 << 4
	area.monitoring = true
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.5
	cap.height = 8.0
	shape.shape = cap
	shape.rotation = Vector3(deg_to_rad(90.0), 0.0, 0.0)
	shape.position = Vector3(0.0, 0.0, 4.0)
	area.add_child(shape)
	root.add_child(area)
	var damage := int(uniforms.get("damage", 35))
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
	var t2 := root.create_tween()
	t2.tween_interval(0.2)
	t2.tween_callback(func() -> void:
		if is_instance_valid(area):
			area.monitoring = false
	)
	p.emitting = true
	return root

static func _build_bolt_mesh(length: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var width := 0.12
	for i in range(segments + 1):
		var t := float(i) / float(segments)
		var z := t * length
		var jitter := 0.0 if (i == 0 or i == segments) else (randf() - 0.5) * 0.4
		var px := jitter
		st.add_vertex(Vector3(px - width, 0, z))
		st.add_vertex(Vector3(px + width, 0, z))
	return st.commit()
