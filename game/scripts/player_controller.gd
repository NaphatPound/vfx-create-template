extends CharacterBody3D

# Player controller — extended from the starter template:
#  - WASD/Space/Shift movement (unchanged)
#  - LMB attack triggers the existing combat_manager hitbox window, but the
#    open-window callback NOW fires a VFX preset instead of dealing melee damage
#  - Number keys 1..6 select active preset (and immediately fire if panel closed)
#  - F1 toggles the VFXParamPanel HUD; while open, mouse is freed and movement
#    is suspended

const SPEED_WALK := 3.0
const SPEED_RUN := 6.0
const JUMP_VELOCITY := 5.5
const GRAVITY := 18.0
const MOVEMENT_EPSILON := 0.05
const TURN_RATE := 12.0
const MAX_HP := 100.0

@onready var data_loader: Node = $DataLoader
@onready var combat_manager: Node = $CombatManager
@onready var model_container: Node3D = $ModelContainer
@onready var camera_pivot: Node3D = $CameraPivot

var is_attacking: bool = false
var _was_on_floor: bool = true
var hp: float = MAX_HP

var current_preset_id: String = "fire"

func _ready() -> void:
	if combat_manager and combat_manager.has_signal("cast_window_opened"):
		combat_manager.cast_window_opened.connect(_on_cast_window_opened)
	_emit_preset_changed()

func _emit_preset_changed() -> void:
	if VFXFactory:
		VFXFactory.preset_changed.emit(current_preset_id)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_panel"):
		var panel := get_tree().current_scene.find_child("VFXParamPanel", true, false)
		if panel and panel.has_method("toggle"):
			panel.toggle()
		return
	if _is_panel_open():
		return
	for i in range(1, 10):
		var act := "cast_%d" % i
		if event.is_action_pressed(act):
			var ids: Array = VFXFactory.get_preset_ids() if VFXFactory else []
			if i - 1 < ids.size():
				current_preset_id = String(ids[i - 1])
				_emit_preset_changed()
				_fire_cast()
			return

func _is_panel_open() -> bool:
	var panel := get_tree().current_scene.find_child("VFXParamPanel", true, false)
	if panel is CanvasLayer:
		return (panel as CanvasLayer).visible
	return false

func _fire_cast() -> void:
	if is_attacking:
		return
	var attack_anim: String = data_loader.get_animation_for_role("attack_1")
	if attack_anim == "":
		var xform := global_transform.translated(Vector3(0, 1.0, -0.5))
		if VFXFactory:
			VFXFactory.spawn(current_preset_id, xform, get_tree().current_scene)
		return
	is_attacking = true
	combat_manager.start_attack(attack_anim)

func _on_cast_window_opened(bone_xform: Transform3D) -> void:
	# Use the bone's world position but the model_container's facing as the
	# forward direction. Mixamo models face +Z natively, so xform.basis.z is
	# "where the player is looking" — which is what shard projectiles need.
	var fwd_basis: Basis = model_container.global_transform.basis
	var cast_xform := Transform3D(fwd_basis, bone_xform.origin)
	if VFXFactory:
		VFXFactory.spawn(current_preset_id, cast_xform, get_tree().current_scene)

func _physics_process(delta: float) -> void:
	if _is_panel_open():
		velocity.x = 0
		velocity.z = 0
		velocity.y -= GRAVITY * delta
		move_and_slide()
		return
	var pre_on_floor := is_on_floor()
	if not pre_on_floor:
		velocity.y -= GRAVITY * delta

	var jumped := false
	if Input.is_action_just_pressed("jump") and pre_on_floor:
		velocity.y = JUMP_VELOCITY
		jumped = true

	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var cam_yaw: float = 0.0
	if camera_pivot:
		cam_yaw = camera_pivot.rotation.y
	var local_dir := Vector3(input_dir.x, 0, input_dir.y)
	var direction := Basis(Vector3.UP, cam_yaw) * local_dir
	direction = direction.normalized() if direction.length() > 0 else Vector3.ZERO

	var is_running := Input.is_action_pressed("run")
	var speed := SPEED_RUN if is_running else SPEED_WALK

	if direction != Vector3.ZERO:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
		var target_yaw := atan2(direction.x, direction.z)
		model_container.rotation.y = lerp_angle(model_container.rotation.y, target_yaw, TURN_RATE * delta)
	else:
		velocity.x = move_toward(velocity.x, 0, speed)
		velocity.z = move_toward(velocity.z, 0, speed)

	if Input.is_action_just_pressed("attack") and not is_attacking:
		_fire_cast()

	move_and_slide()
	var post_on_floor := is_on_floor()
	_update_animation_state(post_on_floor, direction, is_running, jumped)
	_was_on_floor = post_on_floor

func _update_animation_state(on_floor: bool, direction: Vector3, is_running: bool, jumped: bool) -> void:
	if is_attacking:
		return
	if not on_floor:
		if jumped or not _was_on_floor:
			data_loader.play_role("jump")
		return
	var planar_speed := Vector2(velocity.x, velocity.z).length()
	var moving := direction.length() > 0.0 and planar_speed > MOVEMENT_EPSILON
	if moving:
		var role := "run" if is_running else "walk"
		if not data_loader.play_role(role):
			var fallback := "walk" if role == "run" else "run"
			if not data_loader.play_role(fallback):
				data_loader.play_role("idle")
	else:
		data_loader.play_role("idle")

func take_damage(amount: int, _knock: Vector3) -> void:
	hp = max(0.0, hp - float(amount))
	var hud := get_tree().current_scene.find_child("HUD", true, false)
	if hud and hud.has_method("set_hp"):
		hud.set_hp(hp, MAX_HP)
