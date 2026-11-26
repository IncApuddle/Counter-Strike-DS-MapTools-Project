@tool
class_name CSPoint
extends Marker3D
## Waypoint of the bots (CreateWaypoint() in the game code).

## Bomb site near this point: -1 none, 0 site A, 1 site B (the bots check
## these points)
@export_range(-1, 1) var zone: int = -1:
	set(value):
		zone = value
		_update_color()
## Points connected to this one (the bots can walk from this point to them)
@export var edges: Array[NodePath] = []

const COLORS := [Color(1, 1, 1), Color(1, 0.55, 0.1), Color(0.3, 0.6, 1)]

var _lines: MeshInstance3D
var _sphere: MeshInstance3D


func _ready() -> void:
	if not Engine.is_editor_hint():
		return
	_lines = CSLines.create(self)
	_sphere = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.15
	sphere.height = 0.3
	_sphere.mesh = sphere
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sphere.material_override = material
	add_child(_sphere, false, Node.INTERNAL_MODE_BACK)
	_update_color()


func _update_color() -> void:
	if _sphere != null:
		(_sphere.material_override as StandardMaterial3D).albedo_color = COLORS[clampi(zone + 1, 0, 2)]


func get_edge_points() -> Array[CSPoint]:
	var result: Array[CSPoint] = []
	for path in edges:
		var node := get_node_or_null(path)
		if node is CSPoint:
			result.append(node)
	return result


func _process(_delta: float) -> void:
	if not Engine.is_editor_hint() or _lines == null:
		return
	var points := PackedVector3Array()
	for point in get_edge_points():
		points.append(Vector3.ZERO)
		points.append(to_local(point.global_position))
	CSLines.draw(_lines, points, Color(1, 1, 1, 0.8))
