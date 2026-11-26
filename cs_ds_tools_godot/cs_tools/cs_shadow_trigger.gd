@tool
class_name CSShadowTrigger
extends CSGBox3D
## Shadow zone (CalculateShadowColBox() in the game code).

## Added to the exported position
@export var final_offset: Vector3 = Vector3.ZERO


func _ready() -> void:
	if material == null:
		material = preload("res://cs_tools/materials/shadow.tres")
