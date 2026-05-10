extends Node

# VFXFactory — autoload that owns the registry of VFX presets, instantiates
# them on demand, and persists user edits to disk. The six built-in presets
# register themselves here in _ready(); the param panel calls update_live() to
# nudge uniforms while the player observes; spawn() builds a self-cleaning
# Node3D containing the GPUParticles3D + Area3D damage volume.

signal preset_changed(id: String)
signal uniforms_changed(id: String)

const PRESET_DIR := "user://presets"

var _builders: Dictionary = {}        # id -> Callable(uniforms: Dictionary) -> Node3D
var _defaults: Dictionary = {}        # id -> factory uniforms
var _current: Dictionary = {}         # id -> live uniforms (defaults overlaid with disk)
var _live_emitter_refs: Dictionary = {} # id -> WeakRef<GPUParticles3D>
var _warmup_done: bool = false

signal warmup_complete

func _ready() -> void:
	if not DirAccess.dir_exists_absolute(PRESET_DIR):
		DirAccess.make_dir_recursive_absolute(PRESET_DIR)
	_register_builtins()
	for id in _defaults.keys():
		_current[id] = _defaults[id].duplicate(true)
		var saved := _read_preset_from_disk(id)
		if not saved.is_empty():
			for k in saved.keys():
				_current[id][k] = saved[k]
	# Warmup runs after the main scene is up. Doing it deferred + awaiting
	# scene-ready avoids the chicken-and-egg where the autoload's _ready fires
	# before Main.tscn instantiates.
	call_deferred("_warmup")

func _warmup() -> void:
	# Pre-compile every preset's shaders + upload textures so the first
	# in-game cast doesn't stall the main thread. The trick: spawn each
	# preset hidden far below the world, force-emit one frame, then free.
	# After this, every cached resource (PPM, quad mat, shard mesh, soft-dot
	# texture, shard mat, trail mat) is GPU-resident and shader-compiled.
	if _warmup_done:
		return
	# Wait for the scene to exist.
	for _i in 30:
		if get_tree().current_scene != null:
			break
		await get_tree().process_frame
	var scene := get_tree().current_scene
	if scene == null:
		# Bail; first cast will pay the compile cost. Not fatal.
		return
	var anchor := Node3D.new()
	anchor.name = "_VFXWarmupAnchor"
	scene.add_child(anchor)
	anchor.global_position = Vector3(0, -2000, 0)
	# Spawn a copy of every preset so each material's shader compiles.
	for id in _defaults.keys():
		var node: Node3D = spawn(id, anchor.global_transform, anchor, null)
		if node == null:
			continue
	# Let the GPU process the spawn and compile shaders. 4 frames is enough
	# in practice on desktop; on web the browser may still need a few more.
	for _i in 8:
		await get_tree().process_frame
	# Free everything under the anchor.
	if is_instance_valid(anchor):
		anchor.queue_free()
	_warmup_done = true
	warmup_complete.emit()
	print("[VFXFactory] warmup complete (%d presets pre-compiled)" % _defaults.size())

func _register_builtins() -> void:
	register_preset("fire",         VFXPresetFire.defaults(),        Callable(VFXPresetFire,        "build"))
	register_preset("ice",          VFXPresetIce.defaults(),         Callable(VFXPresetIce,         "build"))
	register_preset("lightning",    VFXPresetLightning.defaults(),   Callable(VFXPresetLightning,   "build"))
	register_preset("poison",       VFXPresetPoison.defaults(),      Callable(VFXPresetPoison,      "build"))
	register_preset("smoke",        VFXPresetSmoke.defaults(),       Callable(VFXPresetSmoke,       "build"))
	register_preset("magic_burst",  VFXPresetMagicBurst.defaults(),  Callable(VFXPresetMagicBurst,  "build"))
	register_preset("laser_beam",   VFXPresetLaserBeam.defaults(),   Callable(VFXPresetLaserBeam,   "build"))
	register_preset("thunder_strike", VFXPresetThunderStrike.defaults(), Callable(VFXPresetThunderStrike, "build"))
	register_preset("earth_spike",  VFXPresetEarthSpike.defaults(),  Callable(VFXPresetEarthSpike,  "build"))

func register_preset(id: String, defaults: Dictionary, builder: Callable) -> void:
	_builders[id] = builder
	_defaults[id] = defaults.duplicate(true)

func get_preset_ids() -> Array:
	# Order matches registration order (Dictionary preserves insertion order in Godot 4).
	return _defaults.keys()

func get_uniforms(id: String) -> Dictionary:
	return _current.get(id, {}).duplicate(true)

func get_factory_defaults(id: String) -> Dictionary:
	return _defaults.get(id, {}).duplicate(true)

func build(id: String) -> Node3D:
	# Build but do NOT add to scene tree. Used by the exporter so e.g. an
	# ice cast doesn't trigger VFXIceCaster._ready and spawn shards into
	# the live game world while we're packing a .tscn.
	if not _builders.has(id):
		push_warning("VFXFactory.build: unknown preset id '%s'" % id)
		return null
	var builder: Callable = _builders[id]
	var uniforms: Dictionary = _current.get(id, _defaults.get(id, {})).duplicate(true)
	var node: Node3D = builder.call(uniforms)
	return node

