@tool
class_name CSHostage
extends Marker3D
## Place of a hostage at the start of the rounds (HostageSetSpawn() in the
## game code). Only on the hostage maps (MAP_TYPE_HOSTAGE).
##
## Put it on the floor, like a waypoint (CSPoint): the game puts the hostage
## 0.1 lower, like the bots. On a place where the bots can go: the counter-
## terrorist bots go to the nearest waypoint, then pick it up (up to 3 units
## from the waypoint). The order of the export: number in the name.

## Direction of the hostage in the game (512 = one turn)
@export_range(0, 511) var facing: int = 0

var _body: MeshInstance3D


func _ready() -> void:
	if not Engine.is_editor_hint():
		return
	# Size of a kneeling player
	_body = MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.3
	capsule.height = 1.2
	_body.mesh = capsule
	_body.position = Vector3(0, 0.6, 0)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1, 0.6, 0.1)
	_body.material_override = material
	add_child(_body, false, Node.INTERNAL_MODE_BACK)
