"""Makes what Iris' people hold and wear: project/models/people/{rifle,pistol,torch,parachute}.glb (Python with bpy).

    python tools/people/make_gear.py

Metres. Hand gear points along +Z of its glTF with +Y up, its origin in the grip. The parachute's origin is where its lines meet,
above the shoulders."""
import math
import os
import sys

import bpy
import bmesh  # noqa: I001  (bpy brings it)
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_people import MODELS, SCENE_IMPORT, res  # noqa: E402

OUT = os.path.join(MODELS, "people")
MATERIALS = {"gun_metal": ((0.035, 0.036, 0.04), 0.42, 0.75), "gun_polymer": ((0.022, 0.022, 0.024), 0.62, 0.0),
             "lens": ((0.9, 0.92, 0.95), 0.08, 0.0), "strap": ((0.05, 0.055, 0.045), 0.9, 0.0),
             "canopy": ((0.16, 0.19, 0.11), 0.8, 0.0), "canopy_dark": ((0.09, 0.11, 0.065), 0.8, 0.0)}


def material(name):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    color, rough, metal = MATERIALS[name]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    m.use_backface_culling = not name.startswith("canopy")
    return m


# Everything is laid out as (x right, y ahead, z up); the glTF exporter makes that +Z ahead... with y negated below.

def add(mesh_builder, mat, bevel=0.0, smooth=True):
    bm = bmesh.new()
    mesh_builder(bm)
    if bevel:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=2, affect="EDGES", profile=0.6, clamp_overlap=True)
    mesh = bpy.data.meshes.new("part")
    bm.normal_update()
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(material(mat))
    if smooth:
        mesh.shade_smooth()
        mesh.set_sharp_from_angle(angle=math.radians(35))
    o = bpy.data.objects.new("part", mesh)
    bpy.context.collection.objects.link(o)
    return o


def box(center, size, mat, bevel=0.0015, tilt=0.0, taper=1.0):
    """tilt: degrees, its top leaning back (about x); taper: width and length of the lower end."""
    def build(bm):
        bmesh.ops.create_cube(bm, size=1.0)
        for v in bm.verts:
            k = taper if v.co.z < 0 else 1.0
            v.co = Vector((v.co.x * size[0], v.co.y * size[1] * k, v.co.z * size[2]))
        bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ Matrix.Rotation(math.radians(tilt), 4, "X"), verts=bm.verts)
    return add(build, mat, bevel)


def tube(start, end, r1, mat, r2=None, segments=14):
    start, end = Vector(start), Vector(end)

    def build(bm):
        bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=r1, radius2=r1 if r2 is None else r2, depth=(end - start).length)
        turn = Vector((0, 0, 1)).rotation_difference(end - start).to_matrix().to_4x4()
        bmesh.ops.transform(bm, matrix=Matrix.Translation((start + end) / 2) @ turn, verts=bm.verts)
    return add(build, mat)


def rifle():
    M, P = "gun_metal", "gun_polymer"
    z = 0.075  # the bore above the grip
    box((0, 0.045, z + 0.002), (0.032, 0.21, 0.042), M, 0.004)                      # upper receiver
    box((0, 0.035, z - 0.033), (0.028, 0.17, 0.036), M, 0.004)                      # lower receiver
    box((0, 0.0, 0.0), (0.028, 0.036, 0.1), P, 0.008, tilt=18, taper=1.1)           # grip
    box((0, 0.045, 0.022), (0.012, 0.055, 0.003), M, 0.001)                         # trigger guard
    box((0, 0.045, 0.03), (0.005, 0.006, 0.018), M, 0.001, tilt=-12)
    for k in range(5):                                                               # curved magazine
        box((0, 0.098 + 0.0022 * k * k, 0.03 - 0.028 * k), (0.022, 0.06, 0.034), M, 0.003, tilt=4 * k)
    tube((0, 0.14, z), (0, 0.37, z), 0.024, P, segments=8)                          # handguard
    for k in range(9):                                                               # its rails and slots
        box((0, 0.16 + k * 0.024, z + 0.0265), (0.02, 0.013, 0.007), P, 0.001)
        box((0, 0.16 + k * 0.024, z - 0.0265), (0.02, 0.013, 0.007), P, 0.001)
        for s in (-1, 1):
            box((s * 0.0265, 0.16 + k * 0.024, z), (0.007, 0.013, 0.02), P, 0.001)
    for k in range(9):                                                               # rail on the receiver
        box((0, -0.045 + k * 0.022, z + 0.026), (0.02, 0.012, 0.007), M, 0.001)
    tube((0, 0.37, z), (0, 0.53, z), 0.0085, M)                                      # barrel
    tube((0, 0.52, z), (0, 0.565, z), 0.0115, M)                                     # flash hider
    box((0, 0.395, z + 0.02), (0.012, 0.02, 0.05), M, 0.002)                         # front sight
    tube((0, -0.05, z - 0.004), (0, -0.2, z - 0.004), 0.0155, M)                     # buffer tube
    box((0, -0.18, z - 0.018), (0.034, 0.12, 0.052), P, 0.007)                       # stock
    box((0, -0.243, z - 0.03), (0.032, 0.022, 0.125), P, 0.006)                      # butt plate
    box((0, -0.2, z - 0.058), (0.02, 0.08, 0.018), P, 0.004, tilt=22)
    box((0.018, 0.035, z + 0.004), (0.004, 0.05, 0.02), M, 0.001)                    # ejection port
    box((0, -0.052, z + 0.016), (0.03, 0.014, 0.006), M, 0.001)                      # charging handle
    box((0, 0.03, z + 0.036), (0.026, 0.055, 0.012), M, 0.002)                       # sight mount
    tube((0, -0.002, z + 0.06), (0, 0.07, z + 0.06), 0.019, P, segments=20)          # red dot sight
    tube((0, 0.0705, z + 0.06), (0, 0.0712, z + 0.06), 0.0155, "lens", segments=20)
    tube((0, -0.0032, z + 0.06), (0, -0.0025, z + 0.06), 0.0155, "lens", segments=20)
    tube((0.03, 0.27, z), (0.03, 0.375, z), 0.0125, M)                               # weapon light
    tube((0.03, 0.3745, z), (0.03, 0.3758, z), 0.0105, "lens")


