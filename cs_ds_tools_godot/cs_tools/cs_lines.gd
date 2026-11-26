@tool
class_name CSLines
extends RefCounted
## Helper: lines drawn in the editor (an internal MeshInstance3D, not saved in
## the scene).

static var _material: StandardMaterial3D


static func create(parent: Node3D) -> MeshInstance3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.vertex_color_use_as_albedo = true
		_material.no_depth_test = true
	var instance := MeshInstance3D.new()
	instance.mesh = ImmediateMesh.new()
	instance.material_override = _material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance, false, Node.INTERNAL_MODE_BACK)
	return instance


## points: pairs of points (local space of the parent), one color
static func draw(instance: MeshInstance3D, points: PackedVector3Array, color: Color) -> void:
	var mesh := instance.mesh as ImmediateMesh
	mesh.clear_surfaces()
	if points.size() < 2:
		return
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	mesh.surface_set_color(color)
	for point in points:
		mesh.surface_add_vertex(point)
	mesh.surface_end()
