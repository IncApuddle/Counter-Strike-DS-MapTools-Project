@tool
class_name CSMap
extends Node3D
## Root node of a map. Exports the code of the game (collisions, stairs,
## ladders, zone triggers, shadow triggers, bomb sites, hostages, rescue zone,
## waypoints and path matrices).
##
## Coordinates: the positions of the children in the space of this node are
## the coordinates of the game (DS). Hidden nodes are not exported (like the
## inactive objects in Unity).
##
## The order of the exported elements: number in the name (Coll0, Coll1...,
## like in Unity), then the order in the scene tree. The game uses the index
## in this order, the numbers don't need to follow each other.

## Bomb site A (CSBombZone)
@export_node_path("CSGBox3D") var bomb_zone_a: NodePath
## Bomb site B (CSBombZone)
@export_node_path("CSGBox3D") var bomb_zone_b: NodePath
## File for the exported code (empty: res://export/<name of the node>.c.txt)
@export_file("*.txt") var export_file: String = ""
@export_tool_button("Export the code", "Save") var export_action = export_code

@export_group("Path test")
## Index of the first waypoint
@export var start_waypoint: int = 0
## Index of the last waypoint
@export var final_waypoint: int = 0
@export_tool_button("Find a path", "Play") var path_action = test_path

@export_group("Exported code")
@export_multiline var collisions_code: String = ""
@export_multiline var stairs_code: String = ""
@export_multiline var ladders_code: String = ""
@export_multiline var hostages_code: String = ""
@export_multiline var triggers_code: String = ""
@export_multiline var shadows_triggers_code: String = ""
@export_multiline var zones_code: String = ""
@export_multiline var waypoints_code: String = ""
@export_multiline var matrices_code: String = ""

## Stairs connected to a collision: the collision is made smaller by this size
const STAIRS_CONNECTION_SIZE := 0.33
## Bits per int of the path matrices (positive values)
const BITS := 62

var _path: Array[Vector3] = []
var _path_lines: MeshInstance3D


func _ready() -> void:
	if Engine.is_editor_hint():
		_path_lines = CSLines.create(self)


# --- Collect the elements -----------------------------------------------

func _collect(node: Node, result: Array, check: Callable) -> void:
	for child in node.get_children():
		if child is Node3D and not (child as Node3D).visible:
			continue
		if check.call(child):
			result.append(child)
		_collect(child, result, check)


static func _number_in_name(node: Node) -> int:
	var regex := RegEx.create_from_string("\\d+")
	var found := regex.search(String(node.name))
	return int(found.get_string()) if found != null else 1 << 40


func _sorted(check: Callable) -> Array:
	var nodes := []
	_collect(self, nodes, check)
	var entries := []
	for i in nodes.size():
		entries.append([_number_in_name(nodes[i]), i, nodes[i]])
	entries.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	return entries.map(func(entry): return entry[2])


## Position in the space of the map (= coordinates of the game)
func _position(node: Node3D) -> Vector3:
	return global_transform.affine_inverse() * node.global_position


static func _f(value: float) -> String:
	var text := String.num(value, 6)
	return "0" if text == "-0" else text


# --- Stairs --------------------------------------------------------------

## 0, 1, 2 or 3 (like the Unity project, with the Z axis of the game)
func _stairs_direction(stairs: CSStairs) -> int:
	var xa := _position(stairs.get_corner("xA"))
	var za := _position(stairs.get_corner("zA"))
	if xa.z < za.z:
		return 2
	if xa.z > za.z:
		return 0
	if xa.x > za.x:
		return 1
	if xa.x < za.x:
		return 3
	return 0


# --- Export ----------------------------------------------------------------