def pistol():
    M, P = "gun_metal", "gun_polymer"
    box((0, 0.055, 0.062), (0.026, 0.185, 0.03), M, 0.004)                           # slide
    box((0, 0.06, 0.04), (0.024, 0.165, 0.016), P, 0.003)                            # frame
    box((0, -0.006, 0.0), (0.028, 0.048, 0.1), P, 0.008, tilt=14, taper=1.05)        # grip
    box((0, 0.05, 0.012), (0.01, 0.055, 0.004), P, 0.001)
    box((0, 0.076, 0.024), (0.01, 0.004, 0.026), P, 0.001)
    box((0, 0.046, 0.026), (0.005, 0.006, 0.02), M, 0.001, tilt=-12)
    tube((0, 0.146, 0.063), (0, 0.152, 0.063), 0.0065, M)
    box((0, 0.138, 0.08), (0.004, 0.008, 0.006), M, 0.001)
    box((0, -0.028, 0.08), (0.02, 0.008, 0.007), M, 0.001)
    for k in range(6):
        box((0, -0.03 + k * 0.006, 0.063), (0.0275, 0.0022, 0.022), M, 0.0005)


def torch():
    P = "gun_polymer"
    tube((0, -0.06, 0), (0, 0.085, 0), 0.0155, P, segments=20)
    tube((0, 0.085, 0), (0, 0.105, 0), 0.0155, P, 0.0235, segments=20)
    tube((0, 0.105, 0), (0, 0.135, 0), 0.0235, P, segments=20)
    tube((0, 0.1352, 0), (0, 0.1362, 0), 0.0205, "lens", segments=20)
    tube((0, -0.066, 0), (0, -0.06, 0), 0.0125, P, segments=20)
    for k in range(7):
        tube((0, -0.045 + k * 0.016, 0), (0, -0.038 + k * 0.016, 0), 0.0165, P, segments=20)


def parachute():
    """A round canopy of 28 gores, 7.6 m across, its rim 6.5 m above the place where the lines meet."""
    gores, rings, radius, low, height = 28, 14, 3.8, 6.5, 2.7

    def point(gore, ring):
        a = 2 * math.pi * gore / gores
        t = ring / rings  # 0 at the vent, 1 at the rim
        angle = math.radians(4 + 98 * t)
        whole = gore == int(gore)
        r = radius * math.sin(min(angle, math.pi / 2)) * (1.0 if angle < math.pi / 2 else math.cos((angle - math.pi / 2) * 1.6))
        z = low + 0.35 + height * math.cos(angle)
        if not whole:  # the cloth bulges between the lines
            r *= 1.0 + 0.055 * t
            z += 0.07 * t * math.cos(angle)
        return Vector((r * math.cos(a), r * math.sin(a), z))

    def cloth(odd):
        def build(bm):
            steps = 4
            for g in range(odd, gores, 2):
                grid = []
                for ring in range(rings + 1):
                    row = []
                    for k in range(steps + 1):
                        f = k / steps
                        a, b, mid = point(g, ring), point(g + 1, ring), point(g + 0.5, ring)
                        w = 4 * f * (1 - f)
                        row.append(bm.verts.new((a * (1 - f) + b * f) * (1 - w) + mid * w))
                    grid.append(row)
                for ring in range(rings):
                    for k in range(steps):
                        bm.faces.new((grid[ring][k], grid[ring][k + 1], grid[ring + 1][k + 1], grid[ring + 1][k]))
        return build

    for odd, mat in ((0, "canopy"), (1, "canopy_dark")):
        o = add(cloth(odd), mat)
    for g in range(gores):
        s = -1 if math.cos(2 * math.pi * g / gores) < 0 else 1
        tube((0.17 * s, 0.03 * math.sin(2 * math.pi * g / gores), 0.35), point(g, rings), 0.0035, "strap", segments=3)
    for s in (-1, 1):
        tube((0.17 * s, 0, -0.3), (0.17 * s, 0, 0.36), 0.013, "strap", segments=4)
    return o


def main():
    for build in (rifle, pistol, torch, parachute):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        build()
        parts = [o for o in bpy.data.objects if o.type == "MESH"]
        for o in parts:  # Blender's -Y is the glTF's +Z
            o.data.transform(Matrix.Rotation(math.pi, 4, "Z"))
            o.select_set(True)
        bpy.context.view_layer.objects.active = parts[0]
        bpy.ops.object.join()
        bpy.context.active_object.name = build.__name__.capitalize()
        path = os.path.join(OUT, build.__name__ + ".glb")
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=True)
        with open(path + ".import", "w", newline="\n") as f:
            f.write(SCENE_IMPORT % (res(path), "false", "true", "res://models/people/person_import.gd"))
        print(build.__name__, len(bpy.context.active_object.data.polygons), "faces", os.path.getsize(path) // 1024, "kB")


if __name__ == "__main__":
    main()
