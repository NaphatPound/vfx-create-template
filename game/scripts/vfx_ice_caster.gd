class_name VFXIceCaster
extends Node3D

# Root node for the "ice projectile" preset. On _ready (after spawn(...)
# placed us at the cast transform), reads our own global_transform.basis.z as
# the forward vector and launches N shards in a forward cone.

var uniforms: Dictionary = {}

func _ready() -> void:
	# Read shard params with sensible defaults.
	var count: int           = int(uniforms.get("shard_count", 5))
	var speed: float         = float(uniforms.get("shard_speed", 12.0))
	var spread_rad: float    = float(uniforms.get("shard_spread_radians", 0.3))
	var lifetime: float      = float(uniforms.get("shard_lifetime", 1.5))
	var gravity: float       = float(uniforms.get("shard_gravity", 1.0))
	var spin_speed: float    = float(uniforms.get("shard_spin_speed", 8.0))
	var size: float          = float(uniforms.get("shard_size", 0.25))
	var damage: int          = int(uniforms.get("damage", 25))
	var color: Color         = uniforms.get("emission_color", Color(0.65, 0.85, 1.0, 1.0))
	var enabled: bool        = bool(uniforms.get("shard_enabled", true))
	if not enabled or count <= 0:
		return
	# Forward = local +Z of the spawn transform (model_container's facing).
	var fwd: Vector3 = global_transform.basis.z.normalized()
	if fwd.length() < 0.01:
		fwd = Vector3(0, 0, 1)
	var up: Vector3 = Vector3(0, 1, 0)
	var right: Vector3 = fwd.cross(up).normalized()
	if right.length() < 0.01:
		right = Vector3(1, 0, 0)
	# Build mesh + material once, share across shards.
	var mesh_res: ArrayMesh = VFXPresetCommon.make_shard_mesh()
	var mat: StandardMaterial3D = VFXPresetCommon.make_shard_material(color)
	var scene := get_tree().current_scene
	if scene == null:
		return
	# Stagger spawn over a tiny window so the shards "burst out" rather than
	# pop simultaneously — feels more like a magic cast.
	for i in count:
		var t_index: float = float(i) / max(1.0, float(count - 1))   # 0..1
		# Cone direction: yaw within ±spread_rad horizontally, slight pitch.
		var yaw: float = (t_index - 0.5) * 2.0 * spread_rad
		var pitch: float = (randf() - 0.5) * spread_rad * 0.5
		var dir: Vector3 = (
			fwd.rotated(up, yaw).rotated(right, pitch)
		).normalized()
		var shard := VFXShard.new()
		shard.size = size
		shard.lifetime = lifetime
		shard.spin_speed = spin_speed + (randf() - 0.5) * 2.0
		shard.gravity = gravity
		shard.damage = damage
		shard.color = color
		shard.velocity = dir * speed
		scene.add_child(shard)
		shard.global_position = global_position + dir * 0.2
		shard.setup(mesh_res, mat, true)
		# Stagger: each subsequent shard is invisible+frozen for a moment.
		if i > 0:
			shard._consumed = true   # pause physics
			if shard._mesh_inst != null:
				shard._mesh_inst.visible = false
			var stagger_t := shard.create_tween()
			stagger_t.tween_interval(t_index * 0.08)
			stagger_t.tween_callback(func() -> void:
				if not is_instance_valid(shard):
					return
				shard._consumed = false
				if shard._mesh_inst != null:
					shard._mesh_inst.visible = true
			)
