@tool
class_name CSTrigger
extends CSGBox3D
## Zone trigger for the occlusion culling (CalculateTriggerColBox() in the
## game code). Only X and Z are exported.

## Added to the exported position
@export var final_offset: Vector3 = Vector3.ZERO


func _ready() -> void:
	if material == null:
		material = preload("res://cs_tools/materials/trigger.tres")
