extends Node

# Repurposed from the starter template's melee hitbox manager:
#  - Still attaches an Area3D to the configured bone during the attack window
#    (so we can read its global_transform when emitting cast_window_opened).
#  - Does NOT deal melee damage to bodies overlapping the hitbox — VFX presets
#    spawn their own damage volumes. We only emit the window-open event.

signal cast_window_opened(bone_xform: Transform3D)

@onready var data_loader: Node = get_parent().get_node("DataLoader")

var hitbox_area: Area3D
var hitbox_shape: CollisionShape3D
var current_hitbox: Dictionary = {}
var attack_timer: float = 0.0
var attack_active: bool = false
var bone_attach: BoneAttachment3D = null
var _emitted_for_attack: bool = false

func _ready() -> void:
	hitbox_area = Area3D.new()
	hitbox_area.monitoring = false
	hitbox_area.monitorable = false
	hitbox_shape = CollisionShape3D.new()
	hitbox_shape.shape = BoxShape3D.new()
	hitbox_area.add_child(hitbox_shape)
	add_child(hitbox_area)

func start_attack(animation_name: String) -> void:
	current_hitbox = {}
	for hb in data_loader.get_hitboxes():
		if hb.get("animation_name", "") == animation_name:
			current_hitbox = hb
			break
	var anim_player: AnimationPlayer = data_loader.get_animation_player()
	if current_hitbox.is_empty():
		if anim_player and anim_player.has_animation(animation_name):
			anim_player.play(animation_name)
			anim_player.animation_finished.connect(_on_no_hitbox_anim_finished, CONNECT_ONE_SHOT)
			var parent_node := get_parent() as Node3D
			if parent_node:
				cast_window_opened.emit(parent_node.global_transform.translated(Vector3(0, 1.0, -0.5)))
		else:
			get_parent().is_attacking = false
		return
	_apply_hitbox_shape(current_hitbox)
	_attach_to_bone(current_hitbox.get("bone_attachment", ""))
	attack_timer = 0.0
	attack_active = true
	_emitted_for_attack = false
	if anim_player and anim_player.has_animation(animation_name):
		anim_player.play(animation_name)

func _on_no_hitbox_anim_finished(_anim_name: StringName) -> void:
	get_parent().is_attacking = false

func _apply_hitbox_shape(hb: Dictionary) -> void:
	var extents: Dictionary = hb.get("hitbox_data", {}).get("box_extents", {"x":0.3,"y":0.3,"z":0.3})
	var offset: Dictionary = hb.get("hitbox_data", {}).get("box_offset", {"x":0.0,"y":0.0,"z":0.0})
	(hitbox_shape.shape as BoxShape3D).size = Vector3(extents.x * 2.0, extents.y * 2.0, extents.z * 2.0)
	hitbox_shape.position = Vector3(offset.x, offset.y, offset.z)

func _attach_to_bone(bone_name: String) -> void:
	if bone_name == "":
		return
	var skeleton: Skeleton3D = _find_skeleton(get_parent())
	if skeleton == null:
		return
	var idx := skeleton.find_bone(bone_name)
	if idx < 0:
		return
	if hitbox_area.get_parent() != null:
		hitbox_area.get_parent().remove_child(hitbox_area)
	if bone_attach != null and is_instance_valid(bone_attach):
		bone_attach.queue_free()
	bone_attach = BoneAttachment3D.new()
	bone_attach.bone_name = bone_name
	skeleton.add_child(bone_attach)
	bone_attach.add_child(hitbox_area)

func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var found := _find_skeleton(c)
		if found:
			return found
	return null

func _process(delta: float) -> void:
	if not attack_active:
		return
	attack_timer += delta
	var hd: Dictionary = current_hitbox.get("hitbox_data", {})
	var start_t: float = hd.get("start_time_sec", 0.0)
	var end_t: float = hd.get("end_time_sec", 0.0)
	if attack_timer >= start_t and not _emitted_for_attack:
		_emitted_for_attack = true
		var emit_xform: Transform3D
		if bone_attach != null and is_instance_valid(bone_attach):
			emit_xform = bone_attach.global_transform
		else:
			var parent_node := get_parent() as Node3D
			emit_xform = parent_node.global_transform.translated(Vector3(0, 1.0, -0.5)) if parent_node else Transform3D.IDENTITY
		cast_window_opened.emit(emit_xform)
	if attack_timer > end_t + 0.5:
		attack_active = false
		hitbox_area.monitoring = false
		get_parent().is_attacking = false