func export_code() -> void:
	var errors: Array[String] = []

	var all_collisions := _sorted(func(n): return n is CSCollision)
	var all_stairs := _sorted(func(n): return n is CSStairs)
	var all_ladders := _sorted(func(n): return n is CSLadder)
	var all_hostages := _sorted(func(n): return n is CSHostage)
	var all_rescue_zones := _sorted(func(n): return n is CSRescueZone)
	var all_triggers := _sorted(func(n): return n is CSTrigger)
	var all_shadows := _sorted(func(n): return n is CSShadowTrigger)
	var all_points := _sorted(func(n): return n is CSPoint)

	# Stairs (and the changes of the connected collisions)
	var collision_changes := {} # collision -> [center change, size change]
	var lines: PackedStringArray = []
	var stairs_index := 0
	for stairs: CSStairs in all_stairs:
		if not stairs.has_all_corners():
			errors.append("%s: missing corners (xA, xB, zA, zB)" % stairs.get_path())
			continue
		var corners := []
		for corner_name in CSStairs.CORNERS:
			corners.append(_position(stairs.get_corner(corner_name)))
		var min_corner: Vector3 = corners[0]
		var max_corner: Vector3 = corners[0]
		for corner: Vector3 in corners:
			min_corner = min_corner.min(corner)
			max_corner = max_corner.max(corner)
		var direction := _stairs_direction(stairs)
		lines.append("CreateStairs(%s, %s, %s, %s, %s, %s, %d, %d);" % [
			_f(min_corner.x), _f(max_corner.x), _f(min_corner.z), _f(max_corner.z),
			_f(min_corner.y - stairs.start_y_offset), _f(max_corner.y - stairs.end_y_offset),
			direction, stairs_index])
		stairs_index += 1

		var connected := stairs.get_node_or_null(stairs.connected_to)
		if connected is CSCollision:
			var change: Array = collision_changes.get(connected, [Vector3.ZERO, Vector3.ZERO])
			var center_change: Vector3 = change[0]
			var size_change: Vector3 = change[1]
			var half := STAIRS_CONNECTION_SIZE / 2.0
			match direction:
				2:
					center_change.z += half
					size_change.z -= STAIRS_CONNECTION_SIZE
				0:
					center_change.z -= half
					size_change.z -= STAIRS_CONNECTION_SIZE
				1:
					center_change.x -= half
					size_change.x -= STAIRS_CONNECTION_SIZE
				3:
					center_change.x += half
					size_change.x -= STAIRS_CONNECTION_SIZE
			collision_changes[connected] = [center_change, size_change]
	stairs_code = ""
	if stairs_index > 0:
		stairs_code = "allMaps[mapToLoad].StairsCount = %d;\n" % stairs_index
		stairs_code += "allMaps[mapToLoad].AllStairs = malloc(allMaps[mapToLoad].StairsCount * sizeof(Stairs));\n"
		stairs_code += "\n".join(lines)

	# Ladders (y like the collisions: 1 lower in the game)
	lines = []
	for i in all_ladders.size():
		var ladder: CSLadder = all_ladders[i]
		var center := _position(ladder)
		var half: Vector3 = ladder.size / 2.0
		lines.append("CreateLadder(mapToLoad, %s, %s, %s, %s, %s, %s, %d, %s, %d);" % [
			_f(center.x - half.x), _f(center.x + half.x), _f(center.z - half.z), _f(center.z + half.z),
			_f(center.y - half.y - 1.0), _f(center.y + half.y - 1.0), ladder.wall_side,
			"true" if ladder.draw_ladder else "false", i])
	ladders_code = ""
	if not all_ladders.is_empty():
		ladders_code = "allMaps[mapToLoad].LaddersCount = %d;\n" % all_ladders.size()
		ladders_code += "allMaps[mapToLoad].AllLadders = malloc(allMaps[mapToLoad].LaddersCount * sizeof(Ladder));\n"
		ladders_code += "\n".join(lines)

	# Hostages (y: on the floor like the waypoints, the game puts them 0.1
	# lower like the bots) and rescue zone (y: center of the carrier, 0.9
	# above the floor of the game, which is 1 lower than in Godot)
	lines = []
	if all_hostages.size() > 2:
		errors.append("%d hostages: only 2 are used by the game (HOSTAGE_MAX)" % all_hostages.size())
	for i in mini(all_hostages.size(), 2):
		var hostage: CSHostage = all_hostages[i]
		var place := _position(hostage)
		lines.append("HostageSetSpawn(%d, %s, %s, %s, %d);" % [i, _f(place.x), _f(place.y - 0.1), _f(place.z), hostage.facing])
	if all_rescue_zones.size() > 1:
		errors.append("%d rescue zones: only the first one is used" % all_rescue_zones.size())
	if not all_rescue_zones.is_empty():
		var zone: CSRescueZone = all_rescue_zones[0]
		var zone_center := _position(zone)
		var zone_half: Vector3 = zone.size / 2.0
		lines.append("HostageSetRescueZone(%s, %s, %s, %s, %s, %s);" % [
			_f(zone_center.x - zone_half.x), _f(zone_center.x + zone_half.x),
			_f(zone_center.y - zone_half.y - 0.6), _f(zone_center.y + zone_half.y - 0.1),
			_f(zone_center.z - zone_half.z), _f(zone_center.z + zone_half.z)])
	elif not all_hostages.is_empty():
		errors.append("Hostages without rescue zone (CSRescueZone)")
	hostages_code = "\n".join(lines)

	# Collisions
	lines = []
	for i in all_collisions.size():
		var collision: CSCollision = all_collisions[i]
		var center := _position(collision)
		var size := collision.size
		if collision_changes.has(collision):
			center += collision_changes[collision][0]
			size += collision_changes[collision][1]
		lines.append("CreateWall(%s, %s, %s, %s, %s, %s, %d, %d);" % [
			_f(center.x), _f(center.y - 1.0), _f(center.z), _f(size.x), _f(size.y), _f(size.z),
			collision.zone_collision, i])
	collisions_code = ""
	if not all_collisions.is_empty():
		collisions_code = "allMaps[mapToLoad].CollisionsCount = %d;\n" % all_collisions.size()
		collisions_code += "allMaps[mapToLoad].AllWallsCollisions = malloc(allMaps[mapToLoad].CollisionsCount * sizeof(Wall));\n"
		collisions_code += "\n".join(lines)

	# Zone triggers
	lines = []
	for i in all_triggers.size():
		var trigger: CSTrigger = all_triggers[i]
		var center := _position(trigger) + trigger.final_offset
		lines.append("CalculateTriggerColBox(%s, %s, %s, %s, %d);" % [
			_f(center.x), _f(center.z), _f(trigger.size.x), _f(trigger.size.z), i])
	triggers_code = "\n".join(lines)

	# Shadow triggers
	lines = []
	for i in all_shadows.size():
		var shadow: CSShadowTrigger = all_shadows[i]
		var center := _position(shadow) + shadow.final_offset
		lines.append("CalculateShadowColBox(%s, %s, %s, %s, %s, %s, %d);" % [
			_f(center.x), _f(center.y), _f(center.z), _f(shadow.size.x), _f(shadow.size.y), _f(shadow.size.z), i])
	shadows_triggers_code = "\n".join(lines)

	# Waypoints
	var point_index := {}
	for i in all_points.size():
		point_index[all_points[i]] = i
	var adjacency := [] # Array of int indices per point
	lines = []
	if not all_points.is_empty():
		lines.append("waypointsSize = %d;" % all_points.size())
	for i in all_points.size():
		var point: CSPoint = all_points[i]
		var edge_indices: PackedInt32Array = []
		for edge_point in point.get_edge_points():
			if point_index.has(edge_point):
				edge_indices.append(point_index[edge_point])
			else:
				errors.append("%s: connected to %s (hidden or not in the map)" % [point.name, edge_point.name])
		adjacency.append(edge_indices)
		var point_position := _position(point)
		if edge_indices.is_empty():
			errors.append("%s: no connected point" % point.name)
			lines.append("int edge%d[1] = {0};" % i)
		else:
			var edge_texts: PackedStringArray = []
			for edge_index in edge_indices:
				edge_texts.append(str(edge_index))
			lines.append("int edge%d[%d] = {%s};" % [i, edge_indices.size(), ", ".join(edge_texts)])
		lines.append("CreateWaypoint(%d, %s, %s, %s, %d, edge%d);" % [i, _f(point_position.x), _f(point_position.y), _f(point_position.z), edge_indices.size(), i])
	waypoints_code = "\n".join(lines)

	# Path matrices
	matrices_code = _matrices_code(adjacency, errors)

	# Bomb sites
	zones_code = ""
	var sites := [bomb_zone_a, bomb_zone_b]
	for site_index in 2:
		if sites[site_index].is_empty():
			continue
		var site = get_node_or_null(sites[site_index])
		if not site is CSBombZone:
			errors.append("Bomb zone %s: not a CSBombZone" % ["A", "B"][site_index])
			continue
		var near: PackedStringArray = []
		for i in all_points.size():
			if all_points[i].zone == site_index:
				near.append(str(i))
		var connected = site.get_node_or_null(site.connected_point)
		var connected_index: int = point_index.get(connected, -1)
		if connected_index == -1:
			errors.append("%s: connected_point is not a waypoint of the map" % site.name)
		var center: Vector3 = _position(site)
		zones_code += "int nearWaypoints%d[%d] = {%s};\n" % [site_index, near.size(), ", ".join(near)]
		zones_code += "SetBombZone(%s, %s, %s, %s, %d, %d, %d, nearWaypoints%d); // %s\n" % [
			_f(center.x), _f(center.z), _f(site.size.x), _f(site.size.z), site_index, connected_index,
			near.size(), site_index, ["A", "B"][site_index]]
	zones_code = zones_code.strip_edges(false, true)

	_save(errors)


