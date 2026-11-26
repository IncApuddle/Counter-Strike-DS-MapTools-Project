#!/usr/bin/env python3
"""Convert the map scenes of the Unity project (Counter Strike DS Tools) into
Godot 4.6 scenes for the Godot tools (res://cs_tools).

    python3 tools/unity_to_godot.py "<Unity project>/Assets" "<Godot project>"

For each scene of Assets/Scenes/Maps:
  - collisions, stairs (with xA/xB/zA/zB), zone triggers, shadow triggers,
    bomb sites and waypoints (with their connections) become CSCollision,
    CSStairs, CSTrigger, CSShadowTrigger, CSBombZone and CSPoint nodes;
  - the map models (.fbx of Assets/Maps) are copied into <Godot>/maps and
    placed in the "Models" node (models missing in the Unity project are
    listed in the console);
  - the scene is written to <Godot>/scenes/maps/<name>.tscn.

Coordinates: the positions in the Godot scene are the coordinates of the game
(x, y, -z of Unity), so the exported code is the same as with Unity.
Only the Python standard library is needed.
"""
import math
import os
import re
import shutil
import struct
import sys
import zlib

SCRIPTS = {
    "e993329b9bcc78e43805f0531dde4bb8": "Collision",
    "c447777faf5cc8c46920cc9d44b4bbba": "Stairs",
    "68f1f55581180e64b98af82e1df58274": "Trigger",
    "40e654642d5a1cb4ea1c24bf15f9c591": "ShadowTrigger",
    "be133da60b05c7b41a0293c9a684eea3": "BombTrigger",
    "f16c2aabea157bf4889f59faf2d43396": "Point",
    "a60deb15bdc445d4eb54d09bac2f92db": "Exporter",
}
GROUPS = [
    ("Collision", "Collisions"),
    ("Stairs", "Stairs"),
    ("Trigger", "ZoneTriggers"),
    ("ShadowTrigger", "ShadowTriggers"),
    ("BombTrigger", "BombZones"),
    ("Point", "Waypoints"),
]
GODOT_SCRIPTS = {
    "Map": "res://cs_tools/cs_map.gd",
    "Collision": "res://cs_tools/cs_collision.gd",
    "Stairs": "res://cs_tools/cs_stairs.gd",
    "Trigger": "res://cs_tools/cs_trigger.gd",
    "ShadowTrigger": "res://cs_tools/cs_shadow_trigger.gd",
    "BombTrigger": "res://cs_tools/cs_bomb_zone.gd",
    "Point": "res://cs_tools/cs_point.gd",
}


# --- Small 4x4 matrices (lists) ---------------------------------------------

def mat_mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


def mat_diag(x, y, z):
    return [[x, 0, 0, 0], [0, y, 0, 0], [0, 0, z, 0], [0, 0, 0, 1]]