func spawn(id: String, xform: Transform3D, parent: Node = null, target: Node3D = null) -> Node3D:
	if not _builders.has(id):
		push_warning("VFXFactory: unknown preset id '%s'" % id)
		return null
	var builder: Callable = _builders[id]
	var uniforms: Dictionary = _current.get(id, _defaults.get(id, {})).duplicate(true)
	# Special handling: lightning preset needs a target reference baked into uniforms.
	if id == "lightning" and target != null:
		uniforms["_target_global_position"] = target.global_position
	var node: Node3D = builder.call(uniforms)
	if node == null:
		push_warning("VFXFactory: builder for '%s' returned null" % id)
		return null
	print("[VFXFactory] spawn id=%s amount=%s lifetime=%s" % [id, str(uniforms.get("amount")), str(uniforms.get("lifetime"))])
	node.global_transform = xform
	if parent == null:
		parent = get_tree().current_scene
	if parent != null:
		parent.add_child(node)
	# Track the most-recent live emitter for live update routing.
	var emitter := node.find_child("Particles", true, false)
	if emitter is GPUParticles3D:
		_live_emitter_refs[id] = weakref(emitter)
		# Auto-cleanup once the one-shot finishes.
		emitter.finished.connect(func() -> void:
			# Defer free so any tail effects (lights) finish too.
			var t := node.create_tween()
			t.tween_interval(1.0)
			t.tween_callback(node.queue_free)
		)
	return node

func update_live(id: String, key: String, value: Variant) -> void:
	if not _current.has(id):
		return
	_current[id][key] = value
	uniforms_changed.emit(id)
	# Push to the live emitter if one exists.
	var ref: WeakRef = _live_emitter_refs.get(id, null)
	if ref == null:
		return
	var emitter: Node = ref.get_ref()
	if emitter == null or not is_instance_valid(emitter):
		return
	if emitter is GPUParticles3D:
		_apply_uniform_to_emitter(emitter as GPUParticles3D, key, value)

func _apply_uniform_to_emitter(emitter: GPUParticles3D, key: String, value: Variant) -> void:
	# Top-level GPUParticles3D properties first.
	match key:
		"lifetime":
			emitter.lifetime = float(value)
			return
		"amount":
			emitter.amount = int(value)
			return
	var pm := emitter.process_material
	if pm is ParticleProcessMaterial:
		var ppm := pm as ParticleProcessMaterial
		match key:
			"emission_color":
				ppm.color = value
				# Also update the quad material albedo so the next emitted
				# particle reads the new tint.
				if emitter.draw_pass_1 is QuadMesh:
					var mat := (emitter.draw_pass_1 as QuadMesh).material
					if mat is StandardMaterial3D:
						(mat as StandardMaterial3D).albedo_color = value
			"gravity":
				ppm.gravity = value
			"spread_radians":
				ppm.spread = rad_to_deg(float(value))
			"start_scale":
				var f := float(value)
				ppm.scale_min = f
				ppm.scale_max = f
			# end_scale would require regenerating the curve; live edit only
			# applies on next cast. (Documented in info.md §10.)

func save_preset(id: String) -> void:
	if not _current.has(id):
		return
	var path := _disk_path(id)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("VFXFactory: could not open %s for write" % path)
		return
	var serial := _serialize(_current[id])
	serial["id"] = id
	serial["saved_at"] = Time.get_datetime_string_from_system(true)
	f.store_string(JSON.stringify(serial, "  "))
	f.close()
	print("VFXFactory: saved preset '%s' -> %s" % [id, path])

func load_preset(id: String) -> void:
	var saved := _read_preset_from_disk(id)
	if saved.is_empty():
		return
	for k in saved.keys():
		_current[id][k] = saved[k]
	uniforms_changed.emit(id)
	preset_changed.emit(id)

func reset_preset(id: String) -> void:
	if not _defaults.has(id):
		return
	_current[id] = _defaults[id].duplicate(true)
	# Delete any saved override.
	var path := _disk_path(id)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	uniforms_changed.emit(id)
	preset_changed.emit(id)

func _disk_path(id: String) -> String:
	return "%s/%s.json" % [PRESET_DIR, id]

func _read_preset_from_disk(id: String) -> Dictionary:
	var path := _disk_path(id)
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	var raw := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed
	# We stored the uniforms flat (alongside id + saved_at) — pull only the
	# keys the defaults registered, ignoring metadata. That way a future schema
	# change won't pollute live uniforms with junk.
	var defaults: Dictionary = _defaults.get(id, {})
	var out: Dictionary = {}
	for k in defaults.keys():
		if d.has(k):
			out[k] = _deserialize_value(defaults[k], d[k])
	return out

func _serialize(uniforms: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in uniforms.keys():
		var v: Variant = uniforms[k]
		match typeof(v):
			TYPE_COLOR:
				var c: Color = v
				out[k] = [c.r, c.g, c.b, c.a]
			TYPE_VECTOR3:
				var vv: Vector3 = v
				out[k] = [vv.x, vv.y, vv.z]
			TYPE_VECTOR2:
				var v2: Vector2 = v
				out[k] = [v2.x, v2.y]
			_:
				out[k] = v
	return out

func _deserialize_value(template: Variant, raw: Variant) -> Variant:
	# Cast the JSON-parsed value back to the type the default declared.
	match typeof(template):
		TYPE_COLOR:
			if raw is Array and (raw as Array).size() >= 4:
				return Color(raw[0], raw[1], raw[2], raw[3])
		TYPE_VECTOR3:
			if raw is Array and (raw as Array).size() >= 3:
				return Vector3(raw[0], raw[1], raw[2])
		TYPE_VECTOR2:
			if raw is Array and (raw as Array).size() >= 2:
				return Vector2(raw[0], raw[1])
		TYPE_FLOAT:
			return float(raw)
		TYPE_INT:
			return int(raw)
		TYPE_BOOL:
			return bool(raw)
	return raw
