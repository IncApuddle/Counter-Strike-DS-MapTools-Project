@tool
class_name CSLadder
extends CSGBox3D
## Vertical ladder (CreateLadder() in the game code).
##
## The box is the space in front of the ladder where the player climbs: one
## side of the box touches the wall (wall_side), the bottom of the box is the
## floor at the bottom of the ladder, the top of the box is the floor of the
## ledge where the ladder leads. A depth of about 0.6 (from the wall) is good.
## The rotation and the scale are ignored by the export.

## Side of the box where the wall is (the player faces it when climbing)
@export_enum("+X", "-X", "+Z", "-Z") var wall_side: int = 0
## Draw a ladder in the game on the wall (off if the map mesh already has one)
@export var draw_ladder: bool = true


func _ready() -> void:
	if material == null:
		material = preload("res://cs_tools/materials/ladder.tres")