def mat_trs(p, q, s):
    x, y, z, w = q
    r = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
         [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
         [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
    m = [[r[i][j] * s[j] for j in range(3)] + [p[i]] for i in range(3)]
    return m + [[0, 0, 0, 1]]


def mat_inverse(m):
    # General 4x4 inverse (Gauss-Jordan)
    a = [row[:] + [1.0 if i == j else 0.0 for j in range(4)] for i, row in enumerate(m)]
    for col in range(4):
        pivot = max(range(col, 4), key=lambda r: abs(a[r][col]))
        a[col], a[pivot] = a[pivot], a[col]
        value = a[col][col]
        a[col] = [v / value for v in a[col]]
        for r in range(4):
            if r != col:
                factor = a[r][col]
                a[r] = [v - factor * pv for v, pv in zip(a[r], a[col])]
    return [row[4:] for row in a]


def euler_xyz(deg):
    # FBX default rotation order (eEulerXYZ): R = Rz * Ry * Rx
    rx, ry, rz = (math.radians(v) for v in deg)
    cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
    mx = [[1, 0, 0, 0], [0, cx, -sx, 0], [0, sx, cx, 0], [0, 0, 0, 1]]
    my = [[cy, 0, sy, 0], [0, 1, 0, 0], [-sy, 0, cy, 0], [0, 0, 0, 1]]
    mz = [[cz, -sz, 0, 0], [sz, cz, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]]
    return mat_mul(mz, mat_mul(my, mx))


MIRROR_Z = mat_diag(1, 1, -1)  # Unity -> game coordinates (= Godot scene)
MIRROR_X = mat_diag(-1, 1, 1)  # Unity flips X when it imports an FBX


# --- FBX (binary): Lcl transform of the first model ---------------------------

def fbx_model_transform(path):
    data = open(path, "rb").read()
    if not data.startswith(b"Kaydara FBX Binary"):
        return None
    version = struct.unpack_from("<I", data, 23)[0]
    big = version >= 7500
    result = {}

    def read_node(offset, inside_model):
        if big:
            end, count, _ = struct.unpack_from("<QQQ", data, offset)
            offset += 24
        else:
            end, count, _ = struct.unpack_from("<III", data, offset)
            offset += 12
        name_length = data[offset]
        name = data[offset + 1:offset + 1 + name_length].decode("latin-1")
        offset += 1 + name_length
        if end == 0:
            return None, offset
        props = []
        for _ in range(count):
            kind = chr(data[offset])
            offset += 1
            if kind in "YCILFD":
                fmt = {"Y": "<h", "C": "<?", "I": "<i", "L": "<q", "F": "<f", "D": "<d"}[kind]
                props.append(struct.unpack_from(fmt, data, offset)[0])
                offset += struct.calcsize(fmt)
            elif kind in "fdlib":
                _, _, length = struct.unpack_from("<III", data, offset)
                offset += 12 + length
                props.append(None)
            elif kind in "SR":
                length = struct.unpack_from("<I", data, offset)[0]
                props.append(data[offset + 4:offset + 4 + length])
                offset += 4 + length
        is_model = name == "Model"
        if inside_model and name == "P" and props and props[0] in (b"Lcl Translation", b"Lcl Rotation", b"Lcl Scaling"):
            result.setdefault(props[0], props[-3:])
        while offset < end:
            child, offset = read_node(offset, inside_model or is_model)
            if child is None:
                break
        if is_model and result:
            raise StopIteration
        return name, end

    offset = 27
    try:
        while offset < len(data) - 200:
            node, offset = read_node(offset, False)
            if node is None:
                break
    except StopIteration:
        pass
    t = result.get(b"Lcl Translation", [0, 0, 0])
    r = result.get(b"Lcl Rotation", [0, 0, 0])
    s = result.get(b"Lcl Scaling", [1, 1, 1])
    return t, r, s


# --- Unity scene ---------------------------------------------------------------

def parse_scene(path):
    text = open(path, encoding="utf-8").read()
    objects = {}
    for document in re.split(r"^--- ", text, flags=re.M)[1:]:
        head, _, body = document.partition("\n")
        match = re.match(r"!u!(\d+) &(-?\d+)( stripped)?", head)
        objects[int(match.group(2))] = {"type": int(match.group(1)), "body": body, "stripped": bool(match.group(3))}
    return objects


def field(body, key, default=None):
    match = re.search(r"^\s*" + re.escape(key) + r": ([^\n]*)$", body, re.M)
    return match.group(1).strip() if match else default


def vector(body, key, default=None):
    match = re.search(re.escape(key) + r": \{x: ([^,]+), y: ([^,]+), z: ([^,}]+)(?:, w: ([^}]+))?\}", body)
    if not match:
        return default
    return [float(v) for v in match.groups() if v is not None]


def reference(body, key):
    match = re.search(re.escape(key) + r": \{fileID: (-?\d+)", body)
    return int(match.group(1)) if match else 0


def reference_list(body, key):
    match = re.search(r"^(\s*)" + re.escape(key) + r":\s*\n((?:\1- \{fileID: -?\d+[^\n]*\n)*)", body, re.M)
    if not match:
        return []
    return [int(v) for v in re.findall(r"fileID: (-?\d+)", match.group(2))]


class Scene:
    def __init__(self, path, assets):
        self.objects = parse_scene(path)
        self.assets = assets
        self.transforms = {}
        self.game_objects = {}
        for key, obj in self.objects.items():
            body = obj["body"]
            if obj["type"] == 4 and not obj["stripped"]:
                self.transforms[key] = {
                    "p": vector(body, "m_LocalPosition", [0, 0, 0]),
                    "r": vector(body, "m_LocalRotation", [0, 0, 0, 1]),
                    "s": vector(body, "m_LocalScale", [1, 1, 1]),
                    "parent": reference(body, "m_Father"),
                    "children": reference_list(body, "m_Children"),
                    "go": reference(body, "m_GameObject"),
                }
            elif obj["type"] == 1 and not obj["stripped"]:
                self.game_objects[key] = {
                    "name": field(body, "m_Name", ""),
                    "active": field(body, "m_IsActive", "1") == "1",
                    "components": [int(v) for v in re.findall(r"component: \{fileID: (-?\d+)", body)],
                }
        self.go_transform = {t["go"]: key for key, t in self.transforms.items()}
        self.inactive_transforms = set()
        for key, t in self.transforms.items():
            go = self.game_objects.get(t["go"])
            if go is not None and not go["active"]:
                self.inactive_transforms.add(key)

    def world(self, transform_key):
        t = self.transforms.get(transform_key)
        if t is None:
            return mat_diag(1, 1, 1)
        local = mat_trs(t["p"], t["r"], t["s"])
        return mat_mul(self.world(t["parent"]), local) if t["parent"] else local

    def is_active(self, transform_key):
        while transform_key:
            if transform_key in self.inactive_transforms:
                return False
            transform_key = self.transforms.get(transform_key, {}).get("parent", 0)
        return True

    def position(self, go_key):
        w = self.world(self.go_transform[go_key])
        return [w[0][3], w[1][3], w[2][3]]

    def component(self, go_key, unity_type):
        for key in self.game_objects[go_key]["components"]:
            obj = self.objects.get(key)
            if obj and obj["type"] == unity_type:
                return obj["body"]
        return None


def to_game(p):
    return [p[0], p[1], -p[2]]


def fmt(value):
    if abs(value) < 1e-7:
        return "0"
    text = repr(round(float(value), 7))
    return text[:-2] if text.endswith(".0") else text


def fmt_vec(v):
    return "Vector3(%s)" % ", ".join(fmt(x) for x in v)


def fmt_transform(m):
    # Godot: Transform3D(basis x axis, basis y axis, basis z axis, origin)
    basis = [m[i][j] for j in range(3) for i in range(3)]
    origin = [m[0][3], m[1][3], m[2][3]]
    return "Transform3D(%s)" % ", ".join(fmt(v) for v in basis + origin)


def node_name(name, used):
    name = re.sub(r'[.:@/"%]', "_", name).strip() or "Node"
    final = name
    index = 2
    while final in used:
        final = "%s_%d" % (name, index)
        index += 1
    used.add(final)
    return final


# --- Conversion ------------------------------------------------------------------

def convert(scene_path, assets, godot_root, fbx_by_guid):
    scene_name = os.path.splitext(os.path.basename(scene_path))[0]
    scene = Scene(scene_path, assets)
    warnings = []

    # MonoBehaviours of the tools
    behaviours = {}  # behaviour key -> (kind, go key, body)
    for key, obj in scene.objects.items():
        if obj["type"] != 114 or obj["stripped"]:
            continue
        match = re.search(r"m_Script: \{fileID: \d+, guid: (\w+)", obj["body"])
        kind = SCRIPTS.get(match.group(1)) if match else None
        if kind is None:
            continue
        go_key = reference(obj["body"], "m_GameObject")
        transform_key = scene.go_transform.get(go_key)
        if transform_key is None or not scene.is_active(transform_key):
            continue
        behaviours[key] = (kind, go_key, obj["body"])

    # Node names and paths
    used = {group: set() for _, group in GROUPS}
    names = {}  # behaviour key -> (group, name)
    group_of = dict(GROUPS)
    for key, (kind, go_key, _) in sorted(behaviours.items(), key=lambda item: item[0]):
        if kind == "Exporter":
            continue
        group = group_of[kind]
        names[key] = (group, node_name(scene.game_objects[go_key]["name"], used[group]))

    def path_from_node(target_key, levels=2):
        if target_key not in names:
            return None
        group, name = names[target_key]
        return "../" * levels + "%s/%s" % (group, name)

    ext = []  # (type, path, id)

    def ext_id(kind, path):
        for t, p, i in ext:
            if p == path:
                return i
        new_id = "%d_%s" % (len(ext) + 1, re.sub(r"\W", "", os.path.basename(path))[:12])
        ext.append((kind, path, new_id))
        return new_id

    for script in GODOT_SCRIPTS.values():
        ext_id("Script", script)

    lines = []
    lines.append('[node name="%s" type="Node3D"]' % node_name(scene_name, set()))
    lines.append('script = ExtResource("%s")' % ext_id("Script", GODOT_SCRIPTS["Map"]))
    for key, (kind, go_key, body) in behaviours.items():
        if kind == "Exporter":
            for field_name, godot_name in (("AZone", "bomb_zone_a"), ("BZone", "bomb_zone_b")):
                path = path_from_node(reference(body, field_name), 0)
                if path:
                    lines.append('%s = NodePath("%s")' % (godot_name, path.rstrip("/")))
    lines.append("")

    # Models
    lines.append('[node name="Models" type="Node3D" parent="."]')
    lines.append("")
    used_models = set()
    missing = set()

    def add_model(guid, name, world_unity):
        fbx = fbx_by_guid.get(guid)
        if fbx is None:
            missing.add(guid)
            return
        relative = os.path.relpath(fbx, os.path.join(assets, "Maps")).replace(os.sep, "/")
        res_path = "res://maps/" + relative
        lcl = fbx_model_transform(fbx)
        if lcl is None:
            warnings.append("%s: not a binary FBX, model not placed" % relative)
            return
        t, r, s = lcl
        # Godot: 0.01 (centimeters of the FBX) * Lcl transform of the model.
        # Unity: world * flip X * 0.01. Transform of the Godot instance:
        # game space = mirror Z * Unity world
        godot_import = mat_mul(mat_diag(0.01, 0.01, 0.01), mat_mul(mat_trs(t, [0, 0, 0, 1], [1, 1, 1]), mat_mul(euler_xyz(r), mat_diag(*s))))
        unity = mat_mul(MIRROR_Z, mat_mul(world_unity, mat_mul(MIRROR_X, mat_diag(0.01, 0.01, 0.01))))
        transform = mat_mul(unity, mat_inverse(godot_import))
        resource = ext_id("PackedScene", res_path)
        lines.append('[node name="%s" parent="Models" instance=ExtResource("%s")]' % (node_name(name, used_models), resource))
        lines.append("transform = %s" % fmt_transform(transform))
        lines.append("")
        os.makedirs(os.path.dirname(os.path.join(godot_root, "maps", relative)), exist_ok=True)
        shutil.copy2(fbx, os.path.join(godot_root, "maps", relative))

    for key, obj in scene.objects.items():
        body = obj["body"]
        if obj["type"] == 1001:
            guid = re.search(r"m_SourcePrefab: \{fileID: \d+, guid: (\w+)", body)
            parent = reference(body, "m_TransformParent")
            if guid is None or (parent and not scene.is_active(parent)):
                continue
            mods = {}
            for path, value in re.findall(r"propertyPath: (\S+)\n\s+value: ([^\n]*)", body):
                mods[path] = value.strip()
            if mods.get("m_IsActive") == "0":
                continue
            fbx = fbx_by_guid.get(guid.group(1))
            default_scale = [1, 1, 1]
            if fbx:
                lcl = fbx_model_transform(fbx)
                if lcl:
                    default_scale = list(lcl[2])

            def number(name, default):
                try:
                    return float(mods.get(name, default))
                except ValueError:
                    return default
            p = [number("m_LocalPosition." + a, 0.0) for a in "xyz"]
            q = [number("m_LocalRotation." + a, 0.0) for a in "xyz"] + [number("m_LocalRotation.w", 1.0)]
            s = [number("m_LocalScale." + a, default_scale[i]) for i, a in enumerate("xyz")]
            world = mat_mul(scene.world(parent), mat_trs(p, q, s)) if parent else mat_trs(p, q, s)
            add_model(guid.group(1), mods.get("m_Name", "Model"), world)
        elif obj["type"] == 33 and not obj["stripped"]:
            go_key = reference(body, "m_GameObject")
            transform_key = scene.go_transform.get(go_key)
            match = re.search(r"m_Mesh: \{fileID: -?\d+, guid: (\w+)", body)
            if transform_key is None or match is None or not scene.is_active(transform_key):
                continue
            add_model(match.group(1), scene.game_objects[go_key]["name"], scene.world(transform_key))

    if missing:
        warnings.append("%d model(s) of the scene are not in the Unity project (guid %s)" % (len(missing), ", ".join(sorted(missing))))

    # Groups and tool nodes
    for kind, group in GROUPS:
        lines.append('[node name="%s" type="Node3D" parent="."]' % group)
        lines.append("")
        for key, (behaviour_kind, go_key, body) in behaviours.items():
            if behaviour_kind != kind:
                continue
            _, name = names[key]
            box = scene.component(go_key, 65)
            center = vector(box, "m_Center", [0, 0, 0]) if box else [0, 0, 0]
            size = vector(box, "m_Size", [1, 1, 1]) if box else [1, 1, 1]
            world = scene.position(go_key)
            script = ext_id("Script", GODOT_SCRIPTS[kind])

            if kind in ("Collision", "Trigger", "ShadowTrigger", "BombTrigger"):
                position = to_game([world[i] + center[i] for i in range(3)])
                lines.append('[node name="%s" type="CSGBox3D" parent="%s"]' % (name, group))
                lines.append("transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, %s)" % ", ".join(fmt(v) for v in position))
                lines.append("size = %s" % fmt_vec(size))
                lines.append('script = ExtResource("%s")' % script)
                if kind == "Collision":
                    lines.append("zone_collision = %s" % field(body, "ZoneCollision", "0"))
                    if field(body, "ignoreRaycast", "0") == "1":
                        lines.append("ignore_raycast = true")
                elif kind in ("Trigger", "ShadowTrigger"):
                    offset = vector(body, "FinalOffset", [0, 0, 0])
                    if any(offset):
                        lines.append("final_offset = %s" % fmt_vec(to_game(offset)))
                else:
                    path = path_from_node(reference(body, "connectedPoint"))
                    if path:
                        lines.append('connected_point = NodePath("%s")' % path)
            elif kind == "Point":
                lines.append('[node name="%s" type="Marker3D" parent="%s"]' % (name, group))
                lines.append("transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, %s)" % ", ".join(fmt(v) for v in to_game(world)))
                lines.append('script = ExtResource("%s")' % script)
                lines.append("zone = %s" % field(body, "zone", "0"))
                edges = [path_from_node(edge) for edge in reference_list(body, "Edge")]
                lost = edges.count(None)
                if lost:
                    warnings.append("%s: %d connection(s) to an inactive or unknown point removed" % (name, lost))
                edges = [e for e in edges if e]
                if edges:
                    lines.append("edges = Array[NodePath]([%s])" % ", ".join('NodePath("%s")' % e for e in edges))
            elif kind == "Stairs":
                position = to_game(world)
                lines.append('[node name="%s" type="Node3D" parent="%s"]' % (name, group))
                lines.append("transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, %s)" % ", ".join(fmt(v) for v in position))
                lines.append('script = ExtResource("%s")' % script)
                for field_name, godot_name in (("StartYOffset", "start_y_offset"), ("EndYOffset", "end_y_offset")):
                    value = float(field(body, field_name, "0"))
                    if value:
                        lines.append("%s = %s" % (godot_name, fmt(value)))
                path = path_from_node(reference(body, "ConnectedTo"))
                if path:
                    lines.append('connected_to = NodePath("%s")' % path)
                lines.append("")
                # Corners: children of the stairs
                corners = {}
                for child in scene.transforms[scene.go_transform[go_key]]["children"]:
                    child_go = scene.transforms.get(child, {}).get("go")
                    child_name = scene.game_objects.get(child_go, {}).get("name")
                    if child_name in ("xA", "xB", "zA", "zB"):
                        corners[child_name] = to_game(scene.position(child_go))
                for corner in ("xA", "xB", "zA", "zB"):
                    if corner not in corners:
                        warnings.append("%s: corner %s missing" % (name, corner))
                        continue
                    local = [corners[corner][i] - position[i] for i in range(3)]
                    lines.append('[node name="%s" type="Marker3D" parent="%s/%s"]' % (corner, group, name))
                    lines.append("transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, %s)" % ", ".join(fmt(v) for v in local))
                    lines.append("")
                continue
            lines.append("")

    header = ["[gd_scene format=3]", ""]
    for kind, path, resource_id in ext:
        header.append('[ext_resource type="%s" path="%s" id="%s"]' % (kind, path, resource_id))
    header.append("")
    output = os.path.join(godot_root, "scenes", "maps", scene_name + ".tscn")
    os.makedirs(os.path.dirname(output), exist_ok=True)
    with open(output, "w", encoding="utf-8") as f:
        f.write("\n".join(header + lines))

    counts = {kind: sum(1 for k, v in behaviours.items() if v[0] == kind) for kind, _ in GROUPS}
    print("%s: %s" % (scene_name, ", ".join("%d %s" % (n, k) for k, n in counts.items())))
    for warning in warnings:
        print("  warning: " + warning)
    return output


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    assets, godot_root = sys.argv[1], sys.argv[2]
    fbx_by_guid = {}
    for folder, _, files in os.walk(assets):
        for name in files:
            if name.lower().endswith(".fbx.meta"):
                match = re.search(r"guid: (\w+)", open(os.path.join(folder, name)).read())
                if match:
                    fbx_by_guid[match.group(1)] = os.path.join(folder, name[:-5])
    scenes = os.path.join(assets, "Scenes", "Maps")
    for name in sorted(os.listdir(scenes)):
        if name.endswith(".unity"):
            convert(os.path.join(scenes, name), assets, godot_root, fbx_by_guid)
    # Textures of the maps (Atlas.bmp, tex_Generic.bmp...)
    maps_folder = os.path.join(assets, "Maps")
    os.makedirs(os.path.join(godot_root, "maps"), exist_ok=True)
    for name in os.listdir(maps_folder):
        if name.lower().endswith((".bmp", ".png")):
            shutil.copy2(os.path.join(maps_folder, name), os.path.join(godot_root, "maps", name))


if __name__ == "__main__":
    main()
