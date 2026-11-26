@tool
class_name CSCollision
extends CSGBox3D
## Collision box of the map (CreateWall() in the game code).
##
## Position: center of the box, in the space of the CSMap node (= coordinates
## of the game). Size: size of the box. The rotation and the scale are
## ignored by the export.

## Part (zone) of the map mesh where the collision is
@export var zone_collision: int = 0
## Not used by the export (kept from the Unity project)
@export var ignore_raycast: bool = false


func _ready() -> void:
	if material == null:
		material = preload("res://cs_tools/materials/collision.tres")