## Path matrices: matrix N = which waypoints can be reached in exactly N moves
## (like the Unity project). New matrices are added until every waypoint can
## be reached from every waypoint.
func _matrices_code(adjacency: Array, errors: Array[String]) -> String:
	var count := adjacency.size()
	if count == 0:
		return ""
	var chunks := (count + BITS - 1) / BITS

	var adjacency_rows := [] # rows of bits
	for row in count:
		var bits := PackedInt64Array()
		bits.resize(chunks)
		for column in adjacency[row]:
			bits[column / BITS] |= 1 << (column % BITS)
		adjacency_rows.append(bits)

	var reached := [] # all the matrices together
	for row in count:
		var bits := PackedInt64Array()
		bits.resize(chunks)
		reached.append(bits)

	var full := PackedInt64Array()
	full.resize(chunks)
	for column in count:
		full[column / BITS] |= 1 << (column % BITS)

	var text: PackedStringArray = []
	var current := adjacency_rows.duplicate(true)
	var length := 1
	while true:
		# Matrix of this length
		text.append("static const int matrix%d[%d][%d] = {" % [length, count, count])
		for row in count:
			var values: PackedStringArray = []
			for column in count:
				values.append("1" if (current[row][column / BITS] >> (column % BITS)) & 1 else "0")
			text.append("    {%s}%s" % [", ".join(values), "," if row < count - 1 else ""])
			var reached_row: PackedInt64Array = reached[row]
			var current_row: PackedInt64Array = current[row]
			for chunk in chunks:
				reached_row[chunk] |= current_row[chunk]
			reached[row] = reached_row
		text.append("};")
		text.append("copyArrayToAllMatricesLength(%d, matrix%d, %d);" % [count, length, length - 1])

		var all_reached := true
		for row in count:
			if reached[row] != full:
				all_reached = false
				break
		if all_reached:
			break
		if length >= count:
			errors.append("Some waypoints can't be reached from other waypoints (check the edges)")
			break

		# Next length: rows of current * adjacency
		var next := []
		for row in count:
			var bits := PackedInt64Array()
			bits.resize(chunks)
			var current_row: PackedInt64Array = current[row]
			for middle in count:
				if (current_row[middle / BITS] >> (middle % BITS)) & 1:
					var middle_row: PackedInt64Array = adjacency_rows[middle]
					for chunk in chunks:
						bits[chunk] |= middle_row[chunk]
			next.append(bits)
		current = next
		length += 1

	var header := "MatriceCount = %d;\n" % length
	header += "AllMatricesLength = malloc(MatriceCount * sizeof(PathLength));\n"
	header += "MatricesSize = %d;\n" % count
	return header + "\n".join(text)


