@tool
class_name CSStairs
extends Node3D
## Stairs or ramp (CreateStairs() in the game code).
##
## Needs 4 children (Marker3D): xA and xB at the bottom, zA and zB at the top:
##        xA--------zA
## bottom  |         |  top
##        xB--------zB
## xA must be in front of zA and xB in front of zB.

## Subtracted from the lowest height
@export var start_y_offset: float = 0.0
## Subtracted from the highest height
@export var end_y_offset: float = 0.0
## Collision at the top of the stairs if it blocks the player: the export makes
## it 0.33 smaller on the side of the stairs
@export_node_path("CSGBox3D") var connected_to: NodePath
@export_tool_button("Create the corners", "Add") var create_corners_action = create_corners

const CORNERS := ["xA", "xB", "zA", "zB"]

var _lines: MeshInstance3D


func _ready() -> void:
	if Engine.is_editor_hint():
		_lines = CSLines.create(self)


## Missing corners (xA, xB, zA, zB) with a default position
func create_corners() -> void:
	var defaults := {"xA": Vector3(-0.5, 0, -1), "xB": Vector3(0.5, 0, -1), "zA": Vector3(-0.5, 1, 1), "zB": Vector3(0.5, 1, 1)}
	var root := get_tree().edited_scene_root if Engine.is_editor_hint() else owner
	for corner_name in CORNERS:
		if has_node(corner_name):
			continue
		var marker := Marker3D.new()
		marker.name = corner_name
		marker.position = defaults[corner_name]
		add_child(marker)
		marker.owner = root


func get_corner(corner_name: String) -> Node3D:
	return get_node_or_null(corner_name) as Node3D


func has_all_corners() -> bool:
	for corner_name in CORNERS:
		if get_corner(corner_name) == null:
			return false
	return true


func _process(_delta: float) -> void:
	if not Engine.is_editor_hint() or _lines == null:
		return
	if not has_all_corners():
		CSLines.draw(_lines, PackedVector3Array(), Color.RED)
		return
	var xa := to_local(get_corner("xA").global_position)
	var xb := to_local(get_corner("xB").global_position)
	var za := to_local(get_corner("zA").global_position)
	var zb := to_local(get_corner("zB").global_position)
	CSLines.draw(_lines, PackedVector3Array([xa, za, xb, zb, xa, xb, za, zb]), Color(1, 0.2, 0.2))
