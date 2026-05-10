class_name VFXShard
extends Node3D

# Single flying VFX projectile — combines a procedural 3D mesh, a tween-driven
# spawn/spin/despawn animation, an Area3D damage volume, and an optional
# GPUParticles3D trail. Designed to be reused by any preset that wants
# "summon a thing and fling it forward" behaviour (ice shard, fireball, etc.).

signal detonated(shard: VFXShard)

var velocity: Vector3 = Vector3.ZERO
var lifetime: float = 1.5
var spin_speed: float = 4.0
var gravity: float = 1.0
var damage: int = 20
var size: float = 0.25
var color: Color = Color(0.65, 0.85, 1.0, 1.0)

var _age: float = 0.0
var _consumed: bool = false
var _mesh_inst: MeshInstance3D = null
var _area: Area3D = null
var _trail: GPUParticles3D = null
var _impact_burst_color: Color = Color(0.65, 0.85, 1.0, 1.0)

func setup(mesh_res: Mesh, mat: Material, attach_trail: bool = true) -> void:
	_mesh_inst = MeshInstance3D.new()
	_mesh_inst.mesh = mesh_res
	if mat != null:
		_mesh_inst.material_override = mat
	_mesh_inst.scale = Vector3.ZERO  # scale-up tween on spawn
	add_child(_mesh_inst)
	_area = Area3D.new()
	_area.collision_layer = 1 << 5  # vfx_damage
	_area.collision_mask = 1 << 4   # enemy_hurtbox
	_area.monitoring = true
	var shape := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = max(0.1, size * 0.6)
	shape.shape = s
	_area.add_child(shape)
	add_child(_area)
	_area.body_entered.connect(_on_hit_body)
	_area.area_entered.connect(_on_hit_area)
	if attach_trail:
		_trail = _make_trail()
		add_child(_trail)
	# Spawn-in: scale 0 -> size over 0.1s.
	var t := create_tween()
	t.tween_property(_mesh_inst, "scale", Vector3.ONE * size, 0.1).from(Vector3.ZERO)

static var _trail_ppm_cache: Dictionary = {}   # color hex -> ParticleProcessMaterial

func _make_trail() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Trail"
	p.lifetime = 0.4
	p.amount = 30
	p.one_shot = false
	p.emitting = true
	p.local_coords = false
	# Cache the trail process material per color (mostly per-preset since
	# colors stay constant during a session). Without this, every shard
	# allocates a new ParticleProcessMaterial — a fresh shader compile per
	# shard, which is the thing that causes the cast hitch.
	var color_key: String = color.to_html(true)
	var pm: ParticleProcessMaterial
	if _trail_ppm_cache.has(color_key):
		pm = _trail_ppm_cache[color_key]
	else:
		pm = ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
		pm.direction = Vector3(0, 0, 0)
		pm.spread = 25.0
		pm.gravity = Vector3.ZERO
		pm.initial_velocity_min = 0.2
		pm.initial_velocity_max = 0.6
		pm.scale_min = size * 0.4
		pm.scale_max = size * 0.7
		pm.color = color
		var grad := Gradient.new()
		grad.set_color(0, Color(color.r, color.g, color.b, 0.9))
		grad.set_color(1, Color(color.r, color.g, color.b, 0.0))
		var gtex := GradientTexture1D.new()
		gtex.gradient = grad
		pm.color_ramp = gtex
		_trail_ppm_cache[color_key] = pm
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.2, 0.2)
	# Reuse the preset's already-cached quad material (cached by color hex).
	quad.material = VFXPresetCommon.make_quad_material({"emission_color": color})
	p.draw_pass_1 = quad
	return p

func _process(delta: float) -> void:
	if _consumed:
		return
	_age += delta
	# Apply gravity to velocity along world -Y.
	velocity.y -= gravity * delta
	global_position += velocity * delta
	# Spin the mesh (independent axes so it tumbles).
	if _mesh_inst != null:
		_mesh_inst.rotate_x(spin_speed * delta)
		_mesh_inst.rotate_y(spin_speed * 0.7 * delta)
		_mesh_inst.rotate_z(spin_speed * 0.4 * delta)
	if _age >= lifetime:
		_detonate(global_position)

func _on_hit_body(b: Node) -> void:
	if _consumed:
		return
	if b.has_method("take_damage"):
		var b3 := b as Node3D
		var dir: Vector3 = velocity.normalized()
		b.call("take_damage", damage, dir)
	_detonate(global_position)

func _on_hit_area(a: Area3D) -> void:
	if _consumed:
		return
	var parent_owner := a.get_parent()
	if parent_owner != null and parent_owner.has_method("take_damage"):
		var dir: Vector3 = velocity.normalized()
		parent_owner.call("take_damage", damage, dir)
		_detonate(global_position)

func _detonate(at: Vector3) -> void:
	if _consumed:
		return
	_consumed = true
	if _area != null:
		_area.monitoring = false
	# Stop the trail emitting; let it fade.
	if _trail != null:
		_trail.emitting = false
	# Spawn an impact burst at the detonation point.
	_spawn_impact_burst(at)
	# Quick scale-down on the mesh, then free.
	if _mesh_inst != null:
		var t := create_tween()
		t.tween_property(_mesh_inst, "scale", Vector3.ZERO, 0.12)
		t.parallel().tween_property(_mesh_inst, "rotation", _mesh_inst.rotation + Vector3(2, 2, 2), 0.12)
		t.tween_callback(queue_free)
	else:
		queue_free()
	detonated.emit(self)

static var _impact_ppm_cache: Dictionary = {}   # color hex -> ParticleProcessMaterial

func _spawn_impact_burst(at: Vector3) -> void:
	var burst := GPUParticles3D.new()
	burst.name = "ImpactBurst"
	burst.lifetime = 0.5
	burst.amount = 60
	burst.one_shot = true
	burst.emitting = false
	var color_key: String = _impact_burst_color.to_html(true)
	var pm: ParticleProcessMaterial
	if _impact_ppm_cache.has(color_key):
		pm = _impact_ppm_cache[color_key]
	else:
		pm = ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
		pm.emission_sphere_radius = 0.05
		pm.spread = 180.0
		pm.gravity = Vector3(0, -2, 0)
		pm.initial_velocity_min = 3.0
		pm.initial_velocity_max = 6.0
		pm.scale_min = size * 0.3
		pm.scale_max = size * 0.6
		pm.color = _impact_burst_color
		var grad := Gradient.new()
		grad.set_color(0, Color(_impact_burst_color.r, _impact_burst_color.g, _impact_burst_color.b, 1.0))
		grad.set_color(1, Color(_impact_burst_color.r, _impact_burst_color.g, _impact_burst_color.b, 0.0))
		var gtex := GradientTexture1D.new()
		gtex.gradient = grad
		pm.color_ramp = gtex
		_impact_ppm_cache[color_key] = pm
	burst.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.2, 0.2)
	quad.material = VFXPresetCommon.make_quad_material({"emission_color": _impact_burst_color})
	burst.draw_pass_1 = quad
	# Parent burst at the detonation point (world space) into the scene root.
	var scene := get_tree().current_scene
	if scene != null:
		scene.add_child(burst)
		burst.global_position = at
		burst.emitting = true
		# Auto-free after burst.
		var t := burst.create_tween()
		t.tween_interval(burst.lifetime + 0.1)
		t.tween_callback(burst.queue_free)