func _save(errors: Array[String]) -> void:
	var sections := [
		["LoadAllCollisions()", collisions_code],
		["LoadAllStairs()", stairs_code],
		["LoadAllLadders()", ladders_code],
		["LoadAllHostages()", hostages_code],
		["CalculateAllTriggerColBoxs(): zone triggers", triggers_code],
		["CalculateAllTriggerColBoxs(): shadow triggers", shadows_triggers_code],
		["Bomb sites", zones_code],
		["CreateWaypoints()", waypoints_code],
		["createLengthMatrices()", matrices_code],
	]
	var text := "// Map: %s (exported by the Counter Strike DS Godot tools)\n" % name
	for section in sections:
		if section[1].is_empty():
			continue
		text += "\n// ---- %s ----\n%s\n" % [section[0], section[1]]
	if not errors.is_empty():
		text += "\n// ---- Problems ----\n// " + "\n// ".join(PackedStringArray(errors)) + "\n"

	var path := export_file if not export_file.is_empty() else "res://export/%s.c.txt" % name
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Can't write %s" % path)
		return
	file.store_string(text)
	file.close()
	print("Map exported: %s" % path)
	for error in errors:
		push_warning(error)
	notify_property_list_changed()


# --- Path test -------------------------------------------------------------

## Path between start_waypoint and final_waypoint, drawn in green (like the
## path search of the game: random among the shortest paths)
func test_path() -> void:
	var all_points := _sorted(func(n): return n is CSPoint)
	var count := all_points.size()
	if start_waypoint < 0 or start_waypoint >= count or final_waypoint < 0 or final_waypoint >= count:
		push_warning("Waypoint index out of range (0 to %d)" % (count - 1))
		return
	var point_index := {}
	for i in count:
		point_index[all_points[i]] = i
	var neighbours := []
	for point: CSPoint in all_points:
		var list: Array[int] = []
		for edge_point in point.get_edge_points():
			if point_index.has(edge_point):
				list.append(point_index[edge_point])
		neighbours.append(list)

	# Breadth first search (shortest path, random order of the neighbours)
	var previous := {start_waypoint: -1}
	var queue: Array[int] = [start_waypoint]
	while not queue.is_empty():
		var current: int = queue.pop_front()
		if current == final_waypoint:
			break
		var list: Array = neighbours[current].duplicate()
		list.shuffle()
		for next in list:
			if not previous.has(next):
				previous[next] = current
				queue.append(next)
	_path.clear()
	if not previous.has(final_waypoint):
		push_warning("No path between %d and %d" % [start_waypoint, final_waypoint])
	else:
		var index := final_waypoint
		var indices: Array[int] = []
		while index != -1:
			indices.push_front(index)
			index = previous[index]
		for i in indices:
			_path.append(all_points[i].global_position)
		print("Path: %s" % str(indices))
	_draw_path()


func _draw_path() -> void:
	if _path_lines == null:
		return
	var points := PackedVector3Array()
	for i in range(_path.size() - 1):
		points.append(to_local(_path[i]) + Vector3.UP * 0.05)
		points.append(to_local(_path[i + 1]) + Vector3.UP * 0.05)
	CSLines.draw(_path_lines, points, Color(0.2, 1, 0.2))
