@tool
class_name CSBombZone
extends CSGBox3D
## Bomb site (SetBombZone() in the game code). Set it in bomb_zone_a or
## bomb_zone_b of the CSMap node. Only X and Z are exported.

## Waypoint (CSPoint) in the bomb site
@export_node_path("Marker3D") var connected_point: NodePath


func _ready() -> void:
	if material == null:
		material = preload("res://cs_tools/materials/bomb.tres")
