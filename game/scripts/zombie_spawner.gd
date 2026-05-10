class_name ZombieSpawner
extends Node3D

# Defers spawn() to next frame to avoid the "Parent node is busy setting up
# children" error documented in cell-shade-template/logs.md LOG-0009.

@export var zombie_scene: PackedScene
@export var fbx_path: String = "res://assets/zombies/Zombiegirl W Kurniawan.fbx"
@export var hp: int = 60
@export var spawn_offset: Vector3 = Vector3.ZERO

func _ready() -> void:
	call_deferred("spawn")

func spawn() -> Zombie:
	if zombie_scene == null:
		push_warning("ZombieSpawner: zombie_scene not set")
		return null
	var z: Zombie = zombie_scene.instantiate()
	z.fbx_path = fbx_path
	z.hp = hp
	var parent := get_parent()
	if parent == null:
		return null
	parent.add_child(z)
	z.global_position = global_position + spawn_offset
	return z
