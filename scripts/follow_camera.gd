class_name FollowCamera
extends Camera3D

const OFFSET := Vector3(0, 18, 12)

var target: Node3D

func _process(delta: float) -> void:
	if target == null:
		return
	var wanted := target.global_position + OFFSET
	global_position = global_position.lerp(wanted, 1.0 - exp(-8.0 * delta))

func snap() -> void:
	global_position = target.global_position + OFFSET
	look_at(target.global_position)
