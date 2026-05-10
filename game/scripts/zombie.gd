class_name Zombie
extends CharacterBody3D

# Passive test dummy for VFX. Loads its own FBX (which ships embedded Mixamo
# animations), plays an idle/walk loop, takes damage from VFX damage volumes,
# emits `died` when HP hits zero.

signal died(zombie: Zombie)

@export var hp: int = 60
@export var fbx_path: String = "res://assets/zombies/Zombiegirl W Kurniawan.fbx"
@export var move_speed: float = 1.5

@onready var model_container: Node3D = $ModelContainer
@onready var hurtbox: Area3D = $Hurtbox

var _animation_player: AnimationPlayer = null
var _idle_clip: String = ""
var _walk_clip: String = ""
var _is_dead: bool = false
var _flash_time: float = 0.0

const FLASH_DURATION := 0.18

func _ready() -> void:
	_instantiate_model()
	_resolve_animation_player()
	_pick_clips()
	_play_idle()
	hurtbox.collision_layer = 1 << 4   # enemy_hurtbox
	hurtbox.collision_mask = 1 << 5    # vfx_damage (incoming)
	hurtbox.set_meta("zombie_owner", self)

func _instantiate_model() -> void:
	if not ResourceLoader.exists(fbx_path):
		push_warning("Zombie fbx not found: %s" % fbx_path)
		return
	var packed: Resource = load(fbx_path)
	if packed == null or not packed is PackedScene:
		return
	var instance: Node = (packed as PackedScene).instantiate()
	if instance:
		model_container.add_child(instance)

func _resolve_animation_player() -> void:
	for child in model_container.get_children():
		var found := child.find_child("AnimationPlayer", true, false)
		if found is AnimationPlayer:
			_animation_player = found
			return

func _pick_clips() -> void:
	if _animation_player == null:
		return
	var idle_candidates := ["Zombie Idle", "Idle", "Mixamo.com", "Standing Idle", "Z_Idle"]
	var walk_candidates := ["Zombie Walking", "Walking", "Walk", "Z_Walk", "Standing Walking"]
	for lib_name in _animation_player.get_animation_library_list():
		var lib: AnimationLibrary = _animation_player.get_animation_library(lib_name)
		for clip_name in lib.get_animation_list():
			var qualified: String = String(clip_name) if String(lib_name) == "" else "%s/%s" % [String(lib_name), String(clip_name)]
			var clip_str: String = String(clip_name)
			if _idle_clip == "":
				for cand in idle_candidates:
					if clip_str.findn(cand) >= 0:
						_idle_clip = qualified
						break
			if _walk_clip == "":
				for cand in walk_candidates:
					if clip_str.findn(cand) >= 0:
						_walk_clip = qualified
						break
	# Final fallback: first animation in any library.
	if _idle_clip == "":
		for lib_name in _animation_player.get_animation_library_list():
			var lib: AnimationLibrary = _animation_player.get_animation_library(lib_name)
			var list := lib.get_animation_list()
			if not list.is_empty():
				_idle_clip = String(list[0]) if String(lib_name) == "" else "%s/%s" % [String(lib_name), String(list[0])]
				break
	if _walk_clip == "":
		_walk_clip = _idle_clip

func _play_idle() -> void:
	if _animation_player and _idle_clip != "" and _animation_player.has_animation(_idle_clip):
		_animation_player.play(_idle_clip)

func _physics_process(delta: float) -> void:
	if _is_dead:
		velocity.y -= 18.0 * delta
		move_and_slide()
		return
	# Knockback decays over time.
	velocity.x = move_toward(velocity.x, 0.0, 6.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 6.0 * delta)
	velocity.y -= 18.0 * delta
	move_and_slide()
	# Flash decay.
	if _flash_time > 0.0:
		_flash_time -= delta
		_apply_flash(_flash_time / FLASH_DURATION)

func take_damage(amount: int, knock_dir: Vector3) -> void:
	if _is_dead:
		return
	hp -= amount
	_flash_time = FLASH_DURATION
	# Strong horizontal knockback + slight upward.
	var k := knock_dir
	k.y = 0.0
	velocity = k.normalized() * 6.0
	velocity.y = 2.5
	if hp <= 0:
		_die()

func _die() -> void:
	_is_dead = true
	died.emit(self)
	# Play a death animation if one is available.
	if _animation_player:
		for lib_name in _animation_player.get_animation_library_list():
			var lib: AnimationLibrary = _animation_player.get_animation_library(lib_name)
			for clip_name in lib.get_animation_list():
				var clip_str: String = String(clip_name)
				if clip_str.findn("Death") >= 0 or clip_str.findn("Dying") >= 0:
					var qualified: String = clip_str if String(lib_name) == "" else "%s/%s" % [String(lib_name), clip_str]
					_animation_player.play(qualified)
					break
	# Remove after 3 seconds.
	var t := create_tween()
	t.tween_interval(3.0)
	t.tween_callback(queue_free)

func _apply_flash(strength: float) -> void:
	# Walk every MeshInstance3D and tint via material_override modulation. We
	# create a thin StandardMaterial3D wrapper on first call so we can lerp
	# safely without nuking the FBX's source materials.
	for mi in _find_mesh_instances(model_container):
		var existing: Material = mi.material_override
		var sm: StandardMaterial3D = null
		if existing is StandardMaterial3D:
			sm = existing as StandardMaterial3D
		else:
			sm = StandardMaterial3D.new()
			sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			sm.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
			mi.material_override = sm
		sm.albedo_color = Color(1.0, 0.4, 0.4, 1.0).lerp(Color(1.0, 1.0, 1.0, 1.0), 1.0 - strength)

func _find_mesh_instances(root: Node) -> Array:
	var out: Array = []
	if root is MeshInstance3D:
		out.append(root)
	for c in root.get_children():
		out.append_array(_find_mesh_instances(c))
	return out
