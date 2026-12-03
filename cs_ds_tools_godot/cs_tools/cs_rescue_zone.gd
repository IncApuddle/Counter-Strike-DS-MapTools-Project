@tool
class_name CSRescueZone
extends CSGBox3D
## Rescue zone of a hostage map (HostageSetRescueZone() in the game code): a
## counter-terrorist carrying a hostage into this box wins the round.
##
## The bottom of the box on the floor (or a bit lower), the top at least 2
## higher. Put a waypoint (CSPoint) inside: the bots carry the hostages to the
## waypoint nearest to the center of the box. One zone per map.
## The rotation and the scale are ignored by the export.


func _ready() -> void:
	if material == null:
		material = preload("res://cs_tools/materials/rescue.tres")
