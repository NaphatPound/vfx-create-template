class_name CameraRig
extends Node3D

# Third-person camera rig. The Pivot yaws on mouse X; the SpringArm pitches on
# mouse Y, clamped. Mouse mode is captured during play and released by the
# panel toggle (panel handles its own re-capture on close).

@export var mouse_sensitivity: float = 0.0035
@export var pitch_min_deg: float = -45.0
@export var pitch_max_deg: float = 30.0

var _yaw: float = 0.0
var _pitch: float = -0.15
var _spring_arm: SpringArm3D = null

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_spring_arm = $SpringArm3D
	_apply_rotation()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm: InputEventMouseMotion = event
		_yaw -= mm.relative.x * mouse_sensitivity
		_pitch -= mm.relative.y * mouse_sensitivity
		_pitch = clamp(_pitch, deg_to_rad(pitch_min_deg), deg_to_rad(pitch_max_deg))
		_apply_rotation()

func _apply_rotation() -> void:
	rotation.y = _yaw
	if _spring_arm:
		_spring_arm.rotation.x = _pitch

func get_yaw() -> float:
	return _yaw
