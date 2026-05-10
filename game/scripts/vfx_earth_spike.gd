class_name VFXEarthSpike
extends Node3D

# Caster node for the "earth spike" preset. Spawns 6 procedural rock meshes
# in a forward line at staggered times. Each rock starts entirely below the
# ground and tweens upward to plant itself with its top sticking out. Small
# stone-debris particles erupt around each rock as it rises. A cracked-earth
# decal lies flat under each rock if cracked_earth textures are present.

var uniforms: Dictionary = {}
const ROCK_COUNT_DEFAULT := 6

func _ready() -> void:
	var spike_count: int            = int(uniforms.get("spike_count", ROCK_COUNT_DEFAULT))
	var spacing: float              = float(uniforms.get("spike_spacing", 1.6))
	var first_distance: float       = float(uniforms.get("first_distance", 1.6))
	var height_min: float           = float(uniforms.get("height_min", 0.6))
	var height_max: float           = float(uniforms.get("height_max", 2.6))
	var size_min: float             = float(uniforms.get("size_min", 0.35))
	var size_max: float             = float(uniforms.get("size_max", 0.7))
	var rise_duration: float        = float(uniforms.get("rise_duration", 0.35))
	var stagger: float              = float(uniforms.get("stagger", 0.09))
	var hold_duration: float        = float(uniforms.get("hold_duration", 0.6))
	var fade_duration: float        = float(uniforms.get("fade_duration", 0.5))
	var damage: int                 = int(uniforms.get("damage", 35))
	var rock_color: Color           = uniforms.get("rock_color", Color(0.42, 0.32, 0.22, 1.0))
	var ground_y: float             = float(uniforms.get("ground_y", 0.0))
	var debris_count: int           = int(uniforms.get("debris_count", 18))
	# Snap origin to ground level so all spikes plant from y=ground_y. The
	# caster's basis already aligns local +Z with the player's facing
	# direction (set by player_controller from model_container.basis), so
	# we can place children in *local* space using Vector3(0, y, distance)
	# and they automatically appear ahead of the player regardless of yaw.
	# (Earlier bug: we computed `fwd = global_transform.basis.z` and then
	# wrote `rock.position += fwd * distance`, mixing world-space `fwd`
	# with local-space `position` — rocks appeared in the wrong direction
	# whenever the player wasn't facing world +Z.)
	global_position.y = ground_y
	# Load cracked-earth texture variants (any 1–8 frames).
	var earth_frames: Array[Texture2D] = []
	for i in range(1, 9):
		var p := "res://assets/textures/cracked_earth_%02d.png" % i
		if ResourceLoader.exists(p):
			var tex: Texture2D = load(p)
			if tex != null:
				earth_frames.append(tex)
	# Shared material (rock surface) — duplicated lightly per spike if you
	# want per-rock tint variation later.
	var rock_mat := StandardMaterial3D.new()
	rock_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	rock_mat.albedo_color = rock_color
	rock_mat.roughness = 0.85
	rock_mat.metallic = 0.05
	# Build N spikes, each progressively taller + larger, staggered in time.
	for i in spike_count:
		var t_index: float = float(i) / max(1.0, float(spike_count - 1))   # 0..1
		var height: float = lerp(height_min, height_max, t_index)
		var size: float = lerp(size_min, size_max, t_index)
		var distance: float = first_distance + float(i) * spacing
		var rock := MeshInstance3D.new()
		rock.name = "Spike_%d" % i
		rock.mesh = _build_rock_mesh(i, size, height)
		rock.material_override = rock_mat
		# Local-space position: forward direction is local +Z. Buried means
		# y = -height*2 (whole rock is below the caster's ground plane).
		rock.position = Vector3(0, -height * 2.0, distance)
		add_child(rock)
		# Cracked-earth decal under each spike — flat quad on the ground.
		var decal: MeshInstance3D = null
		if not earth_frames.is_empty():
			decal = MeshInstance3D.new()
			decal.name = "Crack_%d" % i
			var dq := QuadMesh.new()
			var decal_size: float = size * 4.0
			dq.size = Vector2(decal_size, decal_size)
			decal.mesh = dq
			decal.rotation = Vector3(deg_to_rad(-90.0), 0.0, 0.0)
			# Decal sits at the spike's ground position (local +Z = forward).
			decal.position = Vector3(0, 0.04, distance)
			var dmat := StandardMaterial3D.new()
			dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			dmat.cull_mode = BaseMaterial3D.CULL_DISABLED
			dmat.albedo_color = Color(1, 1, 1, 0)   # invisible at spawn — fades in
			dmat.albedo_texture = earth_frames[randi() % earth_frames.size()]
			decal.material_override = dmat
			add_child(decal)
		# Debris emitter around each spike — small brown stones flying up
		# and outward when the rock breaks the ground.
		var debris := _make_debris(rock_color, size, debris_count)
		debris.position = Vector3(0, 0.05, distance)
		add_child(debris)
		# Animation: stagger by `stagger * i`; rise to ground level over
		# rise_duration; hold; fade out.
		var rt := rock.create_tween()
		rt.tween_interval(stagger * float(i))
		# Trigger debris + decal at the same instant the rock starts rising.
		rt.tween_callback(func() -> void:
			if is_instance_valid(debris):
				debris.emitting = true
			if decal != null and is_instance_valid(decal):
				var dmat: StandardMaterial3D = decal.material_override
				if dmat:
					var ft := decal.create_tween()
					ft.tween_property(dmat, "albedo_color:a", 1.0, 0.12)
					ft.tween_interval(hold_duration + rise_duration)
					ft.tween_property(dmat, "albedo_color:a", 0.0, fade_duration)
		)
		# Rise from buried to planted (local y goes from -height*2 to 0;
		# 0 in caster local space = ground_y in world).
		rt.tween_property(rock, "position", Vector3(0, 0, distance), rise_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		# Hold.
		rt.tween_interval(hold_duration)
		# Sink back / fade. Use mesh material override duplicate so per-rock
		# alpha tween doesn't affect the shared rock_mat (which is shared).
		var solo_mat: StandardMaterial3D = rock_mat.duplicate(true)
		solo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		solo_mat.albedo_color = rock_color
		rt.tween_callback(func() -> void:
			if is_instance_valid(rock):
				rock.material_override = solo_mat
		)
		rt.tween_property(solo_mat, "albedo_color:a", 0.0, fade_duration)
		# Sink back halfway underground (local y = -height/2).
		rt.parallel().tween_property(rock, "position:y", -height * 0.5, fade_duration)
		rt.tween_callback(rock.queue_free)
	# Damage volume — capsule along the forward line covering all 6 spikes.
	var area := Area3D.new()
	area.name = "DamageVolume"
	area.collision_layer = 1 << 5
	area.collision_mask = 1 << 4
	area.monitoring = true
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	var line_length: float = first_distance + (spike_count - 1) * spacing + spacing * 0.5
	cap.radius = max(0.6, size_max * 1.2)
	cap.height = max(2.0, line_length)
	shape.shape = cap
	shape.rotation = Vector3(deg_to_rad(90.0), 0.0, 0.0)
	# Local space: capsule extends forward (along caster's local +Z), centred
	# at line_length/2 forward and at height_max/2 above ground.
	shape.position = Vector3(0, height_max * 0.5, line_length * 0.5)
	area.add_child(shape)
	add_child(area)
	# World-space forward used as the knockback fallback when we can't
	# resolve a per-target direction.
	var world_fwd: Vector3 = global_transform.basis.z.normalized()
	area.body_entered.connect(func(b: Node) -> void:
		if b.has_method("take_damage"):
			var b3 := b as Node3D
			var dir: Vector3 = world_fwd
			if b3 != null:
				dir = (b3.global_position - global_position).normalized()
			b.call("take_damage", damage, dir)
	)
	area.area_entered.connect(func(a: Area3D) -> void:
		var owner_node := a.get_parent()
		if owner_node == null or not owner_node.has_method("take_damage"):
			return
		var p3 := owner_node as Node3D
		var dir: Vector3 = world_fwd
		if p3 != null:
			dir = (p3.global_position - global_position).normalized()
		owner_node.call("take_damage", damage, dir)
	)
	# Disable damage after the wave finishes (last spike hold + fade ends).
	var total_lifetime: float = stagger * float(spike_count) + rise_duration + hold_duration + fade_duration
	var area_t := area.create_tween()
	area_t.tween_interval(total_lifetime - 0.1)
	area_t.tween_callback(func() -> void:
		if is_instance_valid(area):
			area.monitoring = false
	)
	# Free the whole caster after total lifetime + buffer.
	var self_t := create_tween()
	self_t.tween_interval(total_lifetime + 0.5)
	self_t.tween_callback(queue_free)

static func _build_rock_mesh(variant: int, base_radius: float, height: float) -> ArrayMesh:
	# Procedural irregular prism: hexagonal-ish base, top vertices pinched
	# inward + jittered so each variant looks like a unique stone spike.
	# Bottom is at y=0; top vertices converge to a central peak above height.
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345 + variant * 73
	var sides: int = 5 + (variant % 4)            # 5–8 sided prism
	var top_pinch: float = 0.25 + rng.randf() * 0.35
	var peak_offset: float = 0.15 + rng.randf() * 0.4
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Build bottom + top rings
	var bottom_verts: Array[Vector3] = []
	var top_verts: Array[Vector3] = []
	for i in sides:
		var angle: float = float(i) / float(sides) * TAU + rng.randf_range(-0.1, 0.1)
		var bx: float = cos(angle) * base_radius * (0.85 + rng.randf() * 0.3)
		var bz: float = sin(angle) * base_radius * (0.85 + rng.randf() * 0.3)
		bottom_verts.append(Vector3(bx, 0.0, bz))
		var tr: float = base_radius * top_pinch * (0.7 + rng.randf() * 0.6)
		var tx: float = cos(angle) * tr + rng.randf_range(-0.05, 0.05)
		var tz: float = sin(angle) * tr + rng.randf_range(-0.05, 0.05)
		var ty: float = height * (0.7 + rng.randf() * 0.4)
		top_verts.append(Vector3(tx, ty, tz))
	# Side walls (each face = 2 triangles)
	for i in sides:
		var i1: int = (i + 1) % sides
		var v0: Vector3 = bottom_verts[i]
		var v1: Vector3 = bottom_verts[i1]
		var v2: Vector3 = top_verts[i1]
		var v3: Vector3 = top_verts[i]
		var n: Vector3 = (v1 - v0).cross(v3 - v0).normalized()
		st.set_normal(n); st.add_vertex(v0)
		st.set_normal(n); st.add_vertex(v1)
		st.set_normal(n); st.add_vertex(v2)
		st.set_normal(n); st.add_vertex(v0)
		st.set_normal(n); st.add_vertex(v2)
		st.set_normal(n); st.add_vertex(v3)
	# Top fan: converge top ring to a peak vertex above the average top.
	var peak: Vector3 = Vector3(rng.randf_range(-0.05, 0.05), height + base_radius * peak_offset, rng.randf_range(-0.05, 0.05))
	for i in sides:
		var i1: int = (i + 1) % sides
		var v0: Vector3 = top_verts[i]
		var v1: Vector3 = top_verts[i1]
		var n: Vector3 = (v1 - v0).cross(peak - v0).normalized()
		st.set_normal(n); st.add_vertex(v0)
		st.set_normal(n); st.add_vertex(v1)
		st.set_normal(n); st.add_vertex(peak)
	# Bottom fan (faces downward, hidden by ground but closes the mesh).
	var bottom_center: Vector3 = Vector3.ZERO
	for i in sides:
		var i1: int = (i + 1) % sides
		var v0: Vector3 = bottom_verts[i1]
		var v1: Vector3 = bottom_verts[i]
		st.set_normal(Vector3.DOWN); st.add_vertex(v0)
		st.set_normal(Vector3.DOWN); st.add_vertex(v1)
		st.set_normal(Vector3.DOWN); st.add_vertex(bottom_center)
	return st.commit()

static func _make_debris(color: Color, size: float, amount: int) -> GPUParticles3D:
	# Small brown stone particles flying up + outward when a rock erupts.
	var p := GPUParticles3D.new()
	p.name = "Debris"
	p.lifetime = 0.9
	p.amount = amount
	p.one_shot = true
	p.explosiveness = 0.85
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = size * 0.5
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 55.0
	pm.gravity = Vector3(0, -14, 0)
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 6.0
	pm.angular_velocity_min = -360.0
	pm.angular_velocity_max = 360.0
	pm.scale_min = 0.06
	pm.scale_max = 0.16
	pm.color = color
	# Use the shared soft-dot texture for a chunky pebble look (cheap).
	var quad := QuadMesh.new()
	quad.size = Vector2(0.3, 0.3)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = color
	mat.albedo_texture = VFXPresetCommon.get_soft_dot_texture()
	quad.material = mat
	p.draw_pass_1 = quad
	p.process_material = pm
	return p
